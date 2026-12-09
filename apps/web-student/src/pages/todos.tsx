import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useSearch } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardBody,
  Checkbox,
  EmptyState,
  Icon,
  Input,
  SkeletonList,
  Tag,
} from "@xuewei/ui";
import { CalendarClock, CheckCircle2, LoaderCircle, Plus } from "lucide-react";
import { type FormEvent, useEffect, useMemo, useRef, useState } from "react";
import { toast } from "sonner";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import {
  optimisticallySetTodoStatus,
  refreshTodoQueries,
  rollbackTodoStatus,
  todoStatusRequest,
} from "../lib/todo-status";

/** 状态筛选；completed 与 all 分开请求，避免一次拉入过多历史 */
type StatusFilter = "pending" | "completed" | "all";

/** 来源到中文标签的映射，未知来源原样展示，避免后续新增类型被吞掉 */
const SOURCE_LABELS: Record<string, string> = {
  manual: "手动添加",
  notice: "通知解析",
  minutes: "课堂纪要",
  material: "课程资料",
};

/** 时间输入框样式 */
const TIME_FIELD_CLASS =
  "h-9 rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink focus:border-pen focus:outline-none";

/**
 * 全部待办页。
 * 与“今日”只展示当天关注项不同，这里按截止时间展示所有未完成和已完成记录，
 * 支持课程筛选、新增、完成/恢复与延期。
 */
export function TodosPage() {
  const search = useSearch({ from: "/app/todos" });
  const highlightId = search.ddl;
  const highlightedRef = useRef(false);
  const [status, setStatus] = useState<StatusFilter>(highlightId ? "all" : "pending");
  const [courseId, setCourseId] = useState("");
  const [showCreate, setShowCreate] = useState(false);
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });
  const todos = useQuery({
    queryKey: ["ddls", status, courseId],
    queryFn: () =>
      request("get", "/api/v1/ddls", {
        query: {
          status,
          course_id: courseId || undefined,
          limit: 200,
        },
      }),
  });

  const pendingCount = useMemo(
    () => todos.data?.filter((todo) => todo.status === "pending").length ?? 0,
    [todos.data],
  );

  // 从全局搜索或提醒进入时，等列表加载后滚动到目标并保留短暂高亮。
  useEffect(() => {
    if (!highlightId || !todos.data || highlightedRef.current) return;
    highlightedRef.current = true;
    window.requestAnimationFrame(() => {
      const target = document.getElementById(`todo-${highlightId}`);
      target?.scrollIntoView({ block: "center", behavior: "smooth" });
    });
  }, [highlightId, todos.data]);

  return (
    <div className="flex flex-col gap-7">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="mb-1 text-[13px] text-pencil">按截止时间排序 · 完成后仍保留记录</p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">待办</h1>
        </div>
        <Button
          size="sm"
          onClick={() => setShowCreate((value) => !value)}
          icon={<Icon icon={Plus} size="sm" />}
        >
          添加待办
        </Button>
      </header>

      {showCreate ? (
        <CreateTodoForm courses={courses.data ?? []} onDone={() => setShowCreate(false)} />
      ) : null}

      <div className="flex flex-wrap items-center justify-between gap-3">
        <div
          className="inline-flex rounded-btn border border-line bg-surface p-1"
          role="tablist"
          aria-label="待办状态"
        >
          {(
            [
              ["pending", "待完成"],
              ["completed", "已完成"],
              ["all", "全部"],
            ] as const
          ).map(([value, label]) => (
            <button
              key={value}
              type="button"
              role="tab"
              aria-selected={status === value}
              onClick={() => setStatus(value)}
              className={`h-8 rounded-[4px] px-3 text-[12px] font-medium transition-colors ${
                status === value ? "bg-pen-soft text-pen" : "text-pencil hover:text-ink"
              }`}
            >
              {label}
            </button>
          ))}
        </div>
        <select
          value={courseId}
          onChange={(event) => setCourseId(event.target.value)}
          aria-label="按课程筛选"
          className="h-9 rounded-btn border border-line-strong bg-surface px-3 text-[12px] text-ink focus:border-pen focus:outline-none"
        >
          <option value="">全部课程</option>
          {courses.data?.map((course) => (
            <option key={course.id} value={course.id}>
              {course.name}
            </option>
          ))}
        </select>
      </div>

      {status === "pending" && todos.data ? (
        <p className="-mt-3 text-[12px] text-pencil">当前 {pendingCount} 项待完成</p>
      ) : null}

      {todos.isLoading ? <SkeletonList rows={6} /> : null}
      {todos.isError ? (
        <PageState
          kind="network"
          embedded
          title="待办暂时没有加载出来"
          description={friendlyErrorMessage(todos.error)}
          onRetry={() => void todos.refetch()}
          diagnostic={todos.error}
        />
      ) : null}
      {todos.data && todos.data.length === 0 ? (
        <Card>
          <EmptyState
            icon={<Icon icon={CheckCircle2} size="lg" />}
            title={status === "completed" ? "还没有已完成的待办" : "这里空空的"}
            description="可以手动添加，或从通知解析、课堂纪要中确认待办。"
            action={
              <Button size="sm" onClick={() => setShowCreate(true)}>
                添加一条待办
              </Button>
            }
          />
        </Card>
      ) : null}

      <div className="flex flex-col gap-3">
        {todos.data?.map((todo) => (
          <div
            key={todo.id}
            id={`todo-${todo.id}`}
            className={
              highlightId === todo.id
                ? "scroll-mt-24 rounded-card ring-2 ring-amber ring-offset-2 ring-offset-paper"
                : "scroll-mt-24"
            }
          >
            <TodoRow todo={todo} />
          </div>
        ))}
      </div>
    </div>
  );
}

