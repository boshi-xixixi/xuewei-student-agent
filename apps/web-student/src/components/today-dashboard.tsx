import { Link } from "@tanstack/react-router";
import type { Schemas } from "@xuewei/api-client";
import { Button, Card, Icon, Progress, Tag } from "@xuewei/ui";
import {
  ArrowDown,
  ArrowUp,
  Bell,
  BookOpen,
  CalendarClock,
  CheckCircle2,
  ChevronRight,
  Clock3,
  Eye,
  EyeOff,
  FileText,
  ListChecks,
  RotateCcw,
  SlidersHorizontal,
} from "lucide-react";
import { type ReactNode, useEffect, useRef } from "react";
import { createPortal } from "react-dom";
import type { DashboardConfig, DashboardWidgetId } from "../lib/dashboard";
import { buildDeadlineBars } from "../lib/dashboard";
import { formatDateTime } from "../lib/format";

/** 看板模块的中文名称与说明，编辑面板和模块标题共用同一份配置。 */
export const WIDGET_META: Record<DashboardWidgetId, { title: string; description: string }> = {
  metrics: { title: "学习概览", description: "待办、逾期、本周完成与未读提醒" },
  "deadline-chart": { title: "未来 7 天截止", description: "按截止日期统计未完成待办" },
  "course-breakdown": { title: "待办课程分布", description: "哪些课程占了更多待办" },
  "tonight-plan": { title: "今晚计划", description: "已确认学习计划的真实进度" },
  notices: { title: "通知与提醒", description: "待确认通知和最近未读提醒" },
  courses: { title: "今日课程", description: "今天的课程时间轴" },
  todos: { title: "待办清单", description: "快速添加、完成和查看 DDL" },
  "recent-minutes": { title: "最近纪要", description: "最近的录音与转写状态" },
};

/** 看板所需数据；由 TodayPage 查询后传入，展示组件不自行发请求。 */
export interface DashboardData {
  today: Schemas["TodayResponse"];
  allTodos?: Schemas["DdlOut"][];
  completedTodos?: Schemas["DdlOut"][];
  notifications?: Schemas["NotificationOut"][];
  recordings?: Schemas["RecordingOut"][];
  todosLoading: boolean;
  completedLoading: boolean;
  notificationsLoading: boolean;
  recordingsLoading: boolean;
  todosError: boolean;
  notificationsError: boolean;
  recordingsError: boolean;
  retryTodos: () => void;
  retryNotifications: () => void;
  retryRecordings: () => void;
}

interface DashboardProps extends DashboardData {
  config: DashboardConfig;
  /** 渲染今日课程时间轴，复用现有业务组件。 */
  renderCourses: () => ReactNode;
  /** 渲染待办清单与快速添加，复用现有业务组件。 */
  renderTodos: () => ReactNode;
}

/**
 * 今日可配置看板。
 * 模块顺序完全由 config 决定；宽屏把图表类模块放入双列网格，清单保持整行。
 */
export function TodayDashboard({ config, ...data }: DashboardProps) {
  const visible = config.filter((widget) => widget.visible);
  const rows: ReactNode[] = [];
  for (let index = 0; index < visible.length; index += 1) {
    const widget = visible[index];
    const next = visible[index + 1];
    const isWide =
      widget.id === "metrics" ||
      widget.id === "courses" ||
      widget.id === "todos" ||
      widget.id === "recent-minutes";
    const nextIsCompact =
      next &&
      next.id !== "metrics" &&
      next.id !== "courses" &&
      next.id !== "todos" &&
      next.id !== "recent-minutes";

    /** 相邻的两个普通模块组成一行，保持 DOM 顺序与视觉顺序一致。 */
    if (!isWide && nextIsCompact) {
      rows.push(
        <div key={`${widget.id}-${next.id}`} className="dashboard-split">
          {[widget, next].map((item) => (
            <section
              key={item.id}
              aria-label={WIDGET_META[item.id].title}
              className="dashboard-tile"
            >
              <WidgetRenderer id={item.id} {...data} />
            </section>
          ))}
        </div>,
      );
      index += 1;
      continue;
    }

    rows.push(
      <section
        key={widget.id}
        aria-label={WIDGET_META[widget.id].title}
        className={isWide ? "dashboard-wide" : "dashboard-tile"}
      >
        <WidgetRenderer id={widget.id} {...data} />
      </section>,
    );
  }
  return <div className="dashboard-grid">{rows}</div>;
}

