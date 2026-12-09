import type { Schemas } from "@xuewei/api-client";

/** 计划项状态到中文文案的映射，未知状态保留后端原值。 */
export const PLAN_ITEM_STATUS_LABELS: Record<string, string> = {
  pending: "待开始",
  in_progress: "进行中",
  completed: "已完成",
  skipped: "已跳过",
};

/** 计划整体状态到中文文案的映射。 */
export const PLAN_STATUS_LABELS: Record<string, string> = {
  draft: "草稿，待确认",
  confirmed: "已确认",
  in_progress: "进行中",
  completed: "已完成",
};

/** 可用学习时间只接受 15–600 的整数分钟，与后端 TonightRequest 一致。 */
export function validateAvailableMinutes(value: string): string | null {
  const minutes = Number(value);
  if (!value.trim() || !Number.isInteger(minutes) || minutes < 15 || minutes > 600) {
    return "可用时间需为 15–600 之间的整数分钟";
  }
  return null;
}

/** 同一 DDL 的子任务和未拆分 DDL 可能同时出现，使用类型前缀避免 ID 碰撞。 */
export function tonightItemKey(item: Schemas["TonightItem"]): string {
  return item.subtask_id ? `subtask:${item.subtask_id}` : `ddl:${item.ddl_id}`;
}

/** 计算已勾选建议的总预计分钟；无预计值时使用后端默认的 25 分钟。 */
export function selectedMinutes(
  items: ReadonlyArray<Schemas["TonightItem"]>,
  selected: ReadonlySet<string>,
): number {
  return items.reduce(
    (total, item) =>
      total + (selected.has(tonightItemKey(item)) ? item.estimated_minutes || 25 : 0),
    0,
  );
}

/** 将秒数格式化为“x 分钟”，不足一分钟显示实际秒数，避免把专注记录抹成 0。 */
export function formatActualSeconds(seconds: number): string {
  if (seconds < 60) return `${seconds} 秒`;
  return `${Math.round(seconds / 60)} 分钟`;
}
