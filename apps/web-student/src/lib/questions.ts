/** 错题/好题类型标签。 */
export const QUESTION_TYPE_LABELS: Record<string, string> = {
  wrong: "错题",
  good: "好题",
};

/** 校验题干、答案、解析的长度，范围与后端 Pydantic 契约一致。 */
export function validateQuestion(stem: string, answer: string, analysis: string): string | null {
  if (!stem.trim()) return "请填写题干";
  if (stem.trim().length > 20000) return "题干不能超过 20000 字";
  if (answer.length > 20000) return "答案不能超过 20000 字";
  if (analysis.length > 20000) return "解析不能超过 20000 字";
  return null;
}

/** 题目图片限制：JPG/PNG/WebP，最大 10MB，与后端一致。 */
export const QUESTION_IMAGE_EXTENSION = /\.(jpe?g|png|webp)$/i;
export const QUESTION_IMAGE_MAX_BYTES = 10 * 1024 * 1024;

/** 校验图片类型和大小；真实文件格式仍由后端解码验证。 */
export function validateQuestionImage(file: File): string | null {
  if (!QUESTION_IMAGE_EXTENSION.test(file.name)) return "仅支持 JPG、PNG、WebP 图片";
  if (file.size === 0) return "不能上传空图片";
  if (file.size > QUESTION_IMAGE_MAX_BYTES) return "图片不能超过 10MB";
  return null;
}