/** 根据模块 ID 渲染对应内容；新增模块需同步 WIDGET_META 与默认配置。 */
function WidgetRenderer({
  id,
  renderCourses,
  renderTodos,
  ...data
}: DashboardData & {
  id: DashboardWidgetId;
  renderCourses: () => ReactNode;
  renderTodos: () => ReactNode;
}) {
  switch (id) {
    case "metrics":
      return <MetricsWidget {...data} />;
    case "deadline-chart":
      return <DeadlineChartWidget todos={data.allTodos} loading={data.todosLoading} />;
    case "course-breakdown":
      return <CourseBreakdownWidget todos={data.allTodos} loading={data.todosLoading} />;
    case "tonight-plan":
      return <TonightPlanWidget plan={data.today.tonight_plan} />;
    case "notices":
      return (
        <NoticesWidget
          today={data.today}
          notifications={data.notifications}
          loading={data.notificationsLoading}
          error={data.notificationsError}
          onRetry={data.retryNotifications}
        />
      );
    case "recent-minutes":
      return (
        <RecentMinutesWidget
          recordings={data.recordings}
          loading={data.recordingsLoading}
          error={data.recordingsError}
          onRetry={data.retryRecordings}
        />
      );
    case "courses":
      return renderCourses();
    case "todos":
      return renderTodos();
  }
}

/** 看板模块统一标题；操作区可放链接或刷新。 */
function WidgetHeader({
  title,
  hint,
  action,
}: {
  title: string;
  hint?: string;
  action?: ReactNode;
}) {
  return (
    <header className="mb-4 flex items-start justify-between gap-3">
      <div>
        <h2 className="text-[14px] font-semibold text-ink">{title}</h2>
        {hint ? <p className="mt-1 text-[11px] text-pencil">{hint}</p> : null}
      </div>
      {action}
    </header>
  );
}

/** 概览指标卡；所有数字均来自真实列表或今日聚合。 */
export function MetricsWidget({
  today,
  allTodos,
  completedTodos,
  todosLoading,
  completedLoading,
}: DashboardData) {
  const pending = allTodos?.filter((todo) => todo.status === "pending") ?? [];
  const overdue = pending.filter((todo) => todo.is_overdue).length;
  const weekAgo = startOfWeek();
  const completedThisWeek = completedTodos?.filter(
    (todo) => todo.completed_at && new Date(todo.completed_at).getTime() >= weekAgo,
  ).length;
  const metrics = [
    {
      label: "待完成",
      value: todosLoading ? "—" : pending.length,
      unit: "项",
      hint: today.todos.length ? `今日流展示 ${today.todos.length} 项` : "暂无待办",
      icon: ListChecks,
    },
    {
      label: "已逾期",
      value: todosLoading ? "—" : overdue,
      unit: "项",
      hint: overdue > 0 ? "优先处理已过期事项" : "没有逾期记录",
      icon: CalendarClock,
      alert: overdue > 0,
    },
    {
      label: "本周完成",
      value: completedLoading ? "—" : (completedThisWeek ?? 0),
      unit: "项",
      hint: "按完成时间统计",
      icon: CheckCircle2,
    },
    {
      label: "未读提醒",
      value: today.unread_notification_count ?? 0,
      unit: "条",
      hint: `${today.pending_notice_count ?? 0} 条通知待确认`,
      icon: Bell,
    },
  ];
  return (
    <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
      {metrics.map((metric) => (
        <Card key={metric.label} className="px-4 py-4">
          <div className="flex items-center gap-1.5 text-[12px] text-pencil">
            <Icon icon={metric.icon} size="sm" />
            {metric.label}
          </div>
          <div
            className={`mt-3 font-display text-[30px] font-semibold tabular-nums leading-none tracking-[-.04em] ${
              metric.alert ? "text-redpen" : "text-ink"
            }`}
          >
            {metric.value}
            <span className="ml-1 font-sans text-[11px] font-normal text-pencil">
              {metric.unit}
            </span>
          </div>
          <p className="mt-2 truncate text-[11px] text-pencil">{metric.hint}</p>
        </Card>
      ))}
    </div>
  );
}

