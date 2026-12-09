import type { Schemas } from "@xuewei/api-client";

/** 复习评分按钮；1/2 视为遗忘，3/4/5 视为记住，与后端算法一致。 */
export const REVIEW_RATINGS = [
  { value: 1, label: "忘记", hint: "1 天后" },
  { value: 2, label: "模糊", hint: "1 天后" },
  { value: 3, label: "记住", hint: "重新安排" },
  { value: 4, label: "熟悉", hint: "重新安排" },
  { value: 5, label: "熟练", hint: "额外间隔" },
] as const;

/** 卡片状态中文标签。 */
export const REVIEW_STATUS_LABELS: Record<string, string> = {
  draft: "草稿",
  confirmed: "已确认",
  archived: "已归档",
};

/** 将逗号、中文逗号或换行分隔的标签整理为去重数组。 */
export function parseListInput(value: string): string[] {
  return [
    ...new Set(
      value
        .split(/[,，\n]/)
        .map((item) => item.trim())
        .filter(Boolean),
    ),
  ].slice(0, 20);
}

/** 校验手动卡片的问题、答案和知识点输入。 */
export function validateReviewCard(question: string, answer: string): string | null {
  if (!question.trim()) return "请填写问题";
  if (question.trim().length > 4000) return "问题不能超过 4000 字";
  if (!answer.trim()) return "请填写答案";
  if (answer.trim().length > 8000) return "答案不能超过 8000 字";
  return null;
}

/** 下一次复习时间的中文日期；无效时间返回“待安排”。 */
export function formatNextReview(value: string): string {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "待安排";
  return new Intl.DateTimeFormat("zh-CN", {
    timeZone: "Asia/Shanghai",
    month: "long",
    day: "numeric",
  }).format(date);
}

/** 知识点正确率；没有评分记录时返回 null，不显示为 0% 掌握。 */
export function knowledgeAccuracy(stat: Schemas["KnowledgeStatOut"]): string {
  if (stat.review_count === 0 || stat.accuracy === null || stat.accuracy === undefined)
    return "暂无样本";
  return `${Math.round(stat.accuracy * 100)}% 答对`;
}

/** 生成幂等复习请求 ID；同一卡评分重试不能重复改变间隔。 */
export function newReviewClientId(cardId: string): string {
  const random =
    typeof crypto !== "undefined" && "randomUUID" in crypto
      ? crypto.randomUUID()
      : `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  return `review-${cardId}-${random}`;
}
