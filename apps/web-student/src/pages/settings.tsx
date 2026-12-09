import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useRouterState, useSearch } from "@tanstack/react-router";
import {
  ApiError,
  getApiOptions,
  parseApiError,
  request,
  type Schemas,
  tokenStore,
} from "@xuewei/api-client";
import {
  Button,
  Card,
  CardBody,
  CardHeader,
  getThemeMode,
  Icon,
  SkeletonList,
  Switch,
  setThemeMode,
  Tag,
  type ThemeMode,
} from "@xuewei/ui";
import {
  BellRing,
  Check,
  ChevronLeft,
  ChevronRight,
  Download,
  FileJson,
  FileText,
  Info,
  KeyRound,
  LoaderCircle,
  LogOut,
  type LucideIcon,
  MailCheck,
  MessageSquareText,
  Monitor,
  Moon,
  Palette,
  ShieldCheck,
  Sun,
  Trash2,
  TriangleAlert,
  UserRound,
} from "lucide-react";
import {
  type FormEvent,
  type KeyboardEvent,
  type ReactNode,
  useEffect,
  useRef,
  useState,
} from "react";
import { toast } from "sonner";
import { ME_QUERY_KEY, useCurrentUser, useLogout } from "../lib/auth";
import { useChooseWebHomeVariant, useWebHomeExperiment } from "../lib/experiments";
import { formatDate, formatDateTime } from "../lib/format";
import {
  paginateSettingsItems,
  parseSettingsTab,
  SETTINGS_TABS,
  type SettingsTab,
} from "../lib/settings-tabs";

/** 统一的表单控件样式，与登录页和通知录入保持一致 */
const FIELD_CLASS =
  "h-10 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink placeholder:text-pencil focus:border-pen focus:outline-none disabled:opacity-55";

/** 邮箱验证状态查询键，验证成功后可直接更新缓存。 */
const EMAIL_STATUS_QUERY_KEY = ["users", "me", "email-status"] as const;

/**
 * 提取账号相关接口错误；SMTP 未配置时明确指出管理员需要配置邮件服务。
 */
function getAccountErrorMessage(error: unknown, fallback: string): string {
  if (error instanceof ApiError && error.code === "EMAIL_NOT_CONFIGURED") {
    return "邮件服务（SMTP）尚未配置，请联系管理员处理。";
  }
  return error instanceof Error ? error.message : fallback;
}

/**
 * 从 Content-Disposition 提取下载文件名；缺失或编码异常时使用本地默认名。
 */