/** 本周一零点，与“本周完成”统计口径一致。 */
function startOfWeek(): number {
  const now = new Date();
  const day = now.getDay();
  const offset = day === 0 ? 6 : day - 1;
  const monday = new Date(now);
  monday.setHours(0, 0, 0, 0);
  monday.setDate(monday.getDate() - offset);
  return monday.getTime();
}

/** 未来 7 天截止分布，纯 CSS 柱形图；数值直接标在柱顶，不靠颜色 alone 传达信息。 */
function DeadlineChartWidget({
  todos,
  loading,
}: {
  todos?: Schemas["DdlOut"][];
  loading: boolean;
}) {
  const days = buildDeadlineBars(todos ?? []);
  const max = Math.max(1, ...days.map((day) => day.count));
  const total = days.reduce((sum, day) => sum + day.count, 0);
  return (
    <Card className="h-full px-5 py-5">
      <WidgetHeader
        title="未来 7 天截止"
        hint={loading ? "正在统计…" : `共 ${total} 项；不含已逾期和无截止时间`}
        action={
          <LinkButton
            to="/todos"
            search={{ ddl: undefined, notification: undefined }}
            label="全部待办"
          />
        }
      />
      <div
        className="flex h-[142px] items-end justify-between gap-2"
        role="img"
        aria-label={`未来七天截止待办，共 ${total} 项`}
      >
        {days.map((day) => (
          <div
            key={day.key}
            className="flex h-full min-w-0 flex-1 flex-col items-center justify-end gap-2"
          >
            <span className="text-[11px] font-medium tabular-nums text-pencil">
              {day.count || ""}
            </span>
            <div className="relative h-[92px] w-full max-w-[30px] overflow-hidden rounded-t-sm bg-paper">
              <div
                className="absolute inset-x-0 bottom-0 rounded-t-[3px] bg-pen/75 transition-[height] duration-300"
                style={{
                  height: `${day.count ? Math.max(8, (day.count / max) * 100) : 2}%`,
                  opacity: day.count ? 1 : 0.16,
                }}
              />
            </div>
            <span className="whitespace-nowrap text-[10px] text-pencil">{day.label}</span>
          </div>
        ))}
      </div>
    </Card>
  );
}

/** 课程待办分布；最多展示前 5 门，其他课程不合并伪造占比。 */
function CourseBreakdownWidget({
  todos,
  loading,
}: {
  todos?: Schemas["DdlOut"][];
  loading: boolean;
}) {
  const pending = (todos ?? []).filter((todo) => todo.status === "pending");
  const counts = new Map<string, { name: string; count: number }>();
  for (const todo of pending) {
    const key = todo.course_id ?? "other";
    const current = counts.get(key);
    if (current) current.count += 1;
    else counts.set(key, { name: todo.course_name || "未关联课程", count: 1 });
  }
  const rows = [...counts.values()].sort((a, b) => b.count - a.count).slice(0, 5);
  const max = Math.max(1, ...rows.map((row) => row.count));
  return (
    <Card className="h-full px-5 py-5">
      <WidgetHeader
        title="待办课程分布"
        hint={loading ? "正在统计…" : `共 ${pending.length} 项待完成，最多显示 5 类`}
        action={<Icon icon={BookOpen} size="sm" className="text-pencil" />}
      />
      {rows.length === 0 ? (
        <p className="py-8 text-center text-[12px] text-pencil">暂无待办，课程分布会在这里出现。</p>
      ) : (
        <ul className="flex flex-col gap-3">
          {rows.map((row) => (
            <li key={row.name}>
              <div className="mb-1.5 flex items-center justify-between gap-3 text-[12px]">
                <span className="truncate text-ink-soft">{row.name}</span>
                <span className="shrink-0 tabular-nums text-pencil">{row.count} 项</span>
              </div>
              <div className="h-[4px] overflow-hidden rounded-full bg-line-soft">
                <div
                  className="h-full origin-left rounded-full bg-pen/65"
                  style={{ transform: `scaleX(${row.count / max})` }}
                />
              </div>
            </li>
          ))}
        </ul>
      )}
    </Card>
  );
}

