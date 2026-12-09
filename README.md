# 学委 · 学生 AI 工作台

> 可自托管的学习工作台：把课表、DDL、班级通知、课堂录音和课程资料汇入「今天」。
> 后端 FastAPI，学生 Web / 管理端 React，移动端 Flutter。代码采用 **AGPL-3.0**。

[![License: AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue.svg)](./LICENSE)
[![Status: alpha](https://img.shields.io/badge/status-alpha-orange.svg)](#项目状态)

这是社区源码预览版，不是学校官方系统，也不是已经完成大规模真实用户验收的生产服务。

不想自行部署？项目维护者提供 [官方托管版](https://xuewei.shawu.chat)（当前为测试运营，不提供 SLA；官方服务与自托管实例的账号、数据互不相通）。

## 为什么做它

学习信息散落在课表、群通知、录音、课件和待办里。学委尝试把它们收束成一条可核对的今日流：

- **确定性数据交给规则**：课表、教学周、调课、DDL、今晚排序和复习间隔不由模型猜测。
- **AI 只生成候选**：通知解析、纪要待办、任务拆分和 OCR 结果需要用户核对、确认后才进入正式数据。
- **回答可以回溯**：课件问答保留页码，助手回答引用当前用户的真实课程资料，找不到依据就明确说明。
- **不做监督排行榜**：学习数据不向教师、辅导员或其他同学公开，不做自动刷课、自动答题和论文代写。

## 功能一览

| 模块 | 已有能力 |
|---|---|
| 课表与学业 | 学期、课次、调课/停课、Excel/CSV 导入、考试、成绩、5 分制手动绩点 |
| 今日与计划 | 今日聚合、待办、子任务、今晚计划、专注计时、周目标与复盘 |
| 课堂记忆 | 录音会话与授权、音频分片上传/Range 播放、课后 ASR、转写校正、纪要与候选待办 |
| 课程资料 | 课件上传、正文解析、旧版 Office 转换、扫描 PDF 渲染、向量检索、带页码问答 |
| 复习与错题 | 间隔复习卡、评分记录、错题/好题、图片 OCR 候选、加入复习卡 |
| 通知与提醒 | 通知原文/截图解析、候选确认、提醒规则、夜间静音、应用内通知、可选 Web Push/极光 |
| 助手与学习技能 | 校园数据问答、历史会话、SSE 流式输出、来源跳转；基于本课课件的主动自测、费曼讲解、理解追问，确认后可保存为复习卡 |
| 文件工具 | 图片转 PDF、PDF 合并/拆分/OCR、异步任务、结果下载与导入课程 |
| 账号与安全 | 双令牌轮换、设备会话、限流、Argon2id、数据导出、停用/恢复、永久注销与对象删除队列 |
| 运营工具 | 用户管理、系统开关、维护模式、错误统计、反馈、审计、匿名实验与用量查询 |

完整接口以 [OpenAPI 契约](./services/api/docs/openapi.json) 和[后端接入指南](./services/api/docs/后端接入指南.md)为准。

## 快速开始：Docker Compose

### 前置要求

- Docker Engine / Docker Desktop，且 Docker Compose v2 可用
- 至少 4 GB 可用内存；需要解析大型 PDF 或旧版 Office 时建议更多
- 首次构建需要下载系统依赖和语言包，国内网络可能需要配置 Docker 镜像加速

```bash
git clone https://github.com/boshi-xixixi/xuewei-student-agent.git
cd xuewei-student-agent

# 幂等生成 .env、随机数据库密码、JWT 密钥和管理员密码
./scripts/self-host.sh init

# 构建并启动 PostgreSQL、Redis、API、Worker、学生端和管理端
./scripts/self-host.sh up
```

启动后访问：

- 学生端：<http://127.0.0.1:8080/>
- 管理端：<http://127.0.0.1:8080/admin/>

管理员邮箱默认是 `admin@example.com`，初始密码保存在本机 `.env` 的 `ADMIN_INITIAL_PASSWORD` 中。首次登录并修改密码后，可以把该值清空；已有管理员不会因此被改密。可用以下命令查看：

```bash
# 仅在你自己的终端查看，不要把输出发给别人
grep '^ADMIN_EMAIL=' .env
grep '^ADMIN_INITIAL_PASSWORD=' .env
```

首次启动时 API 会执行数据库迁移和幂等初始化，迁移会尝试创建 `vector` 扩展；如果使用外部数据库且账号无权创建扩展，请由管理员先执行 `CREATE EXTENSION IF NOT EXISTS vector`。Worker 不重复迁移。数据库、Redis 和 API 只在容器网络内暴露，Web 端口默认只绑定 `127.0.0.1`。

```bash
./scripts/self-host.sh logs api worker
./scripts/self-host.sh down       # 停止容器，保留数据卷
# docker compose down -v          # 危险：同时删除数据库和上传文件
```

### 开始使用

1. 使用管理员账号登录管理端，创建学生账号；也可以在系统开关中允许自助注册。
2. 学生登录后先确认协议与年龄段，再创建学期、导入课表或手动添加课程。
3. 不配置 AI/ASR/邮件时，课表、待办、计划、专注、复习和手动记录仍可使用；依赖外部服务的功能会明确提示未配置或不可用。
4. 如需公网访问，请在前面配置 HTTPS 反向代理、防火墙、备份和真实的法律文本信息，不要直接把当前 HTTP 端口暴露到公网。

## 可选外部服务

| 能力 | 默认状态 | 配置与边界 |
|---|---|---|
| 火山方舟 LLM / Vision / Embedding | 关闭 | 配置 `ARK_API_KEY` 与模型；当前适配的是方舟接口，不是任意 OpenAI 兼容端点或本地模型 |
| 火山 ASR | `disabled` | 配置 `ASR_PROVIDER`、`ASR_API_KEY`；实时协议和课堂效果仍需自行验收 |
| SMTP / 企业微信邮件 | `disabled` | 配置 `EMAIL_PROVIDER`；未配置时生产环境的密码找回等功能不可用 |
| Web Push / 极光 | `disabled` | 需分别配置 VAPID 或极光参数，真机与送达回执需另行验证 |
| 本地文件存储 | 启用 | Docker 使用 `uploads_data` 共享卷；备份时必须与数据库一起备份 |
| TOS / S3 兼容存储 | 关闭 | 设置 `STORAGE_BACKEND=tos` 及 bucket、密钥；其他 S3 服务未做完整兼容验收 |
| 教务系统同步 | 未实现 | 只支持合法授权的课表文件或手动导入，不提供通用教务爬虫 |

修改 `.env` 后执行 `docker compose up -d` 重建相关容器。修改 `WEB_PORT` 时，需要同步修改 `PUBLIC_WEB_URL` 和 `CORS_ORIGINS`。

## 本地开发

### 后端

依赖：Python 3.12、uv、PostgreSQL 16 + pgvector、Redis 7。

```bash
cd services/api
cp .env.example .env
# 修改数据库连接、JWT 密钥；测试库和开发库必须隔离
uv sync --frozen
uv run alembic upgrade head
ADMIN_INITIAL_PASSWORD='至少8位且含字母和数字' \
  uv run python -m app.cli init --admin-email admin@example.com

uv run uvicorn app.main:app --reload --port 8000
# 另一个终端，后台任务和定时提醒必须运行
uv run arq app.workers.main.WorkerSettings
```

测试数据库可通过 `TEST_DATABASE_URL` 指定；测试会清空该库的业务表，绝不能指向开发或生产数据库。

### Web

需要 Node.js 22+、pnpm 11.9+：

```bash
corepack enable
pnpm install --frozen-lockfile
pnpm dev:student   # http://localhost:5173
pnpm dev:admin     # http://localhost:5174
```

开发服务器默认代理 `/api` 到 `http://127.0.0.1:8000`。生产构建使用同源 `/api`，也可通过 `VITE_API_BASE_URL` 指定独立 API 源。

### Flutter

```bash
cd apps/mobile
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

- Android 模拟器：`10.0.2.2` 指向宿主机。
- USB 真机：可执行 `adb reverse tcp:8000 tcp:8000`，然后使用 `127.0.0.1`。
- 局域网真机：传入电脑的局域网地址。
- iOS 模拟器：通常使用 `127.0.0.1`。
- 正式发布：必须改为自己的 HTTPS API，并配置自己的 Bundle ID、签名、推送和应用名称。

仓库中的 Android/iOS 标识只是社区示例，不代表官方 App 的签名或推送资格。

## 数据、备份与合规

- PostgreSQL 保存业务数据，本地上传卷保存原音、课件和图片；备份必须同时覆盖两者。
- 账号“停用”保留数据并禁止登录；“永久注销”会删除或匿名化业务数据，并将对象加入删除队列。
- 录音前应取得必要许可。课堂可能包含教师、同学和其他第三人的个人信息，请勿偷录或传播。
- `LEGAL_OPERATOR`、`LEGAL_CONTACT_EMAIL`、`LEGAL_COMPLAINT_CONTACT` 用于填写部署者信息。当前协议和隐私政策只是**待复核模板**，不构成法律意见，也不代表已经完成 ICP、APP、教育移动应用、算法或生成式 AI 相关备案。
- 默认不启用匿名遥测，不会向官方服务器上报自托管实例数据。

## 项目状态与已知边界

这个仓库来自持续迭代的真实项目，优先开放完整核心链路，而不是裁剪过的演示版。以下事项不能仅凭自动化测试视为已验收：

- 真实课堂录音的 ASR 准确率、延迟、成本和后台录音稳定性；
- 复杂手写、公式、扫描 PDF 的 OCR 质量；
- 真实模型生成的纪要、拆分和问答质量；
- 极光/APNs 真机送达、Web Push 浏览器兼容和支付/计费（本项目无支付模块）；
- 高并发、大规模数据、跨实例任务锁和完整渗透测试；
- 所有浏览器、深色模式、iOS 真机和厂商 Android 后台策略。

当前更适合个人、技术团队、课程实验和私有化部署评估。学校或生产环境使用前，请完成安全、隐私、备份恢复、容量和真实设备验收。

本次开源整理已验证后端 114 项测试、Web 114 项测试、Flutter 124 项测试、三端类型/静态检查、Web 生产构建和 Android Debug APK 构建；密钥扫描未发现公开提交中的泄漏。Docker Compose 冒烟已在 GitHub Actions 的干净 Ubuntu 环境通过，覆盖镜像构建、全新数据库迁移、管理员登录、学生端/管理端页面和 Worker 健康检查（[运行记录](https://github.com/boshi-xixixi/xuewei-student-agent/actions/runs/48241520830)）。真实外部 AI/ASR、推送、真机和高并发仍需按上面的边界自行验收。

## 参与贡献

欢迎提交 Issue、文档修正、测试和不改变产品边界的 PR。开始较大功能前，请先开 Issue 说明使用场景与方案。

- 代码风格：Python 使用 Ruff，TypeScript 使用 Biome，Flutter 使用 `flutter analyze`。
- 提交前请运行相关测试；涉及数据库变更时，必须提供 Alembic 迁移并在全新数据库验证。
- 不要提交 `.env`、真实用户数据、录音、课件、备份、密钥、正式签名或生产服务器信息。
- 安全问题请按 [SECURITY.md](./SECURITY.md) 私下报告，不要直接公开可利用漏洞。

## 许可证与品牌

- 源代码：[GNU AGPL-3.0](./LICENSE)。如果你修改后通过网络提供服务，需要按 AGPL 的要求向服务使用者提供对应源代码。
- “学委”名称、角色形象、Logo、头像和官方域名属于项目品牌资产，**不因其出现在本仓库而默认授予第三方作为同名官方产品使用**。个人运行未修改副本可保留素材；公开运营或分发修改版应更换自己的名称、图标和对外品牌。详见 [BRANDING.md](./BRANDING.md)。
- 第三方依赖保留各自许可证。项目不提供任何官方托管服务的 SLA 或账号。

## 相关链接

- [后端接入指南](./services/api/docs/后端接入指南.md)
- [学生 Web 说明](./apps/web-student/README.md)
- [配置样例](./.env.example)
- [问题反馈](https://github.com/boshi-xixixi/xuewei-student-agent/issues)