function getExportFilename(disposition: string | null): string {
  const fallback = "xuewei-export.json";
  if (!disposition) return fallback;
  const match = disposition.match(/filename\*?=(?:UTF-8''|")?([^";]+)/i);
  if (!match?.[1]) return fallback;
  try {
    return decodeURIComponent(match[1].replace(/"/g, "").trim()) || fallback;
  } catch {
    return match[1].replace(/"/g, "").trim() || fallback;
  }
}

/** 提醒规则触发类型到学生可读说明；阈值仍由后端规则计算，前端不自行判断 */
const RULE_DESCRIPTIONS: Record<string, string> = {
  morning_briefing: "每天早上汇总当天课程与最重要的待办",
  class_starting: "上课前提醒，并询问是否需要录音",
  ddl_24h: "截止前 24 小时提醒一次",
  ddl_3h: "截止前 3 小时再次提醒",
  ddl_1h: "最后 1 小时紧急提醒，可突破夜间免打扰",
  exam_reminder: "考试前 3 天和 1 天提醒",
  review_due: "有到期复习卡时提醒，具体数量以今日复习队列为准",
  weekly_review: "每周汇总待办、专注、复习和错题记录",
  recording_ended: "录音结束后提醒生成课堂纪要",
};

/** 外观选项；system 会跟随操作系统的深浅色偏好 */
const THEME_OPTIONS: Array<{ value: ThemeMode; label: string; icon: typeof Sun }> = [
  { value: "light", label: "浅色", icon: Sun },
  { value: "dark", label: "深色", icon: Moon },
  { value: "system", label: "跟随系统", icon: Monitor },
];

/**
 * 设置页。
 * 只展示后端真实支持的能力：账号资料、学习画像、免打扰、个人提醒规则、
 * 主题、修改密码和产品反馈。推送设备没有列表接口，因此不提供“设备管理”假入口。
 */
export function SettingsPage() {
  const { data: user, isLoading: userLoading } = useCurrentUser();
  const search = useSearch({ from: "/app/settings" });
  const navigate = useNavigate();
  const activeTab = parseSettingsTab(search.tab);
  const tabListRef = useRef<HTMLDivElement>(null);
  const profile = useQuery({
    queryKey: ["users", "me", "profile"],
    queryFn: () => request("get", "/api/v1/users/me/profile"),
  });
  const rules = useQuery({
    queryKey: ["rules"],
    queryFn: () => request("get", "/api/v1/rules"),
  });
  const quota = useQuery({
    queryKey: ["recordings", "quota"],
    queryFn: () => request("get", "/api/v1/recordings/quota"),
  });

  /** 切换设置分组并写入 URL，刷新或分享后仍停留在同一组。 */
  function selectTab(tab: SettingsTab) {
    void navigate({ to: "/settings", search: { tab }, replace: true });
  }

  /** 页签支持左右方向键与 Home/End，避免键盘用户反复 Tab。 */
  function handleTabKeyDown(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    let nextIndex: number | null = null;
    if (event.key === "ArrowRight") nextIndex = (index + 1) % SETTINGS_TABS.length;
    if (event.key === "ArrowLeft") {
      nextIndex = (index - 1 + SETTINGS_TABS.length) % SETTINGS_TABS.length;
    }
    if (event.key === "Home") nextIndex = 0;
    if (event.key === "End") nextIndex = SETTINGS_TABS.length - 1;
    if (nextIndex === null) return;
    event.preventDefault();
    const nextTab = SETTINGS_TABS[nextIndex];
    tabListRef.current
      ?.querySelectorAll<HTMLButtonElement>('[role="tab"]')
      .item(nextIndex)
      ?.focus();
    selectTab(nextTab.id);
  }

  if (userLoading || !user) return <SkeletonList rows={5} />;

  return (
    <div className="flex flex-col gap-6">
      <header>
        <p className="mb-1 text-[13px] text-pencil">账号、提醒与使用偏好</p>
        <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">设置</h1>
      </header>

      <div
        ref={tabListRef}
        role="tablist"
        aria-label="设置分类"
        className="grid grid-cols-2 gap-1 rounded-card border border-line bg-surface p-1 sm:flex sm:overflow-x-auto"
      >
        {SETTINGS_TABS.map((tab, index) => {
          const active = activeTab === tab.id;
          return (
            <button
              key={tab.id}
              id={`settings-tab-${tab.id}`}
              type="button"
              role="tab"
              aria-selected={active}
              aria-controls={`settings-panel-${tab.id}`}
              tabIndex={active ? 0 : -1}
              onClick={() => selectTab(tab.id)}
              onKeyDown={(event) => handleTabKeyDown(event, index)}
              className={`min-h-11 rounded-btn px-3 text-[13px] transition-colors ${
                active
                  ? "bg-pen-soft font-semibold text-pen"
                  : "text-pencil hover:bg-row-hover hover:text-ink"
              }`}
            >
              {tab.label}
            </button>
          );
        })}
      </div>

      <div
        id="settings-panel-account"
        role="tabpanel"
        aria-labelledby="settings-tab-account"
        hidden={activeTab !== "account"}
        className={activeTab === "account" ? "flex flex-col gap-7" : "hidden"}
      >
        <ProfileSection
          user={user}
          major={profile.data?.major ?? ""}
          grade={profile.data?.grade ?? ""}
          profileLoading={profile.isLoading}
        />
        <AppearanceSection />
        <SecuritySection />
        <SessionsSection />
      </div>

      <div
        id="settings-panel-notifications"
        role="tabpanel"
        aria-labelledby="settings-tab-notifications"
        hidden={activeTab !== "notifications"}
        className={activeTab === "notifications" ? "flex flex-col gap-7" : "hidden"}
      >
        {quota.data ? <QuotaSection quota={quota.data} /> : null}
        <QuietHoursSection
          quietStart={user.quiet_start ?? "22:30"}
          quietEnd={user.quiet_end ?? "07:30"}
          hasCustomValue={Boolean(user.quiet_start || user.quiet_end)}
        />
        <RulesSection
          rules={rules.data ?? []}
          isLoading={rules.isLoading}
          isError={rules.isError}
          error={rules.error}
        />
      </div>

      <div
        id="settings-panel-data"
        role="tabpanel"
        aria-labelledby="settings-tab-data"
        hidden={activeTab !== "data"}
        className={activeTab === "data" ? "flex flex-col gap-7" : "hidden"}
      >
        <MyDataSection />
        <LegalAndPrivacySection />
        <DeleteAccountPermanentlySection />
      </div>

      <div
        id="settings-panel-support"
        role="tabpanel"
        aria-labelledby="settings-tab-support"
        hidden={activeTab !== "support"}
        className={activeTab === "support" ? "flex flex-col gap-7" : "hidden"}
      >
        <FeedbackSection />
        <AboutSection createdAt={user.created_at} />
      </div>
    </div>
  );
}

/**
 * 设置区块外壳。统一标题、图标与内容间距，避免每个表单各写一套卡片结构。
 */
function SettingsSection({
  icon,
  title,
  description,
  children,
}: {
  icon: LucideIcon;
  title: string;
  description?: string;
  children: ReactNode;
}) {
  return (
    <section aria-label={title}>
      <Card>
        <CardHeader icon={<Icon icon={icon} size="sm" />}>{title}</CardHeader>
        <CardBody className="flex flex-col gap-4">
          {description ? (
            <p className="break-words text-[12px] leading-[1.65] text-pencil [overflow-wrap:anywhere]">
              {description}
            </p>
          ) : null}
          {children}
        </CardBody>
      </Card>
    </section>
  );
}

/** 长列表翻页控件；只有超过每页条数时才由调用方渲染。 */
function ListPagination({
  page,
  pageCount,
  total,
  label,
  onPageChange,
}: {
  page: number;
  pageCount: number;
  total: number;
  label: string;
  onPageChange: (page: number) => void;
}) {
  return (
    <nav
      aria-label={`${label}分页`}
      className="flex flex-wrap items-center justify-between gap-2 pt-1"
    >
      <p className="text-[11px] text-pencil">
        共 {total} 条 · 第 {page} / {pageCount} 页
      </p>
      <div className="flex items-center gap-2">
        <Button
          size="sm"
          variant="ghost"
          disabled={page <= 1}
          onClick={() => onPageChange(page - 1)}
          icon={<Icon icon={ChevronLeft} size="sm" />}
        >
          上一页
        </Button>
        <Button
          size="sm"
          variant="ghost"
          disabled={page >= pageCount}
          onClick={() => onPageChange(page + 1)}
        >
          下一页
          <Icon icon={ChevronRight} size="sm" />
        </Button>
      </div>
    </nav>
  );
}

/**
 * 资料表单。昵称、专业和年级都由用户自己维护；邮箱是登录账号，不允许直接改。
 */
function ProfileSection({
  user,
  major,
  grade,
  profileLoading,
}: {
  user: Schemas["UserOut"];
  major: string;
  grade: string;
  profileLoading: boolean;
}) {
  const queryClient = useQueryClient();
  const [displayName, setDisplayName] = useState(user.display_name ?? "");
  const [majorValue, setMajorValue] = useState(major);
  const [gradeValue, setGradeValue] = useState(grade);

  // 画像接口比用户接口晚返回时，把真实值同步进表单，但不覆盖用户正在输入的内容。
  useEffect(() => {
    if (!profileLoading) setMajorValue(major);
  }, [major, profileLoading]);
  useEffect(() => {
    if (!profileLoading) setGradeValue(grade);
  }, [grade, profileLoading]);

  const update = useMutation({
    mutationFn: () =>
      request("patch", "/api/v1/users/me", {
        body: {
          display_name: displayName.trim() || null,
          major: majorValue.trim() || null,
          grade: gradeValue.trim() || null,
        },
      }),
    onSuccess: async (updated) => {
      queryClient.setQueryData(ME_QUERY_KEY, updated);
      await queryClient.invalidateQueries({ queryKey: ["users", "me", "profile"] });
      toast.success("资料已保存");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "保存失败"),
  });

  /** 阻止表单默认刷新并提交资料 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    update.mutate();
  }

  return (
    <SettingsSection
      icon={UserRound}
      title="账号资料"
      description="这些信息只用于让提醒和称呼更准确，不会用于公开排名。"
    >
      <div className="grid gap-4 sm:grid-cols-2">
        <label className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">邮箱</span>
          <input
            value={user.email}
            disabled
            className={`${FIELD_CLASS} text-ellipsis`}
            aria-describedby="email-readonly"
            title={user.email}
          />
          <span id="email-readonly" className="text-[11px] text-pencil">
            登录账号，暂不支持自助更换
          </span>
        </label>
        <label className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">昵称</span>
          <input
            value={displayName}
            onChange={(event) => setDisplayName(event.target.value)}
            maxLength={80}
            placeholder="同学"
            className={FIELD_CLASS}
          />
        </label>
        <label className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">专业</span>
          <input
            value={majorValue}
            onChange={(event) => setMajorValue(event.target.value)}
            maxLength={120}
            disabled={profileLoading}
            placeholder="例如：计算机科学与技术"
            className={FIELD_CLASS}
          />
        </label>
        <label className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">年级</span>
          <input
            value={gradeValue}
            onChange={(event) => setGradeValue(event.target.value)}
            maxLength={40}
            disabled={profileLoading}
            placeholder="例如：大三"
            className={FIELD_CLASS}
          />
        </label>
      </div>
      <form onSubmit={handleSubmit} className="flex justify-end">
        <Button
          type="submit"
          size="sm"
          disabled={update.isPending || profileLoading}
          icon={
            <Icon
              icon={update.isPending ? LoaderCircle : Check}
              size="sm"
              className={update.isPending ? "animate-spin" : undefined}
            />
          }
        >
          {update.isPending ? "保存中…" : "保存资料"}
        </Button>
      </form>
    </SettingsSection>
  );
}

/**
 * 今日实时转写额度。只展示真实用量，不把“仅录音”分钟混入实时额度。
 */
function QuotaSection({ quota }: { quota: Schemas["QuotaOut"] }) {
  const ratio =
    quota.daily_limit_minutes > 0
      ? Math.min(100, Math.round((quota.realtime_used_minutes / quota.daily_limit_minutes) * 100))
      : 0;
  return (
    <SettingsSection
      icon={BellRing}
      title="今日转写额度"
      description="仅统计实时转写；仅录音或课后处理不占用实时额度。额度按本地日期重置。"
    >
      <div className="flex flex-wrap items-end justify-between gap-2">
        <p className="text-[24px] font-bold tabular-nums text-ink">
          {quota.realtime_used_minutes}
          <span className="ml-1 text-[13px] font-normal text-pencil">
            / {quota.daily_limit_minutes} 分钟
          </span>
        </p>
        <Tag tone={quota.realtime_allowed ? "info" : "danger"}>
          {quota.realtime_allowed
            ? `剩余 ${quota.realtime_remaining_minutes} 分钟`
            : "今日实时额度已用完"}
        </Tag>
      </div>
      <div
        className="h-2 overflow-hidden rounded-full bg-line-soft"
        role="progressbar"
        aria-valuenow={ratio}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-label="今日实时转写额度使用比例"
      >
        <div
          className={`h-full rounded-full ${ratio >= 85 ? "bg-redpen" : "bg-pen"}`}
          style={{ width: `${ratio}%` }}
        />
      </div>
      <p className="text-[11px] text-pencil">
        今日批量转写已用 {Math.round(quota.batch_used_seconds / 60)}{" "}
        分钟（按秒统计，展示四舍五入）。
      </p>
    </SettingsSection>
  );
}

/**
 * 免打扰时间。支持跨午夜；留空时后端使用系统默认 22:30–07:30。
 */
function QuietHoursSection({
  quietStart,
  quietEnd,
  hasCustomValue,
}: {
  quietStart: string;
  quietEnd: string;
  hasCustomValue: boolean;
}) {
  const queryClient = useQueryClient();
  const [start, setStart] = useState(quietStart);
  const [end, setEnd] = useState(quietEnd);
  const [custom, setCustom] = useState(hasCustomValue);

  const update = useMutation({
    mutationFn: (body: { quiet_start?: string | null; quiet_end?: string | null }) =>
      request("patch", "/api/v1/users/me", { body }),
    onSuccess: (updated) => {
      queryClient.setQueryData(ME_QUERY_KEY, updated);
      setCustom(Boolean(updated.quiet_start || updated.quiet_end));
      setStart(updated.quiet_start ?? "22:30");
      setEnd(updated.quiet_end ?? "07:30");
      toast.success("提醒时间已保存");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "保存失败"),
  });

  return (
    <SettingsSection
      icon={BellRing}
      title="夜间免打扰"
      description="时段内不主动推送，应用内仍保留提醒记录；DDL 最后 1 小时等紧急规则可单独突破免打扰。"
    >
      <div className="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-end gap-3 sm:flex sm:flex-wrap">
        <label className="flex min-w-0 flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">开始时间</span>
          <input
            type="time"
            value={start}
            onChange={(event) => setStart(event.target.value)}
            className={`${FIELD_CLASS} w-full sm:w-[140px]`}
          />
        </label>
        <span className="pb-2.5 text-[13px] text-pencil">至</span>
        <label className="flex min-w-0 flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">结束时间</span>
          <input
            type="time"
            value={end}
            onChange={(event) => setEnd(event.target.value)}
            className={`${FIELD_CLASS} w-full sm:w-[140px]`}
          />
        </label>
        <Button
          size="sm"
          className="col-span-3 w-full sm:col-span-1 sm:w-auto"
          disabled={update.isPending || !start || !end}
          onClick={() => update.mutate({ quiet_start: start, quiet_end: end })}
        >
          {update.isPending ? "保存中…" : "保存时间"}
        </Button>
        {custom ? (
          <Button
            size="sm"
            variant="ghost"
            className="col-span-3 w-full sm:col-span-1 sm:w-auto"
            disabled={update.isPending}
            onClick={() => update.mutate({ quiet_start: null, quiet_end: null })}
          >
            恢复默认 22:30–07:30
          </Button>
        ) : (
          <Tag tone="muted" className="col-span-3 w-fit sm:col-span-1">
            当前为系统默认
          </Tag>
        )}
      </div>
    </SettingsSection>
  );
}

/**
 * 提醒规则列表。全局规则首次修改时由后端复制为个人覆盖，不会影响其他同学。
 */
function RulesSection({
  rules,
  isLoading,
  isError,
  error,
}: {
  rules: Schemas["RuleOut"][];
  isLoading: boolean;
  isError: boolean;
  error: unknown;
}) {
  const [requestedPage, setRequestedPage] = useState(1);
  const paged = paginateSettingsItems(rules, requestedPage);

  return (
    <SettingsSection
      icon={BellRing}
      title="提醒规则"
      description="关闭后对应提醒不再参与主动路由。网页端只显示应用内记录，手机推送需在登录后的移动 App 中使用。"
    >
      {isLoading ? <SkeletonList rows={3} /> : null}
      {isError ? (
        <p role="alert" className="text-[13px] text-redpen">
          {error instanceof Error ? error.message : "规则加载失败，请刷新重试"}
        </p>
      ) : null}
      {!isLoading && !isError && rules.length === 0 ? (
        <p className="text-[13px] text-pencil">暂无可用规则。</p>
      ) : null}
      <div className="flex flex-col divide-y divide-line-soft">
        {paged.items.map((rule) => (
          <RuleRow key={rule.id} rule={rule} />
        ))}
      </div>
      {paged.pageCount > 1 ? (
        <ListPagination
          page={paged.page}
          pageCount={paged.pageCount}
          total={rules.length}
          label="提醒规则"
          onPageChange={setRequestedPage}
        />
      ) : null}
    </SettingsSection>
  );
}

/**
 * 单条规则：开关与渠道。冷却时长由确定性规则配置，不在前端伪造输入。
 */
function RuleRow({ rule }: { rule: Schemas["RuleOut"] }) {
  const queryClient = useQueryClient();
  const update = useMutation({
    mutationFn: (body: { enabled?: boolean; channel?: "push" | "inapp" | "silent" }) =>
      request("patch", "/api/v1/rules/{rule_id}", { path: { rule_id: rule.id }, body }),
    onSuccess: (updated) => {
      // 先把服务端返回的最终规则写进缓存，再后台重新同步；
      // 即使一次列表请求抖动，开关也不会停留在旧状态。
      queryClient.setQueryData<Schemas["RuleOut"][]>(["rules"], (previous) =>
        previous?.map((item) => (item.trigger_type === updated.trigger_type ? updated : item)),
      );
      void queryClient.invalidateQueries({ queryKey: ["rules"] });
      toast.success("提醒规则已更新");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "规则更新失败"),
  });

  return (
    <div className="flex flex-col gap-3 py-4 first:pt-0 last:pb-0 sm:flex-row sm:items-center">
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-2">
          <p className="text-[14px] font-medium text-ink">{rule.name}</p>
          {rule.quiet_override ? <Tag tone="danger">紧急可突破免打扰</Tag> : null}
        </div>
        <p className="mt-1 text-[12px] leading-[1.6] text-pencil">
          {RULE_DESCRIPTIONS[rule.trigger_type] ?? "该提醒规则的触发条件由系统维护"}
          {rule.cooldown_min > 0 ? ` · 同类冷却 ${rule.cooldown_min} 分钟` : ""}
        </p>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-3 sm:justify-start">
        <select
          value={rule.channel}
          disabled={update.isPending}
          onChange={(event) =>
            update.mutate({ channel: event.target.value as "push" | "inapp" | "silent" })
          }
          aria-label={`${rule.name}的提醒渠道`}
          className="h-8 rounded-btn border border-line-strong bg-surface px-2 text-[12px] text-ink focus:border-pen focus:outline-none disabled:opacity-55"
        >
          <option value="push">手机推送</option>
          <option value="inapp">仅应用内</option>
          <option value="silent">静默记录</option>
        </select>
        <Switch
          checked={rule.enabled}
          disabled={update.isPending}
          onChange={(enabled) => update.mutate({ enabled })}
          label={`${enabledLabel(rule.name)}`}
        />
      </div>
    </div>
  );
}

/** 开关的无障碍名称，避免所有开关都叫“开启” */
function enabledLabel(name: string): string {
  return `启用${name}`;
}

/**
 * 外观设置。偏好保存在当前浏览器，不写入账号，因此不同设备可以分别选择。
 */
function AppearanceSection() {
  const [mode, setMode] = useState<ThemeMode>(getThemeMode);
  const experiment = useWebHomeExperiment();
  const chooseVariant = useChooseWebHomeVariant();

  /** 切换并立即应用主题 */
  function handleChange(next: ThemeMode) {
    setMode(next);
    setThemeMode(next);
  }

  return (
    <SettingsSection
      icon={Palette}
      title="外观"
      description="深色模式会同时调整纸底、卡片、文字与强调色；跟随系统会随 macOS 外观自动切换。"
    >
      <fieldset className="inline-flex flex-wrap gap-1 rounded-btn border border-line bg-paper p-1">
        <legend className="sr-only">主题模式</legend>
        {THEME_OPTIONS.map((option) => {
          const IconComponent = option.icon;
          const active = mode === option.value;
          return (
            <button
              key={option.value}
              type="button"
              aria-pressed={active}
              onClick={() => handleChange(option.value)}
              className={`pressable inline-flex h-8 items-center gap-1.5 rounded-[4px] px-3 text-[12px] font-medium transition-colors ${
                active ? "bg-surface text-pen" : "text-pencil hover:text-ink"
              }`}
            >
              <Icon icon={IconComponent} size="sm" />
              {option.label}
            </button>
          );
        })}
      </fieldset>

      <div className="flex flex-col gap-3 border-t border-line-soft pt-4">
        <div>
          <h3 className="text-[13px] font-medium text-ink">首页布局预览</h3>
          <p className="mt-1 text-[12px] leading-relaxed text-pencil">
            A 为纸感流式，B 为 Bento 模块化。手动预览会同步到当前账号，但不计入自动实验转化。
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          {(
            [
              ["a", "A · 纸感流式"],
              ["b", "B · Bento"],
            ] as const
          ).map(([variant, label]) => (
            <Button
              key={variant}
              size="sm"
              variant={experiment.data?.variant === variant ? "primary" : "secondary"}
              disabled={chooseVariant.isPending || experiment.isLoading}
              onClick={() =>
                chooseVariant.mutate(variant, {
                  onSuccess: () => toast.success(`已切换到 ${label}`),
                  onError: (error) =>
                    toast.error(error instanceof Error ? error.message : "切换失败"),
                })
              }
            >
              {label}
            </Button>
          ))}
          <Button
            size="sm"
            variant="ghost"
            disabled={chooseVariant.isPending || !experiment.data?.manual_override}
            onClick={() =>
              chooseVariant.mutate(null, {
                onSuccess: () => toast.success("已恢复自动分组"),
              })
            }
          >
            恢复自动分组
          </Button>
        </div>
        <p className="text-[11px] text-pencil">
          {experiment.data?.manual_override
            ? "当前为手动预览。"
            : experiment.data?.enabled
              ? `当前为自动分组：${experiment.data.variant.toUpperCase()}。`
              : "自动实验尚未开启，当前默认使用 A。"}
        </p>
      </div>
    </SettingsSection>
  );
}

/**
 * 修改密码。成功后后端撤销全部刷新会话，前端清空令牌并回到登录页。
 */
function SecuritySection() {
  const queryClient = useQueryClient();
  const [oldPassword, setOldPassword] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [error, setError] = useState<string | null>(null);

  const change = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/users/me/password", {
        body: { old_password: oldPassword, password: newPassword },
      }),
    onSuccess: () => {
      toast.success("密码已修改，请用新密码重新登录");
      tokenStore.clear();
      queryClient.clear();
    },
    onError: (caught) => setError(caught instanceof Error ? caught.message : "密码修改失败"),
  });

  /** 校验密码强度与两次输入一致后再请求后端 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    if (newPassword.length < 8 || !/[A-Za-z]/.test(newPassword) || !/\d/.test(newPassword)) {
      setError("新密码至少 8 位，并同时包含字母和数字");
      return;
    }
    if (newPassword !== confirmPassword) {
      setError("两次输入的新密码不一致");
      return;
    }
    change.mutate();
  }

  return (
    <SettingsSection
      icon={ShieldCheck}
      title="账号安全"
      description="管理邮箱验证与登录密码；密码修改成功后，其他设备上的登录会失效。"
    >
      <EmailVerification />

      <form onSubmit={handleSubmit} className="flex flex-col gap-3 border-t border-line-soft pt-5">
        <div className="grid gap-3 sm:grid-cols-3">
          <label className="flex flex-col gap-1.5">
            <span className="text-[12px] font-medium text-ink">原密码</span>
            <input
              type="password"
              value={oldPassword}
              onChange={(event) => setOldPassword(event.target.value)}
              autoComplete="current-password"
              required
              className={FIELD_CLASS}
            />
          </label>
          <label className="flex flex-col gap-1.5">
            <span className="text-[12px] font-medium text-ink">新密码</span>
            <input
              type="password"
              value={newPassword}
              onChange={(event) => setNewPassword(event.target.value)}
              autoComplete="new-password"
              minLength={8}
              maxLength={128}
              required
              className={FIELD_CLASS}
            />
          </label>
          <label className="flex flex-col gap-1.5">
            <span className="text-[12px] font-medium text-ink">确认新密码</span>
            <input
              type="password"
              value={confirmPassword}
              onChange={(event) => setConfirmPassword(event.target.value)}
              autoComplete="new-password"
              minLength={8}
              maxLength={128}
              required
              className={FIELD_CLASS}
            />
          </label>
        </div>
        <p className="text-[11px] text-pencil">至少 8 位，同时包含字母和数字；不强制特殊字符。</p>
        {error ? (
          <p role="alert" className="text-[12px] text-redpen">
            {error}
          </p>
        ) : null}
        <div className="flex justify-end">
          <Button
            type="submit"
            size="sm"
            variant="secondary"
            disabled={change.isPending}
            icon={<Icon icon={KeyRound} size="sm" />}
          >
            {change.isPending ? "修改中…" : "修改密码"}
          </Button>
        </div>
      </form>
    </SettingsSection>
  );
}

/**
 * 邮箱验证状态与验证码确认。状态加载、发送失败、验证失败分别展示，
 * 开发环境仅在 DEV 模式显示接口返回的调试码，生产环境永不展示。
 */