/** 今晚计划摘要；进入独立页面生成、确认和更新真实计划。 */
export function TonightPlanWidget({ plan }: { plan?: Schemas["TonightPlanSummary"] | null }) {
  const progress = plan && plan.total_items > 0 ? plan.completed_items / plan.total_items : 0;
  return (
    <Card className="h-full px-5 py-5">
      <WidgetHeader
        title="今晚计划"
        hint="来自已创建的学习计划"
        action={
          <span className="flex items-center gap-2">
            <Link
              to="/focus"
              search={{ ddl: undefined, subtask: undefined, planItem: undefined }}
              aria-label="打开专注计时器"
              className="text-pencil hover:text-pen"
            >
              <Icon icon={Clock3} size="sm" />
            </Link>
            <Tag tone={plan ? "info" : "muted"}>{plan ? "进行中" : "未安排"}</Tag>
          </span>
        }
      />
      {plan ? (
        <div className="flex flex-col gap-4">
          <div>
            <p className="text-[14px] font-medium leading-relaxed text-ink">
              {plan.next_title ?? "今晚的任务都已完成"}
            </p>
            <p className="mt-1 text-[11px] text-pencil">
              {plan.completed_items}/{plan.total_items} 项完成 · 预计 {plan.estimated_minutes} 分钟
            </p>
          </div>
          <Progress value={progress} hint={`${Math.round(progress * 100)}%`} />
          <Link
            to="/tonight"
            className="inline-flex items-center gap-0.5 text-[11px] font-medium text-pen"
          >
            打开计划
            <Icon icon={ChevronRight} size="sm" />
          </Link>
        </div>
      ) : (
        <div className="flex min-h-[92px] flex-col justify-center">
          <p className="text-[13px] text-ink-soft">今晚还没有学习计划。</p>
          <p className="mt-1 text-[11px] leading-relaxed text-pencil">
            按截止时间和预计耗时生成建议，确认后再开始。
          </p>
          <Link
            to="/tonight"
            className="mt-2 inline-flex w-fit items-center gap-0.5 text-[11px] font-medium text-pen"
          >
            安排今晚
            <Icon icon={ChevronRight} size="sm" />
          </Link>
        </div>
      )}
    </Card>
  );
}

/** 通知模块：待确认数量来自聚合，最近提醒来自通知列表。 */
function NoticesWidget({
  today,
  notifications,
  loading,
  error,
  onRetry,
}: {
  today: Schemas["TodayResponse"];
  notifications?: Schemas["NotificationOut"][];
  loading: boolean;
  error: boolean;
  onRetry: () => void;
}) {
  const recent = notifications?.filter((item) => !item.read_at).slice(0, 3) ?? [];
  return (
    <Card className="h-full px-5 py-5">
      <WidgetHeader
        title="通知与提醒"
        hint={`${today.pending_notice_count ?? 0} 条通知待确认 · ${today.unread_notification_count ?? 0} 条未读提醒`}
        action={<LinkButton to="/notices" label="查看全部" />}
      />
      {loading ? <p className="py-6 text-center text-[12px] text-pencil">正在读取提醒…</p> : null}
      {error ? <InlineRetry onRetry={onRetry} /> : null}
      {!loading && !error && recent.length === 0 ? (
        <p className="py-6 text-center text-[12px] text-pencil">没有未读提醒，保持安静。</p>
      ) : null}
      {!loading && !error && recent.length > 0 ? (
        <ul className="flex flex-col divide-y divide-line-soft">
          {recent.map((item) => (
            <li key={item.id} className="flex items-start gap-2.5 py-2.5 first:pt-0 last:pb-0">
              <span className="mt-1.5 h-1.5 w-1.5 shrink-0 rounded-full bg-amber" />
              <div className="min-w-0">
                <p className="truncate text-[13px] font-medium text-ink">{item.title}</p>
                <p className="mt-0.5 line-clamp-1 text-[11px] text-pencil">{item.body}</p>
              </div>
            </li>
          ))}
        </ul>
      ) : null}
    </Card>
  );
}

const RECORDING_LABELS: Record<string, string> = {
  ready: "已生成纪要",
  transcribed: "已转写",
  processing: "处理中",
  uploaded: "待转写",
  failed: "处理失败",
  interrupted: "已中断",
};

