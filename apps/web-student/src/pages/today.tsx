import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import {
  Button,
  Card,
  Checkbox,
  EmptyState,
  Icon,
  Input,
  RemindCard,
  SkeletonList,
  Stagger,
  StaggerItem,
  Tag,
} from "@xuewei/ui";
import {
  Bell,
  CheckCircle2,
  LoaderCircle,
  MapPin,
  MessageCircle,
  Plus,
  RefreshCw,
  SlidersHorizontal,
} from "lucide-react";
import { type FormEvent, useState } from "react";
import { toast } from "sonner";
import { BentoHome } from "../components/bento-home";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import { type DashboardData, DashboardEditor, TodayDashboard } from "../components/today-dashboard";
import { useCurrentUser } from "../lib/auth";
import { resetDashboardConfig } from "../lib/dashboard";
import { useDashboardConfig } from "../lib/dashboard-hooks";
import {
  trackExperimentConversion,
  useExperimentTracking,
  useWebHomeExperiment,
} from "../lib/experiments";
import { shortTime, weekdayName } from "../lib/format";
import { buildTodoQuestion } from "../lib/next-actions";
import {
  optimisticallySetTodoStatus,
  refreshTodoQueries,
  rollbackTodoStatus,
} from "../lib/todo-status";

/** 课程状态到标签文案的映射，状态由服务端计算，客户端不自行推算 */
const COURSE_STATUS: Record<string, { label: string; tone: "info" | "warn" | "muted" }> = {
  ongoing: { label: "正在上课", tone: "warn" },
  ended: { label: "已结束", tone: "muted" },
  scheduled: { label: "待上课", tone: "info" },
  cancelled: { label: "已停课", tone: "muted" },
  moved: { label: "已调课", tone: "muted" },
};

/** DDL 紧急度到标签的映射 */
const URGENCY_TONE: Record<string, "danger" | "warn" | "info" | "muted"> = {
  overdue: "danger",
  within_1h: "danger",
  within_24h: "warn",
  within_72h: "info",
  normal: "info",
  none: "muted",
};

/**
 * 今日流。首屏只有今天：教学周 → 荧光笔提醒卡 → 课程时间轴 → 待办。
 * 数据来自 GET /today 聚合接口，不做二次计算。
 */