function EmailVerification() {
  const queryClient = useQueryClient();
  const [code, setCode] = useState("");
  const [showConfirm, setShowConfirm] = useState(false);
  const [sendMessage, setSendMessage] = useState<string | null>(null);

  const status = useQuery({
    queryKey: EMAIL_STATUS_QUERY_KEY,
    queryFn: () => request("get", "/api/v1/users/me/email-status"),
  });

  const send = useMutation({
    mutationFn: () => request("post", "/api/v1/auth/verify-email"),
    onSuccess: (result) => {
      setSendMessage(result.message);
      setShowConfirm(true);
      // 若服务端判定邮箱其实已验证，刷新状态后会自动收起验证码表单。
      void queryClient.invalidateQueries({ queryKey: EMAIL_STATUS_QUERY_KEY });
      toast.success(result.message || "验证码已发送");
    },
  });

  const confirm = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/auth/verify-email/confirm", {
        body: { code: code.trim() },
      }),
    onSuccess: (result) => {
      queryClient.setQueryData(EMAIL_STATUS_QUERY_KEY, result);
      setCode("");
      setShowConfirm(false);
      setSendMessage(null);
      toast.success("邮箱已验证");
    },
  });

  const verified = status.data?.verified ?? false;
  const debugCode = import.meta.env.DEV && send.isSuccess ? send.data?.debug_code : undefined;
  const sendError = send.isError
    ? getAccountErrorMessage(send.error, "验证码发送失败，请稍后重试")
    : null;
  const confirmError = confirm.isError
    ? getAccountErrorMessage(confirm.error, "验证码确认失败，请重试")
    : null;

  /** 提交 6 位验证码；空码和非数字由输入约束及后端共同校验。 */
  function handleConfirm(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!/^\d{6}$/.test(code.trim())) {
      toast.error("请输入 6 位数字验证码");
      return;
    }
    confirm.mutate();
  }

  return (
    <fieldset className="flex min-w-0 flex-col gap-3">
      <legend className="sr-only">邮箱验证</legend>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="min-w-0">
          <div className="flex flex-wrap items-center gap-2">
            <p className="text-[13px] font-medium text-ink">登录邮箱</p>
            {status.isLoading ? <Tag tone="muted">状态加载中</Tag> : null}
            {!status.isLoading && !status.isError && verified ? (
              <Tag tone="info">已验证</Tag>
            ) : null}
            {!status.isLoading && !status.isError && !verified ? (
              <Tag tone="warn">未验证</Tag>
            ) : null}
          </div>
          <p className="mt-1 break-all text-[12px] text-pencil">
            {status.data?.email ?? (status.isError ? "邮箱地址暂不可用" : "正在读取邮箱…")}
          </p>
        </div>

        {!status.isLoading && !status.isError && !verified && !showConfirm ? (
          <Button
            type="button"
            size="sm"
            variant="secondary"
            disabled={send.isPending}
            onClick={() => {
              send.reset();
              confirm.reset();
              send.mutate();
            }}
            icon={<Icon icon={MailCheck} size="sm" />}
          >
            {send.isPending ? "发送中…" : "发送验证码"}
          </Button>
        ) : null}
      </div>

      {status.isError ? (
        <div className="flex flex-wrap items-center justify-between gap-2">
          <p role="alert" className="text-[12px] text-redpen">
            {getAccountErrorMessage(status.error, "邮箱验证状态加载失败")}
          </p>
          <Button size="sm" variant="ghost" onClick={() => void status.refetch()}>
            重新加载
          </Button>
        </div>
      ) : null}

      {!verified && showConfirm ? (
        <form
          onSubmit={handleConfirm}
          className="flex flex-col gap-3 rounded-btn bg-paper p-3"
          aria-label="确认邮箱验证码"
        >
          <p className="text-[12px] leading-[1.6] text-pencil">
            {send.isSuccess && sendMessage ? sendMessage : "请输入邮件中的 6 位验证码。"}
          </p>

          {import.meta.env.DEV && debugCode ? (
            <p className="text-[12px] text-ink">
              开发环境验证码：<span className="font-bold tabular-nums">{debugCode}</span>
              <span className="ml-1 text-pencil">（仅本地联调显示）</span>
            </p>
          ) : null}

          <div className="flex flex-wrap items-end gap-2">
            <label htmlFor="email-verification-code" className="flex flex-col gap-1.5">
              <span className="text-[12px] font-medium text-ink">验证码</span>
              <input
                id="email-verification-code"
                type="text"
                inputMode="numeric"
                autoComplete="one-time-code"
                value={code}
                onChange={(event) => setCode(event.target.value.replace(/\D/g, "").slice(0, 6))}
                maxLength={6}
                required
                className={`${FIELD_CLASS} h-9 w-[160px] tabular-nums tracking-[0.18em]`}
              />
            </label>
            <Button type="submit" size="sm" disabled={confirm.isPending || send.isPending}>
              {confirm.isPending ? "验证中…" : "确认验证"}
            </Button>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              disabled={send.isPending || confirm.isPending}
              onClick={() => send.mutate()}
            >
              {send.isPending ? "发送中…" : "重新发送"}
            </Button>
          </div>
        </form>
      ) : null}

      {sendError ? (
        <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
          {sendError}
        </p>
      ) : null}
      {confirmError ? (
        <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
          {confirmError}
        </p>
      ) : null}
    </fieldset>
  );
}