/**
 * 新增待办表单：标题、截止时间、课程和软硬属性。
 * 时间按产品时区 UTC+8 转 ISO；不填截止时间也允许保存。
 */
function CreateTodoForm({
  courses,
  onDone,
}: {
  courses: Schemas["CourseOut"][];
  onDone: () => void;
}) {
  const queryClient = useQueryClient();
  const [title, setTitle] = useState("");
  const [dueLocal, setDueLocal] = useState("");
  const [courseId, setCourseId] = useState("");
  const [hardness, setHardness] = useState<"soft" | "hard">("soft");
  const [error, setError] = useState<string | null>(null);

  const create = useMutation({
    mutationFn: (dueAt: string | null) =>
      request("post", "/api/v1/ddls", {
        body: {
          title: title.trim(),
          due_at: dueAt,
          course_id: courseId || null,
          hardness,
          kind: "other",
          priority: hardness === "hard" ? "high" : "normal",
          source: "manual",
        },
      }),
    onSuccess: async () => {
      await refreshTodoQueries(queryClient);
      toast.success("待办已添加");
      onDone();
    },
    onError: (caught) => setError(caught instanceof Error ? caught.message : "添加失败"),
  });

  /** 校验并提交表单 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!title.trim()) {
      setError("请填写要做的事");
      return;
    }
    let dueAt: string | null = null;
    if (dueLocal) {
      const date = new Date(`${dueLocal}:00+08:00`);
      if (Number.isNaN(date.getTime())) {
        setError("截止时间格式不正确");
        return;
      }
      dueAt = date.toISOString();
    }
    setError(null);
    create.mutate(dueAt);
  }

  return (
    <Card>
      <CardBody>
        <form onSubmit={handleSubmit} className="flex flex-col gap-3">
          <Input
            value={title}
            onChange={(event) => setTitle(event.target.value)}
            autoFocus
            maxLength={300}
            placeholder="要做什么？例如：提交实验报告"
            aria-label="待办标题"
          />
          <div className="grid gap-3 sm:grid-cols-3">
            <label className="flex flex-col gap-1 text-[12px] text-pencil">
              截止时间（可选）
              <input
                type="datetime-local"
                value={dueLocal}
                onChange={(event) => setDueLocal(event.target.value)}
                className={TIME_FIELD_CLASS}
              />
            </label>
            <label className="flex flex-col gap-1 text-[12px] text-pencil">
              关联课程
              <select
                value={courseId}
                onChange={(event) => setCourseId(event.target.value)}
                className={TIME_FIELD_CLASS}
              >
                <option value="">不关联课程</option>
                {courses.map((course) => (
                  <option key={course.id} value={course.id}>
                    {course.name}
                  </option>
                ))}
              </select>
            </label>
            <fieldset className="flex flex-col gap-1 text-[12px] text-pencil">
              <legend className="mb-1">类型</legend>
              <div className="flex gap-1">
                {(["soft", "hard"] as const).map((value) => (
                  <button
                    key={value}
                    type="button"
                    onClick={() => setHardness(value)}
                    aria-pressed={hardness === value}
                    className={`h-9 flex-1 rounded-btn border text-[12px] ${
                      hardness === value
                        ? "border-pen bg-pen-soft font-semibold text-pen"
                        : "border-line-strong text-pencil"
                    }`}
                  >
                    {value === "soft" ? "软 DDL" : "硬 DDL"}
                  </button>
                ))}
              </div>
            </fieldset>
          </div>
          {error ? (
            <p role="alert" className="text-[12px] text-redpen">
              {error}
            </p>
          ) : null}
          <div className="flex justify-end gap-2">
            <Button type="button" size="sm" variant="ghost" onClick={onDone}>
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
              {create.isPending ? "保存中…" : "保存待办"}
            </Button>
          </div>
        </form>
      </CardBody>
    </Card>
  );
}

/**
 * 单条待办。完成态可恢复为 pending；延期只修改截止时间，不删除原记录。
 */
function TodoRow({ todo }: { todo: Schemas["DdlOut"] }) {
  const queryClient = useQueryClient();
  const [postponing, setPostponing] = useState(false);
  const [dueLocal, setDueLocal] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [pendingStatus, setPendingStatus] = useState<"pending" | "completed" | null>(null);
  const done = (pendingStatus ?? todo.status) === "completed";
  const urgent = !done && (todo.urgency === "overdue" || todo.urgency === "within_1h");

  const updateStatus = useMutation({
    // 动作在点击时作为参数固定，不能读取乐观更新后的 done；
    // 否则 onMutate 触发重渲染后，完成请求可能被误判成恢复请求。
    mutationFn: (completing: boolean) => {
      const action = todoStatusRequest(completing, todo.id);
      if (action.method === "post") {
        return request("post", action.path, { path: action.pathParams });
      }
      return request("patch", action.path, {
        path: action.pathParams,
        body: action.body,
      });
    },
    onMutate: async (completing) => {
      const nextStatus = completing ? "completed" : "pending";
      setPendingStatus(nextStatus);
      setError(null);
      const snapshots = await optimisticallySetTodoStatus(queryClient, todo.id, nextStatus);
      return { snapshots, completing };
    },
    onSuccess: async (_data, _variables, context) => {
      await refreshTodoQueries(queryClient);
      setPendingStatus(null);
      toast.success(context?.completing ? "待办已完成" : "已恢复为待完成");
    },
    onError: (caught, _variables, context) => {
      if (context) rollbackTodoStatus(queryClient, context.snapshots);
      setPendingStatus(null);
      setError(friendlyErrorMessage(caught, "操作失败，请稍后重试"));
    },
  });

  const postpone = useMutation({
    mutationFn: (dueAt: string) =>
      request("post", "/api/v1/ddls/{ddl_id}/postpone", {
        path: { ddl_id: todo.id },
        body: { due_at: dueAt },
      }),
    onSuccess: async () => {
      setPostponing(false);
      setDueLocal("");
      await refreshTodoQueries(queryClient);
      toast.success("截止时间已更新");
    },
    onError: (caught) => setError(caught instanceof Error ? caught.message : "延期失败"),
  });

  /** 将 datetime-local 转为带时区 ISO 后提交延期 */
  function handlePostpone(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const date = new Date(`${dueLocal}:00+08:00`);
    if (!dueLocal || Number.isNaN(date.getTime())) {
      setError("请选择新的截止时间");
      return;
    }
    postpone.mutate(date.toISOString());
  }

  return (
    <Card className="px-4 py-3.5">
      <div className="flex items-start gap-3">
        <Checkbox
          checked={done}
          onChange={() => updateStatus.mutate(!done)}
          disabled={
            updateStatus.isPending || todo.status === "dismissed" || todo.status === "postponed"
          }
          label={done ? `恢复待办 ${todo.title}` : `完成待办 ${todo.title}`}
          className="mt-0.5 h-[22px] w-[22px]"
        />
        <div className="min-w-0 flex-1">
          <Link
            to="/todos/$ddlId"
            params={{ ddlId: todo.id }}
            className="inline-block rounded-btn focus-visible:outline-2"
            aria-label={`查看待办详情：${todo.title}`}
          >
            <p
              className={`text-[15px] font-semibold hover:text-pen ${done ? "text-pencil line-through" : "text-ink"}`}
            >
              {todo.title}
            </p>
          </Link>
          <p
            className={`mt-1 text-[13px] ${urgent && !done ? "font-medium text-redpen" : "text-pencil"}`}
          >
            {todo.remaining_text ?? "未设截止时间"}
            {todo.course_name ? ` · ${todo.course_name}` : ""}
          </p>
          <div className="mt-2 flex flex-wrap items-center gap-2">
            <Tag tone="muted">{SOURCE_LABELS[todo.source] ?? todo.source}</Tag>
            {todo.hardness === "hard" && !done ? (
              <Tag tone="danger">硬 DDL</Tag>
            ) : (
              <Tag tone="muted">软 DDL</Tag>
            )}
            {todo.status === "postponed" ? <Tag tone="warn">已延期</Tag> : null}
            {!done && todo.status === "pending" ? (
              <button
                type="button"
                onClick={() => setPostponing((value) => !value)}
                className="ml-auto inline-flex min-h-8 items-center gap-1 rounded-btn px-2 text-[12px] text-pencil hover:bg-row-hover hover:text-ink"
              >
                <Icon icon={CalendarClock} size="sm" />
                延期
              </button>
            ) : null}
          </div>
          {postponing ? (
            <form
              onSubmit={handlePostpone}
              className="mt-3 flex flex-wrap items-end gap-2 border-t border-line-soft pt-3"
            >
              <label className="flex flex-col gap-1 text-[11px] text-pencil">
                新的截止时间
                <input
                  type="datetime-local"
                  value={dueLocal}
                  onChange={(event) => setDueLocal(event.target.value)}
                  className={TIME_FIELD_CLASS}
                />
              </label>
              <Button type="submit" size="sm" disabled={postpone.isPending}>
                确认延期
              </Button>
              <Button type="button" size="sm" variant="ghost" onClick={() => setPostponing(false)}>
                取消
              </Button>
            </form>
          ) : null}
          {error ? (
            <p role="alert" className="mt-2 text-[12px] text-redpen">
              {error}
            </p>
          ) : null}
        </div>
      </div>
    </Card>
  );
}
