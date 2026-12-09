import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request, type Schemas } from "@xuewei/api-client";
import { toast } from "sonner";
import { friendlyErrorMessage } from "../components/page-state";
import { trackExperimentConversion, useWebHomeExperiment } from "./experiments";

/** 学习计划查询键统一收口，今日摘要与计划页共享失效范围。 */
export const studyPlanKeys = {
  today: (date?: string) => ["study-plans", "today", date ?? "latest"] as const,
  detail: (planId: string) => ["study-plans", "detail", planId] as const,
};

/** 读取指定日期的计划；不传日期时由后端返回最近计划。 */
export function useStudyPlans(planDate?: string) {
  return useQuery({
    queryKey: studyPlanKeys.today(planDate),
    queryFn: () =>
      request("get", "/api/v1/study/plans", {
        query: { plan_date: planDate, limit: 10 },
      }),
  });
}

/** 读取单条计划及有序条目。 */
export function useStudyPlan(planId: string | null) {
  return useQuery({
    queryKey: studyPlanKeys.detail(planId ?? ""),
    queryFn: () =>
      request("get", "/api/v1/study/plans/{plan_id}", {
        path: { plan_id: planId as string },
      }),
    enabled: Boolean(planId),
  });
}

/** 计划或计划项变化后，同时刷新列表、详情和今日聚合摘要。 */
function useInvalidatePlans() {
  const queryClient = useQueryClient();
  return async (planId?: string) => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ["study-plans"] }),
      queryClient.invalidateQueries({ queryKey: ["today"] }),
      planId
        ? queryClient.invalidateQueries({ queryKey: studyPlanKeys.detail(planId) })
        : Promise.resolve(),
    ]);
  };
}

/** 生成今晚排序建议；这是只读计算，不会自动创建计划。 */
export function useTonightSuggestions() {
  return useMutation({
    mutationFn: (body: Schemas["TonightRequest"]) =>
      request("post", "/api/v1/study/tonight", { body }),
    onError: (error) => toast.error(friendlyErrorMessage(error, "今晚建议暂时没有生成")),
  });
}

/** 从勾选建议创建草稿计划，成功后返回计划 ID 供页面确认。 */
export function useCreatePlan() {
  const queryClient = useQueryClient();
  const invalidate = useInvalidatePlans();
  return useMutation({
    mutationFn: (body: Schemas["PlanCreate"]) => request("post", "/api/v1/study/plans", { body }),
    onSuccess: async (plan) => {
      queryClient.setQueryData(studyPlanKeys.detail(plan.id), plan);
      await invalidate(plan.id);
      toast.success("计划草稿已创建，请确认后开始");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "计划创建失败，请稍后重试")),
  });
}

/** 用户明确点击确认后，计划才成为正式安排。 */
export function useConfirmPlan(planId: string) {
  const invalidate = useInvalidatePlans();
  return useMutation({
    mutationFn: () =>
      request("post", "/api/v1/study/plans/{plan_id}/confirm", {
        path: { plan_id: planId },
      }),
    onSuccess: async () => {
      await invalidate(planId);
      toast.success("今晚计划已确认");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "计划确认失败")),
  });
}

/** 更新计划项状态；不自动完成关联 DDL，保留用户对总任务的确认。 */
export function useUpdatePlanItem(planId: string) {
  const invalidate = useInvalidatePlans();
  const experiment = useWebHomeExperiment();
  return useMutation({
    mutationFn: ({ itemId, body }: { itemId: string; body: Schemas["PlanItemUpdate"] }) =>
      request("patch", "/api/v1/study/plans/{plan_id}/items/{item_id}", {
        path: { plan_id: planId, item_id: itemId },
        body,
      }),
    onSuccess: async (_data, variables) => {
      await invalidate(planId);
      if (variables.body.status === "completed") {
        trackExperimentConversion(experiment.data, "study_plan_item_complete");
      }
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "计划项更新失败")),
  });
}