/**
 * 导出当前账号的文字数据。OpenAPI 将文件响应声明为 unknown，
 * 因此使用带 Bearer 令牌的 fetch 读取 Blob，不把令牌放进下载 URL。
 */
async function downloadAccountExport(): Promise<void> {
  const tokens = tokenStore.get();
  if (!tokens)
    throw new ApiError({ code: "NO_TOKEN", message: "登录已失效，请重新登录", status: 401 });

  const response = await fetch(`${getApiOptions().baseUrl}/api/v1/account/export`, {
    method: "POST",
    headers: { Authorization: `Bearer ${tokens.accessToken}` },
  });

  if (!response.ok) {
    const payload = await response.json().catch(() => null);
    throw parseApiError(response.status, payload);
  }

  const blob = await response.blob();
  const objectUrl = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = objectUrl;
  link.download = getExportFilename(response.headers.get("Content-Disposition"));
  document.body.appendChild(link);
  link.click();
  link.remove();
  // 延迟回收，确保浏览器已经开始读取 Blob；失败时也要释放对象 URL。
  window.setTimeout(() => URL.revokeObjectURL(objectUrl), 1000);
}

/**
 * 我的数据：文字 JSON 导出与账号停用。
 * 停用必须提供当前密码和确认文本；后端保留个人数据，之后可用原邮箱密码恢复。
 */
