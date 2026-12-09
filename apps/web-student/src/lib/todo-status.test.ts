import { QueryClient } from "@tanstack/react-query";
import { afterEach, describe, expect, it } from "vitest";
import { optimisticallySetTodoStatus, rollbackTodoStatus, todoStatusRequest } from "./todo-status";

const clients: QueryClient[] = [];

/** 创建隔离的查询客户端，测试结束后清理全部缓存与定时器。 */
function createClient(): QueryClient {
  const client = new QueryClient();
  clients.push(client);
  return client;
}

afterEach(() => {
  for (const client of clients.splice(0)) client.clear();
});

describe("todo status cache", () => {
  it("完成固定走 POST，恢复固定走 PATCH，不受乐观状态影响", () => {
    expect(todoStatusRequest(true, "todo-1")).toMatchObject({
      method: "post",
      path: "/api/v1/ddls/{ddl_id}/complete",
      pathParams: { ddl_id: "todo-1" },
    });
    expect(todoStatusRequest(false, "todo-1")).toMatchObject({
      method: "patch",
      path: "/api/v1/ddls/{ddl_id}",
      body: { status: "pending" },
    });
  });

  it("只更新各缓存中的目标待办，并可完整回滚", async () => {
    const client = createClient();
    const target = { id: "todo-1", title: "提交作业", status: "pending" };
    const other = { id: "todo-2", title: "背单词", status: "pending" };
    const unrelated = { id: "todo-3", title: "其他列表", status: "completed" };

    client.setQueryData(["ddls", "pending", ""], [target, other]);
    client.setQueryData(["today"], { courses: [], todos: [target] });
    client.setQueryData(["ddls", "completed", ""], [unrelated]);

    const snapshots = await optimisticallySetTodoStatus(client, "todo-1", "completed");

    expect(client.getQueryData<(typeof target)[]>(["ddls", "pending", ""])?.[0].status).toBe(
      "completed",
    );
    expect(client.getQueryData<(typeof other)[]>(["ddls", "pending", ""])?.[1].status).toBe(
      "pending",
    );
    expect(client.getQueryData<{ todos: (typeof target)[] }>(["today"])?.todos[0].status).toBe(
      "completed",
    );
    expect(client.getQueryData<(typeof unrelated)[]>(["ddls", "completed", ""])).toEqual([
      unrelated,
    ]);

    rollbackTodoStatus(client, snapshots);

    expect(client.getQueryData(["ddls", "pending", ""])).toEqual([target, other]);
    expect(client.getQueryData(["today"])).toEqual({ courses: [], todos: [target] });
  });

  it("兼容分页 items，并且不会把待办插入没有它的缓存", async () => {
    const client = createClient();
    const target = { id: "todo-1", status: "pending" };
    client.setQueryData(["ddls", "all", ""], { items: [target], total: 1 });
    client.setQueryData(["notifications"], [{ id: "notice-1" }]);

    await optimisticallySetTodoStatus(client, "todo-1", "completed");

    expect(client.getQueryData<{ items: (typeof target)[] }>(["ddls", "all", ""])).toEqual({
      items: [{ ...target, status: "completed" }],
      total: 1,
    });
    expect(client.getQueryData(["notifications"])).toEqual([{ id: "notice-1" }]);
  });
});
