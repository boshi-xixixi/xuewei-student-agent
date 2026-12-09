import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request, type Schemas } from "@xuewei/api-client";
import { toast } from "sonner";
import { friendlyErrorMessage } from "../components/page-state";
import { trackExperimentConversion, useWebHomeExperiment } from "./experiments";

/** 专注查询键统一管理，恢复中的会话与历史记录分开缓存。 */
export const focusKeys = {
  stats: (period: "today" | "week") => ["focus", "stats", period] as const,
  sessions: (day?: string) => ["focus", "sessions", day ?? "recent"] as const,
};

/** 今日或本周专注统计；只统计已结束会话。 */
export function useFocusStats(period: "today" | "week") {
  return useQuery({
    queryKey: focusKeys.stats(period),
    queryFn: () => request("get", "/api/v1/focus/stats", { query: { period } }),
    refetchInterval: 60_000,
  });
}

/** 最近专注记录，最多 30 条。 */
export function useFocusSessions() {
  return useQuery({
    queryKey: focusKeys.sessions(),
    queryFn: () =>
      request("get", "/api/v1/focus/sessions", {
        query: { page: 1, page_size: 30 },
      }),
  });
}

/** 找到最近一条未结束会话，用于刷新后恢复；列表按开始时间倒序。 */
export function useActiveFocusSession() {
  return useQuery({
    queryKey: focusKeys.sessions("active"),
    queryFn: async () => {
      const result = await request("get", "/api/v1/focus/sessions", {
        query: { page: 1, page_size: 30 },
      });
      return (
        result.items.find((item) => item.status === "active" || item.status === "paused") ?? null
      );
    },
    // 多个标签页可能同时操作；窗口重新获得焦点时重新对齐服务器状态。
    refetchOnWindowFocus: true,
    staleTime: 10_000,
  });
}

/** 操作成功后刷新统计、记录、任务实际用时和今日摘要。 */
function useInvalidateFocus() {
  const queryClient = useQueryClient();
  return async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ["focus"] }),
      queryClient.invalidateQueries({ queryKey: ["subtasks"] }),
      queryClient.invalidateQueries({ queryKey: ["study-plans"] }),
      queryClient.invalidateQueries({ queryKey: ["today"] }),
    ]);
  };
}

/** 开始专注；client_session_id 由页面保存，重试不会创建第二条。 */
export function useStartFocus() {
  const invalidate = useInvalidateFocus();
  return useMutation({
    mutationFn: (body: Schemas["FocusStartRequest"]) =>
      request("post", "/api/v1/focus/sessions", { body }),
    onSuccess: async () => {
      await invalidate();
      toast.success("专注已开始；暂停或结束时会同步实际用时");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "专注开始失败，请重试")),
  });
}

/** 暂停当前片段，服务器结算到事件时间。 */
export function usePauseFocus() {
  const invalidate = useInvalidateFocus();
  return useMutation({
    mutationFn: (sessionId: string) =>
      request("post", "/api/v1/focus/sessions/{session_id}/pause", {
        path: { session_id: sessionId },
      }),
    onSuccess: async () => {
      await invalidate();
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "暂停失败，请重试")),
  });
}

/** 从暂停恢复，重新记录片段起点。 */
export function useResumeFocus() {
  const invalidate = useInvalidateFocus();
  return useMutation({
    mutationFn: (sessionId: string) =>
      request("post", "/api/v1/focus/sessions/{session_id}/resume", {
        path: { session_id: sessionId },
      }),
    onSuccess: async () => {
      await invalidate();
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "恢复失败，请重试")),
  });
}

/** 结束或放弃专注；重复结束由后端幂等返回。 */
export function useEndFocus() {
  const invalidate = useInvalidateFocus();
  const experiment = useWebHomeExperiment();
  return useMutation({
    mutationFn: ({ sessionId, abandoned }: { sessionId: string; abandoned: boolean }) =>
      request("post", "/api/v1/focus/sessions/{session_id}/end", {
        path: { session_id: sessionId },
        body: { abandoned, at: new Date().toISOString() },
      }),
    onSuccess: async (_data, variables) => {
      await invalidate();
      // 放弃专注不是一次有效完成；只有主动“完成并保存”才计入实验转化。
      if (!variables.abandoned) {
        trackExperimentConversion(experiment.data, "focus_end");
      }
      toast.success(variables.abandoned ? "已结束本次专注，用时仍会保留" : "本次专注已完成并记录");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "结束失败，请重试")),
  });
}