function MyDataSection() {
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const [showDelete, setShowDelete] = useState(false);
  const [password, setPassword] = useState("");
  const [confirmation, setConfirmation] = useState("");
  const [deleteError, setDeleteError] = useState<string | null>(null);

  const exportData = useMutation({
    mutationFn: downloadAccountExport,
    onSuccess: () => toast.success("数据导出已开始下载"),
  });

  const removeAccount = useMutation({
    mutationFn: () =>
      request("delete", "/api/v1/account", {
        body: { password, confirmation: "DELETE" },
      }),
    onSuccess: () => {
      tokenStore.clear();
      queryClient.clear();
      toast.success("账号已停用，数据已保留");
      void navigate({ to: "/login", replace: true });
    },
    onError: (error) => {
      setDeleteError(getAccountErrorMessage(error, "停用失败，请稍后重试"));
    },
  });

  /** 收起或展开停用表单时清空敏感输入与旧错误。 */
  function toggleDeleteForm() {
    setShowDelete((current) => !current);
    setPassword("");
    setConfirmation("");
    setDeleteError(null);
    removeAccount.reset();
  }

  /** 校验密码与确认文本后提交；确认文本统一去除首尾空格。 */
  function handleDelete(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setDeleteError(null);
    if (!password) {
      setDeleteError("请输入当前登录密码");
      return;
    }
    if (confirmation.trim() !== "DELETE") {
      setDeleteError("请输入 DELETE 以确认停用");
      return;
    }
    removeAccount.mutate();
  }

  const canDelete =
    password.length > 0 && confirmation.trim() === "DELETE" && !removeAccount.isPending;

  return (
    <SettingsSection
      icon={FileJson}
      title="我的数据"
      description="导出账号中的个人文字数据，包括资料、课表、待办、通知、转写、纪要与相关记录；不含音频、课件二进制文件、向量、密码或设备令牌。"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <p className="text-[13px] font-medium text-ink">个人数据 JSON</p>
          <p className="mt-1 text-[12px] text-pencil">文件由服务端生成，下载后请妥善保存。</p>
        </div>
        <Button
          type="button"
          size="sm"
          variant="secondary"
          disabled={exportData.isPending}
          onClick={() => exportData.mutate()}
          icon={
            <Icon
              icon={exportData.isPending ? LoaderCircle : Download}
              size="sm"
              className={exportData.isPending ? "animate-spin" : undefined}
            />
          }
        >
          {exportData.isPending ? "正在导出…" : "导出文字数据"}
        </Button>
      </div>

      {exportData.isError ? (
        <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
          {getAccountErrorMessage(exportData.error, "数据导出失败，请稍后重试")}
        </p>
      ) : null}

      <div className="mt-1 flex flex-col gap-3 border-t border-redpen/20 pt-4">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="max-w-[620px]">
            <p className="flex items-center gap-1.5 text-[13px] font-medium text-redpen">
              <Icon icon={TriangleAlert} size="sm" />
              停用账号
            </p>
            <p className="mt-1 text-[12px] leading-[1.7] text-pencil">
              停用后将退出所有设备，课程、待办、纪要和文件会保留。之后可使用原邮箱和密码恢复。
            </p>
          </div>
          <Button
            type="button"
            size="sm"
            variant="danger"
            aria-expanded={showDelete}
            aria-controls="delete-account-form"
            onClick={toggleDeleteForm}
            icon={<Icon icon={Trash2} size="sm" />}
          >
            {showDelete ? "取消停用" : "停用账号"}
          </Button>
        </div>

        {showDelete ? (
          <form
            id="delete-account-form"
            onSubmit={handleDelete}
            className="flex flex-col gap-3 rounded-btn bg-redpen-soft/55 p-3"
          >
            <p id="delete-warning" className="text-[12px] leading-[1.7] text-ink">
              停用后其他设备会立即退出。请输入当前密码，并在下方输入 <strong>DELETE</strong>{" "}
              确认；数据不会被删除。
            </p>
            <div className="grid gap-3 sm:grid-cols-2">
              <label htmlFor="delete-account-password" className="flex flex-col gap-1.5">
                <span className="text-[12px] font-medium text-ink">当前密码</span>
                <input
                  id="delete-account-password"
                  type="password"
                  value={password}
                  onChange={(event) => setPassword(event.target.value)}
                  autoComplete="current-password"
                  maxLength={128}
                  required
                  aria-describedby="delete-warning"
                  className={FIELD_CLASS}
                />
              </label>
              <label htmlFor="delete-account-confirmation" className="flex flex-col gap-1.5">
                <span className="text-[12px] font-medium text-ink">输入 DELETE 确认停用</span>
                <input
                  id="delete-account-confirmation"
                  type="text"
                  value={confirmation}
                  onChange={(event) => setConfirmation(event.target.value)}
                  autoComplete="off"
                  spellCheck={false}
                  maxLength={10}
                  required
                  className={FIELD_CLASS}
                />
              </label>
            </div>

            {deleteError ? (
              <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
                {deleteError}
              </p>
            ) : null}

            <div className="flex justify-end">
              <Button type="submit" size="sm" variant="danger" disabled={!canDelete}>
                {removeAccount.isPending ? "正在停用…" : "确认停用账号"}
              </Button>
            </div>
          </form>
        ) : null}
      </div>
    </SettingsSection>
  );
}

