import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request, type Schemas } from "@xuewei/api-client";
import { toast } from "sonner";
import { friendlyErrorMessage } from "../components/page-state";

/** 复习查询键统一收口，队列、列表与知识点共享失效范围。 */
export const reviewKeys = {
  queue: () => ["review", "queue", "today"] as const,
  cards: (status?: string) => ["review", "cards", status ?? "all"] as const,
  knowledge: () => ["review", "knowledge"] as const,
};

/** 今日到期队列；total_due 是未截断的真实到期总数。 */
export function useReviewQueue() {
  return useQuery({
    queryKey: reviewKeys.queue(),
    queryFn: () => request("get", "/api/v1/review/queue/today", { query: { limit: 50 } }),
  });
}

/** 全部卡片，包含草稿和归档，供管理列表使用。 */
export function useReviewCards() {
  return useQuery({
    queryKey: reviewKeys.cards(),
    queryFn: () => request("get", "/api/v1/review/cards", { query: { limit: 200 } }),
  });
}

/** 知识点统计；无复习记录时 accuracy 为 null。 */
export function useKnowledgeStats() {
  return useQuery({
    queryKey: reviewKeys.knowledge(),
    queryFn: () => request("get", "/api/v1/review/stats/knowledge"),
  });
}

/** 评分或卡片变更后刷新队列、列表、统计、今日摘要与全局搜索。 */
function useInvalidateReview() {
  const queryClient = useQueryClient();
  return async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ["review"] }),
      queryClient.invalidateQueries({ queryKey: ["today"] }),
    ]);
  };
}

/** 创建手动复习卡；默认 confirmed，会立即进入到期队列。 */
export function useCreateReviewCard() {
  const invalidate = useInvalidateReview();
  return useMutation({
    mutationFn: (body: Schemas["ReviewCardCreate"]) =>
      request("post", "/api/v1/review/cards", { body }),
    onSuccess: async () => {
      await invalidate();
      toast.success("复习卡已添加，并进入今日队列");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "复习卡添加失败")),
  });
}

/** 修改问题、答案、标签或状态。 */
export function useUpdateReviewCard() {
  const invalidate = useInvalidateReview();
  return useMutation({
    mutationFn: ({ cardId, body }: { cardId: string; body: Schemas["ReviewCardUpdate"] }) =>
      request("patch", "/api/v1/review/cards/{card_id}", {
        path: { card_id: cardId },
        body,
      }),
    onSuccess: async () => {
      await invalidate();
      toast.success("复习卡已更新");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "复习卡更新失败")),
  });
}

/** 归档卡片但保留复习历史。 */
export function useArchiveReviewCard() {
  const invalidate = useInvalidateReview();
  return useMutation({
    mutationFn: (cardId: string) =>
      request("post", "/api/v1/review/cards/{card_id}/archive", {
        path: { card_id: cardId },
      }),
    onSuccess: async () => {
      await invalidate();
      toast.success("卡片已归档，复习记录仍保留");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "归档失败")),
  });
}

/** 删除卡片及其复习记录，操作前必须二次确认。 */
export function useDeleteReviewCard() {
  const invalidate = useInvalidateReview();
  return useMutation({
    mutationFn: (cardId: string) =>
      request("delete", "/api/v1/review/cards/{card_id}", {
        path: { card_id: cardId },
      }),
    onSuccess: async () => {
      await invalidate();
      toast.success("卡片及复习记录已删除");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "删除失败")),
  });
}

/** 提交评分；client_review_id 由调用方按卡片和本次复习会话保持稳定。 */
export function useSubmitReview(cardId: string) {
  const invalidate = useInvalidateReview();
  return useMutation({
    mutationFn: ({
      rating,
      clientReviewId,
      timeSpentSec,
    }: {
      rating: number;
      clientReviewId: string;
      timeSpentSec?: number;
    }) =>
      request("post", "/api/v1/review/cards/{card_id}/reviews", {
        path: { card_id: cardId },
        body: {
          rating,
          client_review_id: clientReviewId,
          time_spent_sec: timeSpentSec ?? null,
        },
      }),
    onSuccess: async () => {
      await invalidate();
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "评分提交失败，请重试")),
  });
}
