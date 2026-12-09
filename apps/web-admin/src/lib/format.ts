// 日期时间格式化统一走共享实现，避免两个 app 各写一份出现分隔符不一致
export { daysAgoDate, formatDateTime, formatTimeWithSeconds, todayDate } from "@xuewei/ui";

/**
 * 把秒数换算成分钟并保留一位小数。
 */
export function secondsToMinutes(seconds: number): number {
  return Math.round((seconds / 60) * 10) / 10;
}

/**
 * 把「最近活跃」时间戳转成相对描述，表格里比绝对时间更好读。
 */
export function relativeTime(iso: string | null | undefined): string {
  if (!iso) return "从未";
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "—";
  const diffSec = Math.floor((Date.now() - date.getTime()) / 1000);
  if (diffSec < 60) return "刚刚";
  if (diffSec < 3600) return `${Math.floor(diffSec / 60)} 分钟前`;
  if (diffSec < 86400) return `${Math.floor(diffSec / 3600)} 小时前`;
  return `${Math.floor(diffSec / 86400)} 天前`;
}

/**
 * 把对象属性压成「key: value」单行，事件属性列用。
 */
export function stringifyProps(props: Record<string, unknown> | null | undefined): string {
  if (!props) return "";
  return Object.entries(props)
    .map(
      ([key, value]) =>
        `${key}: ${typeof value === "object" ? JSON.stringify(value) : String(value)}`,
    )
    .join(", ");
}