/**
 * 协议与隐私入口。提供可随时查看的完整文本，不把同意记录藏在关于页面。
 */
function LegalAndPrivacySection() {
  return (
    <SettingsSection
      icon={ShieldCheck}
      title="协议与隐私"
      description="查看当前版本的用户协议、隐私政策以及录音和 AI 处理规则。协议更新时，系统会要求重新确认。"
    >
      <div className="flex flex-wrap gap-3">
        <Link
          to="/legal/terms"
          target="_blank"
          className="inline-flex h-9 items-center gap-2 rounded-btn border border-line-strong px-3 text-[13px] font-medium text-ink transition-colors hover:bg-row-hover"
        >
          <Icon icon={FileText} size="sm" />
          用户服务协议
        </Link>
        <Link
          to="/legal/privacy"
          target="_blank"
          className="inline-flex h-9 items-center gap-2 rounded-btn border border-line-strong px-3 text-[13px] font-medium text-ink transition-colors hover:bg-row-hover"
        >
          <Icon icon={ShieldCheck} size="sm" />
          隐私政策
        </Link>
      </div>
      <p className="text-[12px] leading-[1.7] text-pencil">
        录音原音默认保留 90
        天；转写和纪要会保留到你删除为止。你可以在纪要详情中删除单条录音及其文字内容。
      </p>
    </SettingsSection>
  );
}

