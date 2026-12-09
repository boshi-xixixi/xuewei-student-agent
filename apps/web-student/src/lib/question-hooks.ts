import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request, type Schemas, upload } from "@xuewei/api-client";
import { toast } from "sonner";
import { friendlyErrorMessage } from "../components/page-state";

/** 题目列表查询键，筛选条件变化时各自缓存。 */
export const questionKeys = {
  list: (type: string, courseId: string) => ["questions", type, courseId] as const,
  detail: (questionId: string | null) => ["questions", "detail", questionId ?? ""] as const,
};

/** 按类型和课程读取题目，最多 100 条；总数用于提示是否截断。 */
export function useQuestions(type: "all" | "wrong" | "good", courseId: string) {
  return useQuery({
    queryKey: questionKeys.list(type, courseId),
    queryFn: () =>
      request("get", "/api/v1/questions", {
        query: {
          question_type: type === "all" ? undefined : type,
          course_id: courseId || undefined,
          page: 1,
          page_size: 100,
        },
      }),
  });
}

/** 题目详情包含图片列表；列表行数据不包含 media。 */
export function useQuestionDetail(questionId: string | null) {
  return useQuery({
    queryKey: questionKeys.detail(questionId),
    queryFn: () =>
      request("get", "/api/v1/questions/{question_id}", {
        path: { question_id: questionId as string },
      }),
    enabled: Boolean(questionId),
  });
}

/** 题目写操作后刷新列表、详情、复习卡与今日数据。 */
function useInvalidateQuestions(questionId?: string) {
  const queryClient = useQueryClient();
  return async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ["questions"] }),
      queryClient.invalidateQueries({ queryKey: ["review"] }),
      queryClient.invalidateQueries({ queryKey: ["today"] }),
      questionId
        ? queryClient.invalidateQueries({ queryKey: questionKeys.detail(questionId) })
        : Promise.resolve(),
    ]);
  };
}

/** 创建错题或好题。 */
export function useCreateQuestion() {
  const invalidate = useInvalidateQuestions();
  return useMutation({
    mutationFn: (body: Schemas["QuestionCreate"]) => request("post", "/api/v1/questions", { body }),
    onSuccess: async () => {
      await invalidate();
      toast.success("题目已保存");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "题目保存失败")),
  });
}

/** 修改题目内容、类型、课程或收藏状态。 */
export function useUpdateQuestion(questionId: string) {
  const invalidate = useInvalidateQuestions(questionId);
  return useMutation({
    mutationFn: (body: Schemas["QuestionUpdate"]) =>
      request("patch", "/api/v1/questions/{question_id}", {
        path: { question_id: questionId },
        body,
      }),
    onSuccess: async () => {
      await invalidate();
      toast.success("题目已更新");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "更新失败")),
  });
}

/** 删除题目，图片对象由后端可靠删除队列处理。 */
export function useDeleteQuestion() {
  const invalidate = useInvalidateQuestions();
  return useMutation({
    mutationFn: (questionId: string) =>
      request("delete", "/api/v1/questions/{question_id}", {
        path: { question_id: questionId },
      }),
    onSuccess: async () => {
      await invalidate();
      toast.success("题目已删除");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "删除失败")),
  });
}

/** 加入复习卡的实际响应；OpenAPI 当前未声明 AddToReviewResult。 */
export interface AddToReviewResult {
  card_id: string;
  duplicated: boolean;
}

/** 校验未知响应，缺少卡片 ID 时按失败处理。 */
function parseAddToReviewResult(data: unknown): AddToReviewResult {
  if (!data || typeof data !== "object") throw new Error("复习卡响应格式不正确");
  const result = data as Partial<AddToReviewResult>;
  if (typeof result.card_id !== "string" || typeof result.duplicated !== "boolean") {
    throw new Error("复习卡响应缺少卡片状态");
  }
  return { card_id: result.card_id, duplicated: result.duplicated };
}

/** 把题目加入复习卡；后端复用同题未归档卡并返回 duplicated。 */
export function useAddQuestionToReview(questionId: string) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async (body: Schemas["AddToReviewRequest"]) => {
      const data = await request("post", "/api/v1/questions/{question_id}/review-card", {
        path: { question_id: questionId },
        body,
      });
      return parseAddToReviewResult(data);
    },
    onSuccess: async (result) => {
      await queryClient.invalidateQueries({ queryKey: ["review"] });
      toast.success(
        result.duplicated ? "这道题已有复习卡，已为你定位到复习内容" : "已加入今日复习卡",
      );
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "加入复习卡失败")),
  });
}

/** 上传题目图片，使用受保护的 multipart 上传，不把令牌放进 URL。 */
export function useUploadQuestionMedia(questionId: string) {
  const invalidate = useInvalidateQuestions(questionId);
  return useMutation({
    mutationFn: (file: File) => {
      const form = new FormData();
      form.append("file", file);
      return upload(`/api/v1/questions/${questionId}/media`, form);
    },
    onSuccess: async () => {
      await invalidate();
      toast.success("图片已上传，可进一步识别文字");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "图片上传失败")),
  });
}

/** OCR 只返回候选文本，不自动覆盖正式题干。 */
export function useOcrQuestionMedia(questionId: string) {
  return useMutation({
    mutationFn: (mediaId: string) =>
      request("post", "/api/v1/questions/{question_id}/media/{media_id}/ocr", {
        path: { question_id: questionId, media_id: mediaId },
      }),
    onError: (error) => toast.error(friendlyErrorMessage(error, "图片识别失败，可手动输入题干")),
  });
}