export function TodayPage() {
  const { data, isLoading, isError, error, refetch } = useQuery({
    queryKey: ["today"],
    queryFn: () => request("get", "/api/v1/today"),
    // 手动刷新或后台失效时保留已有今日内容，避免整页闪回骨架。
    placeholderData: (previous) => previous,
  });
  const { data: user } = useCurrentUser();
  const experiment = useWebHomeExperiment();
  const experimentVariant = experiment.data?.variant ?? "a";
  const [editorOpen, setEditorOpen] = useState(false);
  const {
    config: dashboard,
    setConfig: updateDashboard,
    syncState,
    retrySync,
  } = useDashboardConfig(user?.id);

  /** 恢复默认模块与顺序，并提示用户操作结果。 */
  function handleReset() {
    updateDashboard(resetDashboardConfig(user?.id));
    toast.success("已恢复默认看板");
  }

  const isVisible = (id: string) => dashboard.some((widget) => widget.id === id && widget.visible);
  const needsPendingTodos =
    isVisible("metrics") || isVisible("deadline-chart") || isVisible("course-breakdown");
  const allTodos = useQuery({
    queryKey: ["ddls", "dashboard-pending"],
    queryFn: () => request("get", "/api/v1/ddls", { query: { status: "pending", limit: 200 } }),
    staleTime: 30_000,
    enabled: needsPendingTodos,
  });
  const completedTodos = useQuery({
    queryKey: ["ddls", "dashboard-completed"],
    queryFn: () => request("get", "/api/v1/ddls", { query: { status: "completed", limit: 200 } }),
    staleTime: 60_000,
    enabled: isVisible("metrics"),
  });
  const notifications = useQuery({
    queryKey: ["notifications"],
    queryFn: () => request("get", "/api/v1/notifications", { query: { limit: 50 } }),
    staleTime: 30_000,
    enabled: isVisible("notices"),
  });
  const recordings = useQuery({
    queryKey: ["recordings", "dashboard-recent"],
    queryFn: () => request("get", "/api/v1/recordings", { query: { limit: 5 } }),
    staleTime: 30_000,
    enabled: isVisible("recent-minutes") || experimentVariant === "b",
  });

  // 曝光只记录变体和来源，不记录任务、课程或正文；失败不影响首页使用。
  useExperimentTracking(experiment.data);
  if (isLoading && !data) {
    return (
      <div className="flex flex-col gap-6">
        <SkeletonList rows={5} />
      </div>
    );
  }

  if (isError || !data) {
    return (
      <PageState
        kind="network"
        embedded
        title="今日还没有展开"
        description={friendlyErrorMessage(error, "今日安排暂时没有加载出来，请稍后重试。")}
        onRetry={() => void refetch()}
        diagnostic={error}
      />
    );
  }

  const homeData: Omit<DashboardData, "renderCourses" | "renderTodos"> = {
    today: data,
    allTodos: allTodos.data,
    completedTodos: completedTodos.data,
    notifications: notifications.data,
    recordings: recordings.data,
    todosLoading: allTodos.isLoading,
    completedLoading: completedTodos.isLoading,
    notificationsLoading: notifications.isLoading,
    recordingsLoading: recordings.isLoading,
    todosError: allTodos.isError,
    notificationsError: notifications.isError,
    recordingsError: recordings.isError,
    retryTodos: () => void allTodos.refetch(),
    retryNotifications: () => void notifications.refetch(),
    retryRecordings: () => void recordings.refetch(),
  };

  // 只在确有紧急待办时给一个下一步入口，不把今日流改成 Feed。
  const urgentTodo = data.todos.find(
    (todo) =>
      todo.status === "pending" &&
      (todo.is_overdue || todo.urgency === "within_1h" || todo.urgency === "within_24h"),
  );

  /** 课程时间轴由 A/B 两版共用，避免两套课程数据与状态逻辑。 */
  const renderCourses = () => (
    <section>
      <h2 className="mb-3 text-[13px] font-semibold text-pencil">课程</h2>
      {data.courses.length === 0 ? (
        <Card>
          <EmptyState title="今天没有课" description="好好利用这段完整时间。" />
        </Card>
      ) : (
        <Stagger className="flex flex-col gap-3">
          {data.courses.map((course) => (
            <StaggerItem key={course.occurrence_key}>
              <CourseTimelineItem course={course} />
            </StaggerItem>
          ))}
        </Stagger>
      )}
    </section>
  );

  /** 待办清单和快速添加同样由两版共用，操作后仍走原有真实接口。 */
  const renderTodos = () => (
    <section>
      <div className="mb-3 flex items-center justify-between gap-3">
        <h2 className="text-[13px] font-semibold text-pencil">待办</h2>
        <div className="flex items-center gap-3">
          <Link
            to="/todos"
            search={{ ddl: undefined, notification: undefined }}
            className="text-[12px] font-medium text-pen"
          >
            全部待办
          </Link>
          <RefreshButton />
        </div>
      </div>
      <QuickAddTodo />
      <div className="mt-3 flex flex-col gap-3">
        {data.todos.length === 0 ? (
          <Card>
            <EmptyState
              icon={<Icon icon={CheckCircle2} size="lg" />}
              title="没有待办"
              description="可以在上方手动添加，也可以从通知解析或纪要确认后写入。"
            />
          </Card>
        ) : (
          <Stagger className="flex flex-col gap-3">
            {data.todos.map((todo) => (
              <StaggerItem key={todo.id}>
                <TodoItem todo={todo} />
              </StaggerItem>
            ))}
          </Stagger>
        )}
      </div>
    </section>
  );

  return (
    <div className="flex flex-col gap-8">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="mb-1 text-[13px] text-pencil">
            {data.teaching_week ? `第 ${data.teaching_week} 教学周` : "未设置学期"}
            {data.week_type && data.week_type !== "all"
              ? ` · ${data.week_type === "odd" ? "单周" : "双周"}`
              : ""}
            {" · "}
            {weekdayName(data.weekday)}
            {data.holiday_name ? ` · ${data.holiday_name}` : ""}
          </p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">今日</h1>
        </div>
        <Button
          size="sm"
          variant="secondary"
          onClick={() => setEditorOpen(true)}
          icon={<Icon icon={SlidersHorizontal} size="sm" />}
        >
          自定义看板
        </Button>
      </header>
      {syncState === "error" ? (
        <p role="status" className="-mt-4 text-[12px] text-pencil">
          看板修改已保存在本机，但尚未同步到云端。
          <button
            type="button"
            className="ml-1 text-pen underline-offset-2 hover:underline"
            onClick={retrySync}
          >
            立即重试
          </button>
        </p>
      ) : null}

      {/* 荧光笔提醒卡：主动提醒的视觉母题，只在这里出现 */}
      {data.briefing ? (
        <RemindCard icon={<Icon icon={Bell} size="sm" />} label={data.briefing.title}>
          {data.briefing.text}
        </RemindCard>
      ) : null}

      {urgentTodo ? (
        <Link
          to="/assistant"
          search={{ q: buildTodoQuestion(urgentTodo), courseId: undefined }}
          className="pressable flex items-center justify-between gap-3 rounded-btn border border-line bg-surface px-4 py-3 text-[13px] text-ink hover:border-line-strong hover:bg-row-hover"
        >
          <span className="flex min-w-0 items-center gap-2.5">
            <Icon icon={MessageCircle} size="sm" className="shrink-0 text-pen" />
            <span className="truncate">
              {urgentTodo.is_overdue
                ? `「${urgentTodo.title}」已截止，看看怎么补救`
                : `先拆解「${urgentTodo.title}」的下一步`}
            </span>
          </span>
          <span className="shrink-0 text-[12px] font-medium text-pen">问问学委</span>
        </Link>
      ) : null}

      {experimentVariant === "b" ? (
        <BentoHome {...homeData} renderCourses={renderCourses} renderTodos={renderTodos} />
      ) : (
        <div data-home-variant="a">
          <TodayDashboard
            config={dashboard}
            {...homeData}
            renderCourses={renderCourses}
            renderTodos={renderTodos}
          />
        </div>
      )}

      <DashboardEditor
        open={editorOpen}
        config={dashboard}
        onChange={updateDashboard}
        onClose={() => setEditorOpen(false)}
        onReset={handleReset}
      />
    </div>
  );
}