/**
 * 永久注销：独立于“停用账号”，必须输入完整确认文本并明确不可恢复。
 */
function DeleteAccountPermanentlySection() {
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const [showForm, setShowForm] = useState(false);
  const [password, setPassword] = useState("");
  const [confirmation, setConfirmation] = useState("");
  const [error, setError] = useState<string | null>(null);

  const removePermanently = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/account/delete-permanently", {
        body: { password, confirmation: "PERMANENT_DELETE" },
      }),
    onSuccess: () => {
      tokenStore.clear();
      queryClient.clear();
      toast.success("账号已永久注销，数据删除流程已提交");
      void navigate({ to: "/login", replace: true });
    },
    onError: (reason) => {
      setError(getAccountErrorMessage(reason, "永久注销失败，请稍后重试"));
    },
  });

  /** 展开或收起表单时清空密码、确认文本和旧错误。 */
  function toggleForm() {
    setShowForm((current) => !current);
    setPassword("");
    setConfirmation("");
    setError(null);
    removePermanently.reset();
  }

  /** 校验不可恢复确认后提交，避免误点普通删除按钮。 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    if (!password) {
      setError("请输入当前登录密码");
      return;
    }
    if (confirmation.trim() !== "PERMANENT_DELETE") {
      setError("请完整输入 PERMANENT_DELETE");
      return;
    }
    removePermanently.mutate();
  }

  const canSubmit =
    password.length > 0 &&
    confirmation.trim() === "PERMANENT_DELETE" &&
    !removePermanently.isPending;

  return (
    <SettingsSection
      icon={TriangleAlert}
      title="永久注销账号"
      description="永久删除账号及业务数据，不可恢复。与上方“停用账号”不同，停用会保留数据并允许恢复。"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <p className="max-w-[640px] text-[12px] leading-[1.8] text-pencil">
          注销后将无法登录，课程、待办、通知、转写、纪要、AI
          对话和资料记录会被删除；原始音频、图片和课件进入可靠删除流程。备份按 7
          天保留周期到期清除，法律要求保留的安全日志除外。
        </p>
        <Button
          type="button"
          size="sm"
          variant="danger"
          aria-expanded={showForm}
          aria-controls="permanent-delete-form"
          onClick={toggleForm}
          icon={<Icon icon={Trash2} size="sm" />}
        >
          {showForm ? "取消永久注销" : "永久注销"}
        </Button>
      </div>

      {showForm ? (
        <form
          id="permanent-delete-form"
          onSubmit={handleSubmit}
          className="flex flex-col gap-3 rounded-btn bg-redpen-soft/55 p-3"
        >
          <p className="text-[12px] leading-[1.7] text-ink">
            此操作<strong>不可恢复</strong>。请输入当前密码，并完整输入{" "}
            <strong>PERMANENT_DELETE</strong> 确认。
          </p>
          <div className="grid gap-3 sm:grid-cols-2">
            <label htmlFor="permanent-delete-password" className="flex flex-col gap-1.5">
              <span className="text-[12px] font-medium text-ink">当前密码</span>
              <input
                id="permanent-delete-password"
                type="password"
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                autoComplete="current-password"
                maxLength={128}
                required
                className={FIELD_CLASS}
              />
            </label>
            <label htmlFor="permanent-delete-confirmation" className="flex flex-col gap-1.5">
              <span className="text-[12px] font-medium text-ink">输入 PERMANENT_DELETE</span>
              <input
                id="permanent-delete-confirmation"
                type="text"
                value={confirmation}
                onChange={(event) => setConfirmation(event.target.value)}
                autoComplete="off"
                spellCheck={false}
                maxLength={20}
                required
                className={FIELD_CLASS}
              />
            </label>
          </div>
          {error ? (
            <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
              {error}
            </p>
          ) : null}
          <div className="flex justify-end">
            <Button type="submit" size="sm" variant="danger" disabled={!canSubmit}>
              {removePermanently.isPending ? "正在注销…" : "确认永久删除"}
            </Button>
          </div>
        </form>
      ) : null}
    </SettingsSection>
  );
}

/**
 * 登录设备与会话。列表只包含活跃会话；撤销其他设备不会让当前网页立即退出。
 * 旧令牌没有会话编号时 current 可能为 false，此时不假装能准确识别“本机”。
 */
