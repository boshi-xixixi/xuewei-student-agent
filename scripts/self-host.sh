#!/usr/bin/env bash
# 学委社区版本地自托管管理脚本：兼容 macOS 自带 Bash 3.2 与 Linux Bash。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${ROOT_DIR}/.env"

# 输出普通提示信息。
info() {
    printf '%s\n' "$*"
}

# 输出错误信息并以非零状态退出。
fail() {
    printf '错误：%s\n' "$*" >&2
    exit 1
}

# 判断 .env 中是否已经存在指定键；只匹配行首键名，不执行 .env 内容。
env_key_exists() {
    local key="$1"
    [ -f "${ENV_FILE}" ] || return 1
    grep -Eq "^[[:space:]]*(export[[:space:]]+)?${key}=" "${ENV_FILE}"
}

# 读取指定键的首个值，仅供邮箱等非秘密配置判断；不会打印密码。
env_value() {
    local key="$1"
    [ -f "${ENV_FILE}" ] || return 0
    awk -F= -v key="${key}" '
        $0 ~ ("^[[:space:]]*(export[[:space:]]+)?" key "=") {
            sub(/^[^=]*=/, "", $0)
            print $0
            exit
        }
    ' "${ENV_FILE}"
}

# 将指定键的首个配置行替换为新值；不触碰其他配置行。
replace_env_value() {
    local key="$1"
    local value="$2"
    local tmp_file
    tmp_file="$(mktemp "${ENV_FILE}.tmp.XXXXXX")"
    awk -v key="${key}" -v value="${value}" '
        $0 ~ ("^[[:space:]]*(export[[:space:]]+)?" key "=") && !replaced {
            print key "=" value
            replaced = 1
            next
        }
        { print }
    ' "${ENV_FILE}" > "${tmp_file}"
    mv "${tmp_file}" "${ENV_FILE}"
}

# 仅在键缺失或值为空时写入默认值，已有非空值（包括用户自定义值）绝不覆盖。
ensure_env_value() {
    local key="$1"
    local value="$2"
    if [ -n "$(env_value "${key}")" ]; then
        return 0
    fi
    if env_key_exists "${key}"; then
        replace_env_value "${key}" "${value}"
    else
        printf '%s=%s\n' "${key}" "${value}" >> "${ENV_FILE}"
    fi
}

# 判断值是否仍是公开示例中的占位秘密，避免复制 .env.example 后带占位密码上线。
is_placeholder_secret() {
    local value="$1"
    case "${value}" in
        ""|replace-with-*|ChangeMe*|local-dev-*|dev-only-*|xuewei_dev_2026) return 0 ;;
        *) return 1 ;;
    esac
}

# 为缺失、为空或仍是占位值的秘密键生成高强度随机值；不回显秘密。
ensure_random_secret() {
    local key="$1"
    local current
    current="$(env_value "${key}")"
    if ! is_placeholder_secret "${current}"; then
        return 0
    fi
    command -v openssl >/dev/null 2>&1 || fail "未找到 openssl，无法生成 ${key}"
    if env_key_exists "${key}"; then
        replace_env_value "${key}" "$(openssl rand -hex 32)"
    else
        ensure_env_value "${key}" "$(openssl rand -hex 32)"
    fi
}

# 校验 Compose 必需变量非空；只报告变量名，不输出变量值。
validate_required_env() {
    local key value
    for key in POSTGRES_PASSWORD JWT_SECRET; do
        value="$(env_value "${key}")"
        [ -n "${value}" ] || fail ".env 中的 ${key} 为空，请填写后重试。"
        if is_placeholder_secret "${value}"; then
            fail ".env 中的 ${key} 仍是示例占位值，请重新运行 init 生成随机值。"
        fi
    done
}