/**
 * 时间轴上的一条课程。左侧时间、右侧卡片；正在上的课用红笔呼吸点标记。
 */
function CourseTimelineItem({ course }: { course: Schemas["CourseOccurrence"] }) {
  const status = COURSE_STATUS[course.status] ?? { label: course.status, tone: "muted" as const };
  const isOngoing = course.status === "ongoing";

  return (
    <div className="flex gap-4">
      <div className="w-12 shrink-0 pt-3.5 text-right text-[13px] font-semibold text-pencil tabular-nums">
        {shortTime(course.start_time)}
      </div>

      <div className="relative flex flex-col items-center">
        <span
          className={`mt-4 h-2 w-2 shrink-0 rounded-full ${isOngoing ? "breathe bg-redpen" : "bg-pen"}`}
          aria-hidden="true"
        />
        <span className="line-grow mt-1 w-px flex-1 bg-line-strong" aria-hidden="true" />
      </div>

      <Card lift className={`flex-1 px-4 py-3.5 ${isOngoing ? "border-pen" : ""}`}>
        <div className="mb-1 flex items-center justify-between gap-3">
          <span className="text-[15px] font-semibold text-ink">{course.course_name}</span>
          <Tag tone={status.tone}>{status.label}</Tag>
        </div>
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[13px] text-pencil">
          <span className="tabular-nums">
            {shortTime(course.start_time)} - {shortTime(course.end_time)}
          </span>
          {course.room ? (
            <span className="inline-flex items-center gap-1">
              <Icon icon={MapPin} size="sm" />
              {course.room}
            </span>
          ) : null}
          {course.teacher ? <span>{course.teacher}</span> : null}
        </div>
        {course.changed && course.change_note ? (
          <p className="mt-2 text-[12px] text-redpen">{course.change_note}</p>
        ) : null}
      </Card>
    </div>
  );
}

