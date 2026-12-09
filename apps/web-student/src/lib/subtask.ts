/** 子任务标题和预计分钟的本地校验，范围与后端 schema 一致。 */
export function validateSubtask(title: string, minutes: string): string | null {
  if (!title.trim()) return "请填写子任务标题";
  if (title.trim().length > 300) return "子任务标题不能超过 300 字";
  if (minutes.trim()) {
    const value = Number(minutes);
    if (!Number.isInteger(value) || value < 1 || value > 600) {
      return "预计分钟需为 1–600 的整数，或留空";
    }
  }
  return null;
}

/** 子任务排序纯函数；使用完整 ID 数组，避免依赖 DOM 顺序。 */
export function moveSubtaskId(orderedIds: readonly string[], id: string, offset: -1 | 1): string[] {
  const ids = [...orderedIds];
  const index = ids.indexOf(id);
  const target = index + offset;
  if (index < 0 || target < 0 || target >= ids.length) return ids;
  [ids[index], ids[target]] = [ids[target], ids[index]];
  return ids;
}
