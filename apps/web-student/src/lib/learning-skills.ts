import type { Schemas } from "@xuewei/api-client";

/** 从后端校验过的 material:chunk_id 中提取分块 ID；非法引用返回空字符串。 */
export function learningChunkId(sourceRef: string): string {
  return sourceRef.startsWith("material:") ? sourceRef.slice("material:".length) : "";
}

/** 把一道自测题转换为用户确认后的复习卡请求，不携带模型伪造的资料 ID。 */
export function quizToReviewCard(
  courseId: string,
  question: Schemas["QuizQuestionOut"],
): Schemas["ReviewCardCreate"] | null {
  const chunkId = learningChunkId(question.source_ref);
  if (!chunkId || !question.prompt.trim() || !question.answer.trim()) return null;
  return {
    course_id: courseId,
    question: question.prompt,
    answer: question.answer,
    tags: ["课件自测"],
    knowledge_points: question.knowledge_point ? [question.knowledge_point] : [],
    source_type: "material_chunk",
    source_id: chunkId,
    status: "confirmed",
  };
}