function SessionsSection() {
  const queryClient = useQueryClient();
  const [requestedPage, setRequestedPage] = useState(1);
  const sessions = useQuery({
    queryKey: ["auth", "sessions"],
    queryFn: () => request("get", "/api/v1/auth/sessions"),
  });

  const revoke = useMutation({
    mutationFn: (sessionId: string) =>
      request("delete", "/api/v1/auth/sessions/{session_id}", {
        path: { session_id: sessionId },
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["auth", "sessions"] });
      toast.success("该设备的登录已撤销");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "撤销失败"),
  });

  const pagedSessions = paginateSettingsItems(sessions.data ?? [], requestedPage);

  const revokeOthers = useMutation({
    mutationFn: () => request("post", "/api/v1/auth/sessions/revoke-others"),
    onSuccess: async (result) => {
      await queryClient.invalidateQueries({ queryKey: ["auth", "sessions"] });
      toast.success(`已退出 ${result.revoked_count} 个其他设备`);
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "退出其他设备失败"),
  });

  return (
    <SettingsSection
      icon={Monitor}
      title="登录设备"
      description="这里显示当前账号的活跃登录会话。撤销后，该设备的刷新令牌立即失效；已签发的访问令牌最多在 15 分钟内自然过期。"
    >
      {sessions.isLoading ? <SkeletonList rows={2} /> : null}
      {sessions.isError ? (
        <p role="alert" className="text-[12px] text-redpen">
          {sessions.error instanceof Error ? sessions.error.message : "登录设备加载失败"}
        </p>
      ) : null}
      {sessions.data && sessions.data.length === 0 ? (
        <p className="text-[13px] text-pencil">暂无活跃会话记录。</p>
      ) : null}
      <div className="flex flex-col divide-y divide-line-soft">
        {pagedSessions.items.map((session) => (
          <div
            key={session.id}
            className="flex flex-wrap items-center gap-3 py-3 first:pt-0 last:pb-0"
          >
            <span className="flex h-9 w-9 items-center justify-center rounded-btn bg-paper text-pencil">
              <Icon icon={Monitor} size="sm" />
            </span>
            <div className="min-w-0 flex-1">
              <p className="flex flex-wrap items-center gap-2 break-words text-[13px] font-medium text-ink [overflow-wrap:anywhere]">
                {session.device_name || session.platform || "未命名设备"}
                {session.current ? <Tag tone="info">当前设备</Tag> : null}
              </p>
              <p className="mt-0.5 text-[12px] leading-relaxed text-pencil">
                登录于 {formatDateTime(session.created_at)} · 有效期至{" "}
                {formatDateTime(session.expires_at)}
              </p>
            </div>
            {!session.current ? (
              <Button
                size="sm"
                variant="ghost"
                disabled={revoke.isPending || revokeOthers.isPending}
                onClick={() => revoke.mutate(session.id)}
              >
                撤销
              </Button>
            ) : null}
          </div>
        ))}
      </div>
      {pagedSessions.pageCount > 1 ? (
        <ListPagination
          page={pagedSessions.page}
          pageCount={pagedSessions.pageCount}
          total={sessions.data?.length ?? 0}
          label="登录设备"
          onPageChange={setRequestedPage}
        />
      ) : null}
      <div className="flex justify-end">
        <Button
          size="sm"
          variant="secondary"
          disabled={
            revokeOthers.isPending ||
            revoke.isPending ||
            !sessions.data?.some((item) => !item.current)
          }
          onClick={() => {
            if (window.confirm("确定退出除当前设备外的其他登录会话？")) revokeOthers.mutate();
          }}
          icon={<Icon icon={LogOut} size="sm" />}
        >
          {revokeOthers.isPending ? "退出中…" : "退出其他设备"}
        </Button>
      </div>
    </SettingsSection>
  );
}

/**
 * 产品反馈。提交后进入管理端反馈列表，不伪造“已处理”状态。
 */
function FeedbackSection() {
  const pathname = useRouterState({ select: (state) => state.location.pathname });
  const [content, setContent] = useState("");
  const [contact, setContact] = useState("");
  const [submitted, setSubmitted] = useState(false);

  const submit = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/feedback", {
        body: { content: content.trim(), contact: contact.trim() || null, page: pathname },
      }),
    onSuccess: () => {
      setSubmitted(true);
      setContent("");
      setContact("");
      toast.success("反馈已提交，感谢你的建议");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "提交失败"),
  });

  /** 至少两个字才提交，与后端 FeedbackCreate 约束一致 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (content.trim().length < 2) {
      toast.error("请至少写下两个字");
      return;
    }
    setSubmitted(false);
    submit.mutate();
  }

  return (
    <SettingsSection
      icon={MessageSquareText}
      title="意见反馈"
      description="遇到问题或有想要的功能，直接告诉我们。反馈会进入管理端，不会公开展示。"
    >
      <form onSubmit={handleSubmit} className="flex flex-col gap-3">
        <label className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">反馈内容</span>
          <textarea
            value={content}
            onChange={(event) => {
              setContent(event.target.value);
              setSubmitted(false);
            }}
            maxLength={5000}
            rows={4}
            required
            placeholder="例如：希望课表支持周次跳转，或某个页面的手机端布局有问题"
            className="w-full resize-y rounded-btn border border-line-strong bg-surface px-3 py-2.5 text-[13px] leading-[1.65] text-ink placeholder:text-pencil focus:border-pen focus:outline-none"
          />
        </label>
        <label className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">联系方式（可选）</span>
          <input
            value={contact}
            onChange={(event) => setContact(event.target.value)}
            maxLength={200}
            placeholder="邮箱或微信，方便我们追问细节"
            className={FIELD_CLASS}
          />
        </label>
        {submitted ? (
          <p role="status" className="text-[12px] text-ok">
            已收到你的反馈，后续处理状态可在管理端记录中查看。
          </p>
        ) : null}
        <div className="flex justify-end">
          <Button
            type="submit"
            size="sm"
            disabled={submit.isPending}
            icon={
              <Icon
                icon={submit.isPending ? LoaderCircle : MessageSquareText}
                size="sm"
                className={submit.isPending ? "animate-spin" : undefined}
              />
            }
          >
            {submit.isPending ? "提交中…" : "提交反馈"}
          </Button>
        </div>
      </form>
    </SettingsSection>
  );
}

/**
 * 关于与退出。账号 ID 不展示给普通用户，只显示加入日期与当前 Web 版本。
 */
function AboutSection({ createdAt }: { createdAt: string }) {
  const logout = useLogout();
  return (
    <SettingsSection icon={Info} title="关于学委">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="text-[12px] leading-[1.7] text-pencil">
          <p>学委 Web 学生端 · v0.1.0</p>
          <p>加入时间：{formatDate(createdAt)} · 所有 AI 回答均可回看真实依据</p>
        </div>
        <Button
          size="sm"
          variant="ghost"
          disabled={logout.isPending}
          onClick={() => logout.mutate()}
          icon={<Icon icon={LogOut} size="sm" />}
        >
          退出当前账号
        </Button>
      </div>
    </SettingsSection>
  );
}
