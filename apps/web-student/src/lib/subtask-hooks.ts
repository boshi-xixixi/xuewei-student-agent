import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request, type Schemas } from "@xuewei/api-client";
import { toast } from "sonner";
import { friendlyErrorMessage } from "../components/page-state";

/** 子任务查询键按 DDL 隔离，重排和增删后只刷新对应任务。 */
export const subtaskKeys = {
  byDdl: (ddlId: string) => ["subtasks", ddlId] as const,
};

/** 读取 DDL 的全部子任务，包括已完成和已放弃项。 */
export function useSubtasks(ddlId: string) {
  return useQuery({
    queryKey: subtaskKeys.byDdl(ddlId),
    queryFn: () =>
      request("get", "/api/v1/ddls/{ddl_id}/subtasks", {
        path: { ddl_id: ddlId },
      }),
  });
}

/** 子任务写操作后刷新列表、DDL 列表与今日排序所需数据。 */
function useInvalidateSubtasks(ddlId: string) {
  const queryClient = useQueryClient();
  return async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: subtaskKeys.byDdl(ddlId) }),
      queryClient.invalidateQueries({ queryKey: ["ddls"] }),
      queryClient.invalidateQueries({ queryKey: ["today"] }),
    ]);
  };
}

/** 创建手动子任务。 */
export function useCreateSubtask(ddlId: string) {
  const invalidate = useInvalidateSubtasks(ddlId);
  return useMutation({
    mutationFn: (body: Schemas["SubtaskCreate"]) =>
      request("post", "/api/v1/ddls/{ddl_id}/subtasks", {
        path: { ddl_id: ddlId },
        body,
      }),
    onSuccess: async () => {
      await invalidate();
      toast.success("子任务已添加");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "子任务添加失败")),
  });
}

/** 修改标题、预计分钟或状态。 */
export function useUpdateSubtask(ddlId: string) {
  const invalidate = useInvalidateSubtasks(ddlId);
  return useMutation({
    mutationFn: ({ subtaskId, body }: { subtaskId: string; body: Schemas["SubtaskUpdate"] }) =>
      request("patch", "/api/v1/subtasks/{subtask_id}", {
        path: { subtask_id: subtaskId },
        body,
      }),
    onSuccess: async () => {
      await invalidate();
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "子任务更新失败")),
  });
}

/** 删除子任务；历史计划保留标题快照。 */
export function useDeleteSubtask(ddlId: string) {
  const invalidate = useInvalidateSubtasks(ddlId);
  return useMutation({
    mutationFn: (subtaskId: string) =>
      request("delete", "/api/v1/subtasks/{subtask_id}", {
        path: { subtask_id: subtaskId },
      }),
    onSuccess: async () => {
      await invalidate();
      toast.success("子任务已删除，历史计划不受影响");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "删除失败")),
  });
}

/** 全量重排；ordered_ids 必须包含当前 DDL 的全部子任务。 */
export function useReorderSubtasks(ddlId: string) {
  const queryClient = useQueryClient();
  const invalidate = useInvalidateSubtasks(ddlId);
  return useMutation({
    mutationFn: (orderedIds: string[]) =>
      request("post", "/api/v1/ddls/{ddl_id}/subtasks/reorder", {
        path: { ddl_id: ddlId },
        body: { ordered_ids: orderedIds },
      }),
    onMutate: async (orderedIds) => {
      await queryClient.cancelQueries({ queryKey: subtaskKeys.byDdl(ddlId) });
      const previous = queryClient.getQueryData<Schemas["SubtaskOut"][]>(subtaskKeys.byDdl(ddlId));
      if (previous) {
        const byId = new Map(previous.map((item) => [item.id, item]));
        queryClient.setQueryData(
          subtaskKeys.byDdl(ddlId),
          orderedIds.flatMap((id, position) => {
            const item = byId.get(id);
            return item ? [{ ...item, position }] : [];
          }),
        );
      }
      return { previous };
    },
    onError: (error, _variables, context) => {
      if (context?.previous) {
        queryClient.setQueryData(subtaskKeys.byDdl(ddlId), context.previous);
      }
      toast.error(friendlyErrorMessage(error, "顺序保存失败，已恢复原顺序"));
    },
    onSettled: async () => {
      await invalidate();
    },
  });
}

/** AI 拆解只返回候选，不写正式子任务。 */
/** OpenAPI 当前把 AI 响应标为 unknown，按后端实际 AITaskBreakdownResponse 收窄。 */
export interface AiBreakdownResult {
  ddl_id: string;
  candidates: Schemas["AITaskCandidate"][];
  model?: string | null;
}

/** 判断 AI 候选响应是否包含候选数组，异常结构按失败处理而不是渲染空成功。 */
function parseAiBreakdown(data: unknown): AiBreakdownResult {
  if (!data || typeof data !== "object" || !Array.isArray((data as AiBreakdownResult).candidates)) {
    throw new Error("AI 返回格式不正确，请重试或手动拆分");
  }
  return data as AiBreakdownResult;
}

export function useAiCandidates(ddlId: string) {
  return useMutation({
    mutationFn: async (body: Schemas["AITaskBreakdownRequest"]) => {
      const data = await request("post", "/api/v1/ddls/{ddl_id}/subtasks/ai-candidates", {
        path: { ddl_id: ddlId },
        body,
      });
      return parseAiBreakdown(data);
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "AI 拆解暂时没有生成候选")),
  });
}

/** 用户勾选候选并确认后，才批量创建正式子任务。 */
export function useConfirmCandidates(ddlId: string) {
  const invalidate = useInvalidateSubtasks(ddlId);
  return useMutation({
    mutationFn: (candidates: Schemas["AITaskCandidate"][]) =>
      request("post", "/api/v1/ddls/{ddl_id}/subtasks/confirm-candidates", {
        path: { ddl_id: ddlId },
        body: { candidates },
      }),
    onSuccess: async (created) => {
      await invalidate();
      toast.success(`已添加 ${created.length} 个确认的子任务`);
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "候选确认失败")),
  });
}
