import type { QueryClient } from "@tanstack/react-query";
import type { Schemas } from "@xuewei/api-client";

type Todo = Schemas["DdlOut"];

/**
 * 完成/恢复接口在点击时确定。
 * 不能读取乐观更新后的状态，否则重渲染会把完成动作误判为恢复。
 */
export function todoStatusRequest(completing: boolean, todoId: string) {
  return completing
    ? ({
        method: "post",
        path: "/api/v1/ddls/{ddl_id}/complete",
        pathParams: { ddl_id: todoId },
      } as const)
    : ({
        method: "patch",
        path: "/api/v1/ddls/{ddl_id}",
        pathParams: { ddl_id: todoId },
        body: { status: "pending" },
      } as const);
}

/** 各列表中可能出现的待办数据结构；未知结构保持原样，避免误改其他缓存。 */
type TodoCollection = Todo[] | { items?: Todo[]; todos?: Todo[] } | undefined;

/** 在数组或常见分页对象中查找待办。 */
function containsTodo(value: unknown, todoId: string): boolean {
  if (Array.isArray(value)) {
    return value.some((item) => item?.id === todoId);
  }
  if (value && typeof value === "object") {
    const record = value as { items?: unknown; todos?: unknown };
    if (Array.isArray(record.items)) return containsTodo(record.items, todoId);
    if (Array.isArray(record.todos)) return containsTodo(record.todos, todoId);
  }
  return false;
}

/** 只更新目标待办，并保留服务端计算的剩余时间、紧急度等字段。 */
function updateCollection(value: TodoCollection, todoId: string, status: string): TodoCollection {
  if (Array.isArray(value)) {
    return value.map((todo) => (todo.id === todoId ? { ...todo, status } : todo));
  }
  if (value && typeof value === "object") {
    if (Array.isArray(value.items)) {
      return {
        ...value,
        items: value.items.map((todo) => (todo.id === todoId ? { ...todo, status } : todo)),
      };
    }
    if (Array.isArray(value.todos)) {
      return {
        ...value,
        todos: value.todos.map((todo) => (todo.id === todoId ? { ...todo, status } : todo)),
      };
    }
  }
  return value;
}

/**
 * 乐观更新所有待办相关缓存，并返回回滚快照。
 * 只修改已有记录，不把目标待办凭空插入未打开的筛选列表。
 */
export async function optimisticallySetTodoStatus(
  queryClient: QueryClient,
  todoId: string,
  status: "pending" | "completed",
): Promise<Array<{ queryKey: readonly unknown[]; data: unknown }>> {
  await queryClient.cancelQueries({ queryKey: ["ddls"] });
  await queryClient.cancelQueries({ queryKey: ["today"] });

  const snapshots: Array<{ queryKey: readonly unknown[]; data: unknown }> = [];
  const cache = queryClient.getQueryCache();
  for (const query of cache.getAll()) {
    if (query.state.data === undefined || !containsTodo(query.state.data, todoId)) continue;
    snapshots.push({ queryKey: query.queryKey, data: query.state.data });
    queryClient.setQueryData(
      query.queryKey,
      updateCollection(query.state.data as TodoCollection, todoId, status),
      { updatedAt: Date.now() },
    );
  }
  return snapshots;
}

/** 请求失败时恢复本次修改前的全部缓存。 */
export function rollbackTodoStatus(
  queryClient: QueryClient,
  snapshots: Array<{ queryKey: readonly unknown[]; data: unknown }>,
): void {
  for (const snapshot of snapshots) {
    queryClient.setQueryData(snapshot.queryKey, snapshot.data);
  }
}

/** 请求成功后重新对齐服务端状态，包括今日页数量和筛选结果。 */
export async function refreshTodoQueries(queryClient: QueryClient): Promise<void> {
  await Promise.all([
    queryClient.invalidateQueries({ queryKey: ["today"] }),
    queryClient.invalidateQueries({ queryKey: ["ddls"] }),
  ]);
}
