/** 设置页分组；顺序同时用于页签和键盘左右切换。 */
export const SETTINGS_TABS = [
  { id: "account", label: "账号与安全" },
  { id: "notifications", label: "提醒" },
  { id: "data", label: "数据与隐私" },
  { id: "support", label: "关于与反馈" },
] as const;

export type SettingsTab = (typeof SETTINGS_TABS)[number]["id"];

/** 长列表每页条数，避免规则或会话较多时无限向下延伸。 */
export const SETTINGS_PAGE_SIZE = 5;

/** 将 URL 中的未知页签安全回退到账号分组。 */
export function parseSettingsTab(value: unknown): SettingsTab {
  return SETTINGS_TABS.some((tab) => tab.id === value) ? (value as SettingsTab) : "account";
}

/** 计算总页数；空列表也保留 1 页，便于组件统一处理页码。 */
export function getPageCount(total: number, pageSize = SETTINGS_PAGE_SIZE): number {
  return Math.max(1, Math.ceil(total / pageSize));
}

/** 截取当前页，并把越界页码收敛到合法范围，避免删除最后一条后出现空白页。 */
export function paginateSettingsItems<T>(
  items: readonly T[],
  requestedPage: number,
  pageSize = SETTINGS_PAGE_SIZE,
): { items: T[]; page: number; pageCount: number } {
  const pageCount = getPageCount(items.length, pageSize);
  const page = Math.min(Math.max(1, requestedPage), pageCount);
  const start = (page - 1) * pageSize;
  return { items: items.slice(start, start + pageSize), page, pageCount };
}
