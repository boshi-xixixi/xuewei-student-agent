// 日期时间格式化统一走共享实现，避免两个 app 各写一份出现分隔符不一致
export { formatDate, formatDateTime, formatTime, todayDate } from "@xuewei/ui";

/** 星期中文名，weekday 约定：周一 = 1，周日 = 7 */
const WEEKDAY_NAMES = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"];

/**
 * 把后端 weekday 数字转成中文星期。
 */
export function weekdayName(weekday: number): string {
  return WEEKDAY_NAMES[weekday] ?? "";
}

/**
 * 把 HH:MM:SS 截成 HH:MM，课表展示用。
 */
export function shortTime(time: string | null | undefined): string {
  if (!time) return "";
  return time.slice(0, 5);
}

/**
 * 把毫秒偏移格式化成「mm:ss」，转写分段的时间戳用。
 */
export function formatOffset(ms: number): string {
  const total = Math.floor(ms / 1000);
  const minutes = Math.floor(total / 60);
  const seconds = total % 60;
  return `${String(minutes).padStart(2, "0")}:${String(seconds).padStart(2, "0")}`;
}

/**
 * 把秒数格式化成「mm:ss」或「h:mm:ss」，录音时长用。
 */
export function formatDuration(seconds: number): string {
  const total = Math.max(0, Math.floor(seconds));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const pad = (n: number) => String(n).padStart(2, "0");
  return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`;
}
