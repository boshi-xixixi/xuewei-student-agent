import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useParams } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import { Button, Card, CardBody, Icon, SkeletonList, Tag } from "@xuewei/ui";
import { ArrowLeft, CalendarClock, Check, FileText, RotateCcw } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import { SubtasksPanel } from "../components/subtasks-panel";
import { formatDateTime } from "../lib/format";
import {
  optimisticallySetTodoStatus,
  refreshTodoQueries,
  rollbackTodoStatus,
  todoStatusRequest,
} from "../lib/todo-status";

/** 待办来源的学生可读名称；未知来源保留原值，避免后续新增类型被吞掉。 */
const SOURCE_LABELS: Record<string, string> = {
  manual: "手动添加",
  notice: "通知解析",
  minutes: "课堂纪要",
  material: "课程资料",
};

/**
 * 从所有待办查询缓存中定位目标，优先使用进入页面前已加载的数据。
 * 只读取数组结构，避免把今日聚合对象或其他接口误当成待办列表。
 */
function findCachedTodo(
  queryClient: ReturnType<typeof useQueryClient>,
  todoId: string,
): Schemas["DdlOut"] | undefined {
  for (const query of queryClient.getQueryCache().getAll()) {
    if (!query.queryKey.includes("ddls") || !Array.isArray(query.state.data)) continue;
    const todo = (query.state.data as Schemas["DdlOut"][]).find((item) => item.id === todoId);
    if (todo) return todo;
  }
  return undefined;
}

/**
 * DDL / 待办详情。
 * 当前后端没有单条 GET，因此优先读缓存，深链访问时从全部状态列表定位；
 * 子任务支持真实增改删、排序和 AI 候选确认，今晚计划从今日页进入。
 */
