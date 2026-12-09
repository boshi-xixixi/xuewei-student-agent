import type { Schemas } from "@xuewei/api-client";

/** 传统番茄钟的专注与短休分钟数，仅作为节奏建议，不修改学校课表。 */
export const FOCUS_PRESETS = [15, 25, 45, 60] as const;
export const BREAK_MINUTES = 5;

/** 校验专注时长；后端只限制为正整数，Web 限定 1–180 分钟避免误输入。 */
export function validatePlannedMinutes(value: string): string | null {
  const minutes = Number(value);
  if (!value.trim() || !Number.isInteger(minutes) || minutes < 1 || minutes > 180) {
    return "专注时长需为 1–180 之间的整数分钟";
  }
  return null;
}

/**
 * 当前已专注秒数。
 * active 时加上最近恢复点到 now 的片段；paused/终态只使用服务端已结算值。
 * 没有 last_resumed_at 的旧响应不能猜开始时间，因此不额外累加。
 */
export function activeFocusSeconds(session: Schemas["FocusOut"], now: Date): number {
  const settled = Math.max(0, session.focus_seconds);
  if (session.status !== "active" || !session.last_resumed_at) return settled;
  const resumedAt = Date.parse(session.last_resumed_at);
  if (!Number.isFinite(resumedAt)) return settled;
  return Math.min(6 * 3600, settled + Math.max(0, Math.floor((now.getTime() - resumedAt) / 1000)));
}

/** 把秒数格式化为 mm:ss；超过一小时显示 h:mm:ss。 */
export function formatFocusClock(totalSeconds: number): string {
  const seconds = Math.max(0, Math.floor(totalSeconds));
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const rest = seconds % 60;
  const pad = (value: number) => String(value).padStart(2, "0");
  return hours > 0 ? `${hours}:${pad(minutes)}:${pad(rest)}` : `${pad(minutes)}:${pad(rest)}`;
}

/** 把秒数格式化为中文时长，统计和记录共用。 */
export function formatFocusDuration(totalSeconds: number): string {
  const seconds = Math.max(0, Math.floor(totalSeconds));
  if (seconds < 60) return `${seconds} 秒`;
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return `${minutes} 分钟`;
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return rest ? `${hours} 小时 ${rest} 分钟` : `${hours} 小时`;
}

/** 浏览器本地保存 client_session_id，网络失败重试时避免重复开始。 */
export function newClientSessionId(): string {
  if (typeof crypto !== "undefined" && "randomUUID" in crypto) return crypto.randomUUID();
  return `focus-${Date.now()}-${Math.random().toString(36).slice(2)}`;
}

/** 从 URL 读取关联 ID，空值或超长字符串均丢弃。 */
export function readFocusLink(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 && value.length <= 36 ? value : undefined;
}

/** 专注记录状态中文映射。 */
export const FOCUS_STATUS_LABELS: Record<string, string> = {
  active: "进行中",
  paused: "已暂停",
  completed: "已完成",
  abandoned: "已结束（未完成）",
};