/** 最近纪要：只显示真实录音记录，不把录音时长当作学习专注时长。 */
function RecentMinutesWidget({
  recordings,
  loading,
  error,
  onRetry,
}: {
  recordings?: Schemas["RecordingOut"][];
  loading: boolean;
  error: boolean;
  onRetry: () => void;
}) {
  const recent = recordings?.slice(0, 4) ?? [];
  return (
    <Card className="h-full px-5 py-5">
      <WidgetHeader
        title="最近纪要"
        hint="录音与转写进度"
        action={<LinkButton to="/minutes" label="全部纪要" />}
      />
      {loading ? <p className="py-6 text-center text-[12px] text-pencil">正在读取纪要…</p> : null}
      {error ? <InlineRetry onRetry={onRetry} /> : null}
      {!loading && !error && recent.length === 0 ? (
        <p className="py-6 text-center text-[12px] text-pencil">
          还没有录音，课堂纪要会出现在这里。
        </p>
      ) : null}
      {!loading && !error && recent.length > 0 ? (
        <ul className="flex flex-col divide-y divide-line-soft">
          {recent.map((recording) => (
            <li key={recording.id}>
              <LinkRow
                to="/minutes/$recordingId"
                params={{ recordingId: recording.id }}
                title={formatDateTime(recording.started_at)}
                description={RECORDING_LABELS[recording.status] ?? recording.status}
              />
            </li>
          ))}
        </ul>
      ) : null}
    </Card>
  );
}

/** 通用文字链接，避免每个模块重复链接样式。 */
function LinkButton({
  to,
  label,
  search,
}: {
  to: "/todos" | "/notices" | "/minutes";
  label: string;
  search?: { ddl: undefined; notification: undefined };
}) {
  return (
    <Link
      to={to}
      search={search}
      className="inline-flex shrink-0 items-center gap-0.5 text-[11px] font-medium text-pen"
    >
      {label}
      <Icon icon={ChevronRight} size="sm" />
    </Link>
  );
}

/** 纪要行链接；标题使用时间，状态使用中文映射。 */
function LinkRow({
  to,
  params,
  title,
  description,
}: {
  to: "/minutes/$recordingId";
  params: { recordingId: string };
  title: string;
  description: string;
}) {
  return (
    <Link
      to={to}
      params={params}
      className="flex items-center gap-3 py-2.5 first:pt-0 last:pb-0 hover:opacity-75"
    >
      <Icon icon={FileText} size="sm" className="shrink-0 text-pencil" />
      <span className="min-w-0 flex-1 truncate text-[12px] text-ink">{title}</span>
      <span className="shrink-0 text-[11px] text-pencil">{description}</span>
    </Link>
  );
}

/** 附属数据失败时的模块内重试，不影响其他看板和今日主流程。 */
function InlineRetry({ onRetry }: { onRetry: () => void }) {
  return (
    <button
      type="button"
      onClick={onRetry}
      className="flex min-h-10 w-full items-center justify-center gap-1.5 text-[12px] text-pen hover:bg-row-hover"
    >
      <Icon icon={RotateCcw} size="sm" />
      重新加载这一模块
    </button>
  );
}

/** DIY 编辑面板的属性。 */
export interface DashboardEditorProps {
  open: boolean;
  config: DashboardConfig;
  onChange: (config: DashboardConfig) => void;
  onClose: () => void;
  onReset: () => void;
}

/**
 * 看板 DIY 抽屉。
 * 使用原生 dialog 的模态与焦点管理；排序提供按钮而非拖拽，移动端和键盘都可操作。
 */