export function TodoDetailPage() {
  const { ddlId } = useParams({ from: "/app/todos/$ddlId" });
  const queryClient = useQueryClient();
  const cachedTodo = findCachedTodo(queryClient, ddlId);
  const [pendingStatus, setPendingStatus] = useState<"pending" | "completed" | null>(null);

  const todos = useQuery({
    queryKey: ["ddls", "detail-source", ddlId],
    queryFn: () =>
      request("get", "/api/v1/ddls", {
        query: { status: "all", limit: 200 },
      }),
    enabled: !cachedTodo,
    staleTime: 30_000,
  });

  const todo = cachedTodo ?? todos.data?.find((item) => item.id === ddlId) ?? null;
  const done = (pendingStatus ?? todo?.status) === "completed";

  const updateStatus = useMutation({
    mutationFn: (completing: boolean) => {
      const action = todoStatusRequest(completing, ddlId);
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
      const snapshots = await optimisticallySetTodoStatus(queryClient, ddlId, nextStatus);
      return { snapshots, completing };
    },
    onSuccess: async (_data, _variables, context) => {
      await refreshTodoQueries(queryClient);
      setPendingStatus(null);
      toast.success(context?.completing ? "待办已完成" : "已恢复为待完成");
    },
    onError: (error, _variables, context) => {
      if (context) rollbackTodoStatus(queryClient, context.snapshots);
      setPendingStatus(null);
      toast.error(friendlyErrorMessage(error, "操作失败，请稍后重试"));
    },
  });

  if (!cachedTodo && todos.isLoading) return <SkeletonList rows={4} />;

  if (!todo) {
    const networkError = todos.isError;
    return (
      <PageState
        kind={networkError ? "network" : "missing"}
        embedded
        title={networkError ? "待办暂时没有打开" : "找不到这条待办"}
        description={
          networkError
            ? friendlyErrorMessage(todos.error)
            : "链接可能不完整，或待办已删除、不在最近的记录中。请返回待办列表重新选择。"
        }
        backTo="/todos"
        backLabel="返回待办列表"
        onRetry={networkError ? () => void todos.refetch() : undefined}
        diagnostic={todos.error}
      />
    );
  }

  return (
    <div className="mx-auto flex w-full max-w-3xl flex-col gap-6">
      <Link
        to="/todos"
        search={{ ddl: undefined, notification: undefined }}
        className="inline-flex w-fit items-center gap-1.5 text-[13px] text-pencil transition-colors hover:text-ink"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回待办列表
      </Link>

      <header className="border-b border-line pb-6">
        <div className="mb-3 flex flex-wrap items-center gap-2">
          <Tag tone={todo.hardness === "hard" ? "danger" : "muted"}>
            {todo.hardness === "hard" ? "硬 DDL" : "软 DDL"}
          </Tag>
          <Tag tone="muted">{SOURCE_LABELS[todo.source] ?? todo.source}</Tag>
          {todo.course_name ? <Tag tone="info">{todo.course_name}</Tag> : null}
        </div>
        <h1
          className={`text-page-title font-semibold tracking-[-0.035em] ${
            done ? "text-pencil line-through" : "text-ink"
          }`}
        >
          {todo.title}
        </h1>
        <p className="mt-3 flex items-center gap-2 text-[13px] text-pencil">
          <Icon icon={CalendarClock} size="sm" />
          {todo.due_at ? formatDateTime(todo.due_at) : "未设置截止时间"}
          {todo.remaining_text && !done ? <span>· {todo.remaining_text}</span> : null}
        </p>
      </header>

      <Card>
        <CardBody className="flex flex-col gap-4">
          <h2 className="text-[15px] font-semibold text-ink">任务说明</h2>
          {todo.description ? (
            <p className="whitespace-pre-wrap text-[14px] leading-[1.9] text-ink-soft">
              {todo.description}
            </p>
          ) : (
            <p className="text-[13px] leading-[1.8] text-pencil">
              这条待办还没有补充说明。可在原来源中查看完整通知或纪要。
            </p>
          )}
          <div className="flex flex-wrap gap-2 border-t border-line-soft pt-4">
            <Button
              size="md"
              onClick={() => updateStatus.mutate(!done)}
              disabled={updateStatus.isPending || todo.status === "dismissed"}
              icon={<Icon icon={done ? RotateCcw : Check} size="sm" />}
            >
              {updateStatus.isPending ? "保存中…" : done ? "恢复为待完成" : "标记完成"}
            </Button>
            <Link
              to="/focus"
              search={{ ddl: ddlId, subtask: undefined, planItem: undefined }}
              className="inline-flex h-9 items-center rounded-btn border border-line-strong px-4 text-[13px] font-medium text-ink hover:bg-pen-soft"
            >
              开始专注
            </Link>
            {todo.course_id ? (
              <Link
                to="/courses/$courseId"
                params={{ courseId: todo.course_id }}
                className="inline-flex h-9 items-center rounded-btn border border-line-strong px-4 text-[13px] font-medium text-ink hover:bg-pen-soft"
              >
                查看课程待办
              </Link>
            ) : null}
          </div>
        </CardBody>
      </Card>

      <Card>
        <CardBody className="flex flex-col gap-3">
          <div className="flex items-center gap-2">
            <Icon icon={FileText} size="sm" className="text-pencil" />
            <h2 className="text-[15px] font-semibold text-ink">来源原文</h2>
          </div>
          {todo.evidence ? (
            <blockquote className="rounded-btn border-l-2 border-amber bg-paper px-4 py-3 text-[13px] leading-[1.85] text-ink-soft">
              {todo.evidence}
            </blockquote>
          ) : (
            <p className="text-[13px] leading-[1.8] text-pencil">
              {todo.source === "manual"
                ? "这是你手动添加的待办，没有通知或纪要原文。"
                : "当前记录没有保存可展示的来源原文。"}
            </p>
          )}
          {todo.source_id ? (
            <p className="text-[11px] text-pencil">来源记录已关联，可返回对应通知或纪要核对。</p>
          ) : null}
        </CardBody>
      </Card>

      <SubtasksPanel ddlId={ddlId} />
    </div>
  );
}