/**
 * 待办卡。左侧竖条：硬 DDL 最后一小时与已逾期用红笔，其余用钢笔蓝。
 */
function TodoItem({ todo }: { todo: Schemas["DdlOut"] }) {
  const queryClient = useQueryClient();
  const experiment = useWebHomeExperiment();
  const [completing, setCompleting] = useState(false);
  const done = completing || todo.status === "completed";
  const isUrgent = !done && (todo.urgency === "overdue" || todo.urgency === "within_1h");
  const tone = URGENCY_TONE[todo.urgency] ?? "info";

  /** 先给出完成反馈；接口失败时恢复缓存并说明原因。 */
  const complete = useMutation({
    // 今日页只处理未完成项；固定完成动作，避免乐观更新后改变请求分支。
    mutationFn: () =>
      request("post", "/api/v1/ddls/{ddl_id}/complete", {
        path: { ddl_id: todo.id },
      }),
    onMutate: async () => {
      setCompleting(true);
      return {
        snapshots: await optimisticallySetTodoStatus(queryClient, todo.id, "completed"),
      };
    },
    onSuccess: async () => {
      await refreshTodoQueries(queryClient);
      trackExperimentConversion(experiment.data, "ddl_complete");
      toast.success("已完成，帮你从今天的待办里移走了");
    },
    onError: (error, _variables, context) => {
      if (context) rollbackTodoStatus(queryClient, context.snapshots);
      setCompleting(false);
      toast.error(friendlyErrorMessage(error, "操作失败，请稍后重试"));
    },
  });

  return (
    <Card className="flex items-center gap-3 px-4 py-3.5">
      <Checkbox
        checked={done}
        onChange={() => complete.mutate()}
        disabled={complete.isPending || done}
        label={`标记「${todo.title}」为已完成`}
        className="h-[22px] w-[22px]"
      />
      <span
        className={`h-9 w-[3px] shrink-0 rounded-[2px] ${isUrgent ? "bg-redpen" : "bg-pen"}`}
        aria-hidden="true"
      />
      <Link
        to="/todos/$ddlId"
        params={{ ddlId: todo.id }}
        className="min-w-0 flex-1 rounded-btn focus-visible:outline-2"
        aria-label={`查看待办详情：${todo.title}`}
      >
        <div className="mb-0.5 truncate text-[15px] font-semibold text-ink hover:text-pen">
          {todo.title}
        </div>
        <div className={`text-[13px] ${isUrgent ? "font-medium text-redpen" : "text-pencil"}`}>
          {todo.remaining_text ?? (todo.due_at ? "已设截止时间" : "未设截止时间")}
          {todo.course_name ? ` · ${todo.course_name}` : ""}
        </div>
      </Link>
      {complete.isPending ? (
        <Icon icon={LoaderCircle} size="sm" className="animate-spin text-pencil" />
      ) : (
        <Tag tone={tone}>{todo.hardness === "hard" ? "硬 DDL" : "软 DDL"}</Tag>
      )}
    </Card>
  );
}

/**
 * 快速新增待办。
 * 只收标题和可选截止时间；截止时间按本地 Asia/Shanghai 转成带时区 ISO，
 * 解析失败时不发送请求，避免把错误日期写入正式时间轴。
 */