export function DashboardEditor({
  open,
  config,
  onChange,
  onClose,
  onReset,
}: DashboardEditorProps) {
  const closeRef = useRef<HTMLButtonElement>(null);
  const panelRef = useRef<HTMLElement>(null);
  const previousFocus = useRef<HTMLElement | null>(null);
  const visibleCount = config.filter((widget) => widget.visible).length;

  // 打开时把焦点移入抽屉，关闭后还给“自定义”按钮；Escape 与原生对话框行为一致。
  useEffect(() => {
    if (!open) return;
    previousFocus.current = document.activeElement as HTMLElement | null;
    closeRef.current?.focus();
    function handleKeyDown(event: KeyboardEvent) {
      if (event.key === "Escape") {
        event.preventDefault();
        onClose();
        return;
      }
      if (event.key !== "Tab" || !panelRef.current) return;
      const focusable = panelRef.current.querySelectorAll<HTMLElement>(
        'button:not([disabled]), a[href], input:not([disabled]), [tabindex="0"]',
      );
      if (focusable.length === 0) return;
      const first = focusable[0];
      const last = focusable[focusable.length - 1];
      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault();
        last.focus();
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault();
        first.focus();
      }
    }
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    document.addEventListener("keydown", handleKeyDown);
    return () => {
      document.body.style.overflow = previousOverflow;
      document.removeEventListener("keydown", handleKeyDown);
      previousFocus.current?.focus();
    };
  }, [open, onClose]);

  if (!open) return null;

  /** 移动模块位置；到边界后按钮禁用，不做无效交换。 */
  function move(index: number, direction: -1 | 1) {
    const target = index + direction;
    if (target < 0 || target >= config.length) return;
    const next = [...config];
    [next[index], next[target]] = [next[target], next[index]];
    onChange(next);
  }

  /** 切换模块显隐；至少保留一个可见模块，避免页面完全空白。 */
  function toggle(index: number) {
    if (config[index].visible && visibleCount === 1) return;
    onChange(
      config.map((widget, itemIndex) =>
        itemIndex === index ? { ...widget, visible: !widget.visible } : widget,
      ),
    );
  }

  return createPortal(
    <div className="dashboard-editor-backdrop">
      <button
        type="button"
        aria-label="关闭自定义看板"
        className="absolute inset-0 h-full w-full cursor-default"
        onClick={onClose}
      />
      <aside
        ref={panelRef}
        className="dashboard-editor"
        role="dialog"
        aria-modal="true"
        aria-labelledby="dashboard-editor-title"
      >
        <header className="flex items-start justify-between gap-4 border-b border-line pb-4">
          <div>
            <h2
              id="dashboard-editor-title"
              className="font-display text-[22px] font-semibold text-ink"
            >
              自定义今日看板
            </h2>
            <p className="mt-1 text-[12px] text-pencil">
              显示需要的模块，用上下按钮调整顺序；配置会同步到当前账号。
            </p>
          </div>
          <Button
            ref={closeRef}
            size="sm"
            variant="ghost"
            onClick={onClose}
            aria-label="完成自定义"
          >
            完成
          </Button>
        </header>
        <div className="flex flex-1 flex-col gap-2 overflow-y-auto py-4">
          {config.map((widget, index) => (
            <div
              key={widget.id}
              className={`flex items-center gap-2 rounded-btn border px-3 py-3 ${widget.visible ? "border-line bg-surface" : "border-transparent bg-paper opacity-65"}`}
            >
              <button
                type="button"
                role="switch"
                aria-checked={widget.visible}
                aria-label={`${widget.visible ? "隐藏" : "显示"}${WIDGET_META[widget.id].title}`}
                onClick={() => toggle(index)}
                className="flex h-8 w-8 shrink-0 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink"
              >
                <Icon icon={widget.visible ? Eye : EyeOff} size="sm" />
              </button>
              <span className="min-w-0 flex-1">
                <span className="block text-[13px] font-medium text-ink">
                  {WIDGET_META[widget.id].title}
                </span>
                <span className="mt-0.5 block truncate text-[11px] text-pencil">
                  {WIDGET_META[widget.id].description}
                </span>
              </span>
              <button
                type="button"
                onClick={() => move(index, -1)}
                disabled={index === 0}
                aria-label={`上移${WIDGET_META[widget.id].title}`}
                className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover disabled:opacity-30"
              >
                <Icon icon={ArrowUp} size="sm" />
              </button>
              <button
                type="button"
                onClick={() => move(index, 1)}
                disabled={index === config.length - 1}
                aria-label={`下移${WIDGET_META[widget.id].title}`}
                className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover disabled:opacity-30"
              >
                <Icon icon={ArrowDown} size="sm" />
              </button>
            </div>
          ))}
        </div>
        <footer className="flex items-center justify-between border-t border-line pt-4">
          <Button
            size="sm"
            variant="ghost"
            onClick={onReset}
            icon={<Icon icon={RotateCcw} size="sm" />}
          >
            恢复默认
          </Button>
          <span className="flex items-center gap-1 text-[11px] text-pencil">
            <Icon icon={SlidersHorizontal} size="sm" />
            {visibleCount} 个模块已显示
          </span>
        </footer>
      </aside>
    </div>,
    document.body,
  );
}