# 幂等创建/更新本地 .env，并确定首次使用的管理员邮箱。
init_env() {
    local admin_email

    if [ ! -f "${ENV_FILE}" ]; then
        umask 077
        cat > "${ENV_FILE}" <<'EOF'
# 学委 Docker 自托管本地配置。此文件含秘密，不要提交到 Git 或发送给他人。
EOF
    fi
    chmod 600 "${ENV_FILE}" 2>/dev/null || true

    ensure_env_value "POSTGRES_USER" "xuewei"
    ensure_env_value "POSTGRES_DB" "xuewei"
    ensure_random_secret "POSTGRES_PASSWORD"
    ensure_random_secret "JWT_SECRET"

    admin_email="$(env_value "ADMIN_EMAIL")"
    if [ -z "${admin_email}" ] && [ -n "${ADMIN_EMAIL:-}" ]; then
        admin_email="${ADMIN_EMAIL}"
    fi
    if [ -z "${admin_email}" ]; then
        if [ -t 0 ]; then
            read -r -p "管理员邮箱（直接回车使用 admin@example.com，仅建议本地首次使用）：" admin_email
        fi
        admin_email="${admin_email:-admin@example.com}"
        info "将使用管理员邮箱：${admin_email}"
    fi
    ensure_env_value "ADMIN_EMAIL" "${admin_email}"

    # 新配置缺少该键时生成随机密码；只替换公开示例占位值。
    # 用户主动清空的空值会被保留，避免每次重启都重新生成管理员密码。
    if ! env_key_exists "ADMIN_INITIAL_PASSWORD"; then
        command -v openssl >/dev/null 2>&1 || fail "未找到 openssl，无法生成管理员密码"
        ensure_env_value "ADMIN_INITIAL_PASSWORD" "Xw$(openssl rand -hex 12)"
    else
        local admin_password
        admin_password="$(env_value "ADMIN_INITIAL_PASSWORD")"
        case "${admin_password}" in
            ChangeMe*|replace-with-*)
                command -v openssl >/dev/null 2>&1 || fail "未找到 openssl，无法生成管理员密码"
                replace_env_value "ADMIN_INITIAL_PASSWORD" "Xw$(openssl rand -hex 12)"
                ;;
        esac
    fi

    ensure_env_value "WEB_PORT" "${WEB_PORT:-8080}"
    local web_port
    web_port="$(env_value "WEB_PORT")"
    web_port="${web_port:-8080}"
    ensure_env_value "PUBLIC_WEB_URL" "http://127.0.0.1:${web_port}"
    ensure_env_value "CORS_ORIGINS" "http://127.0.0.1:${web_port},http://localhost:${web_port}"
    ensure_env_value "APP_TIMEZONE" "Asia/Shanghai"

    validate_required_env
    info "本地配置已就绪：${ENV_FILE}"
    info "管理员初始密码已保存在 .env；修改 WEB_PORT 时请同步调整 PUBLIC_WEB_URL 和 CORS_ORIGINS。"
}

# 确认 Docker Compose 可用；不自动安装或启动 Docker。
check_compose() {
    command -v docker >/dev/null 2>&1 || fail "未找到 docker，请先安装并启动 Docker。"
    docker compose version >/dev/null 2>&1 || fail "当前 Docker 不支持 compose 子命令，请安装 Docker Compose v2。"
}

# 在项目根目录执行 Compose，并透传额外参数。
compose() {
    (
        cd "${ROOT_DIR}"
        docker compose "$@"
    )
}

# 显示命令用法。
usage() {
    cat <<'EOF'
用法：
  ./scripts/self-host.sh init
  ./scripts/self-host.sh up [docker compose 参数]
  ./scripts/self-host.sh down [docker compose 参数]
  ./scripts/self-host.sh logs [服务名]

说明：
  init  幂等补齐 .env，已有配置不覆盖；秘密不会打印到终端。
  up    构建并后台启动；首次启动由 API 执行迁移和管理员初始化。
  down  停止并移除容器，默认保留数据库和上传卷；加 -v 会删除数据卷。
  logs  跟踪日志，可指定 api、worker、web、db 或 redis。
EOF
}

main() {
    local command="${1:-}"
    [ "$#" -gt 0 ] || {
        usage
        exit 1
    }
    shift

    case "${command}" in
        init)
            init_env
            ;;
        up)
            check_compose
            init_env
            compose up -d --build "$@"
            ;;
        down)
            check_compose
            [ -f "${ENV_FILE}" ] || fail ".env 不存在；如确需清理，请先运行 init 或手动恢复原配置。"
            compose down "$@"
            ;;
        logs)
            check_compose
            [ -f "${ENV_FILE}" ] || fail ".env 不存在，请先运行 ./scripts/self-host.sh init。"
            compose logs -f --tail=200 "$@"
            ;;
        -h|--help|help)
            usage
            ;;
        *)
            usage >&2
            fail "未知命令：${command}"
            ;;
    esac
}

# 解析子命令并分派到初始化、启动、停止或日志操作。
main "$@"