function QuickAddTodo() {
  const queryClient = useQueryClient();
  const [open, setOpen] = useState(false);
  const [title, setTitle] = useState("");
  const [dueLocal, setDueLocal] = useState("");
  const [error, setError] = useState<string | null>(null);

  const create = useMutation({
    mutationFn: (dueAt: string | null) =>
      request("post", "/api/v1/ddls", {
        body: {
          title: title.trim(),
          due_at: dueAt,
          source: "manual",
          hardness: "soft",
          kind: "other",
          priority: "normal",
        },
      }),
    onSuccess: async () => {
      setTitle("");
      setDueLocal("");
      setError(null);
      setOpen(false);
      await queryClient.invalidateQueries({ queryKey: ["today"] });
      toast.success("待办已添加");
    },
    onError: (caught) => setError(caught instanceof Error ? caught.message : "添加失败"),
  });

  /** 校验标题与本地时间，再提交 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!title.trim()) {
      setError("请先填写要做的事");
      return;
    }
    let dueAt: string | null = null;
    if (dueLocal) {
      // datetime-local 不含时区；中国用户统一按 UTC+8 解释，与产品时区一致。
      const parsed = new Date(`${dueLocal}:00+08:00`);
      if (Number.isNaN(parsed.getTime())) {
        setError("截止时间格式不正确");
        return;
      }
      dueAt = parsed.toISOString();
    }
    setError(null);
    create.mutate(dueAt);
  }

  if (!open) {
    return (
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="pressable flex min-h-11 w-full items-center justify-center gap-1.5 rounded-btn border border-dashed border-line-strong text-[13px] text-pencil transition-colors hover:bg-row-hover hover:text-ink"
      >
        <Icon icon={Plus} size="sm" />
        手动添加待办
      </button>
    );
  }

  return (
    <Card className="px-4 py-3.5">
      <form onSubmit={handleSubmit} className="flex flex-col gap-3">
        <div className="flex flex-col gap-2 sm:flex-row">
          <Input
            value={title}
            onChange={(event) => setTitle(event.target.value)}
            maxLength={300}
            autoFocus
            placeholder="要做什么？例如：提交实验报告"
            aria-label="待办标题"
          />
          <input
            type="datetime-local"
            value={dueLocal}
            onChange={(event) => setDueLocal(event.target.value)}
            aria-label="截止时间（可选）"
            className="h-9 rounded-btn border border-line-strong bg-surface px-3 text-[12px] text-ink focus:border-pen focus:outline-none sm:w-[210px]"
          />
        </div>
        {error ? (
          <p role="alert" className="text-[12px] text-redpen">
            {error}
          </p>
        ) : null}
        <div className="flex items-center justify-end gap-2">
          <Button
            type="button"
            size="sm"
            variant="ghost"
            onClick={() => setOpen(false)}
            disabled={create.isPending}
          >
            取消
          </Button>
          <Button
            type="submit"
            size="sm"
            disabled={create.isPending}
            icon={
              <Icon
                icon={create.isPending ? LoaderCircle : Plus}
                size="sm"
                className={create.isPending ? "animate-spin" : undefined}
              />
            }
          >
            {create.isPending ? "添加中…" : "添加"}
          </Button>
        </div>
      </form>
    </Card>
  );
}

/** 手动刷新今日聚合数据；请求中按钮转圈，避免重复点击 */
function RefreshButton() {
  const queryClient = useQueryClient();
  const [refreshing, setRefreshing] = useState(false);

  /** 强制重新请求今日数据，完成后恢复按钮状态 */
  async function handleRefresh() {
    setRefreshing(true);
    try {
      await queryClient.invalidateQueries({ queryKey: ["today"] });
      await queryClient.refetchQueries({ queryKey: ["today"], type: "active" });
    } finally {
      setRefreshing(false);
    }
  }

  return (
    <button
      type="button"
      onClick={() => void handleRefresh()}
      disabled={refreshing}
      className="pressable inline-flex h-8 items-center gap-1 rounded-btn px-2 text-[12px] text-pencil hover:bg-row-hover hover:text-ink disabled:opacity-55"
    >
      <Icon icon={RefreshCw} size="sm" className={refreshing ? "animate-spin" : undefined} />
      刷新
    </button>
  );
}
