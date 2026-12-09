import type { Schemas } from "@xuewei/api-client";

/** 看板模块 ID；新增模块时必须同时注册默认配置与渲染器。 */
export const DASHBOARD_WIDGET_IDS = [
  "metrics",
  "deadline-chart",
  "course-breakdown",
  "tonight-plan",
  "notices",
  "courses",
  "todos",
  "recent-minutes",
] as const;

export type DashboardWidgetId = (typeof DASHBOARD_WIDGET_IDS)[number];

export interface DashboardWidgetConfig {
  id: DashboardWidgetId;
  visible: boolean;
}

export type DashboardConfig = DashboardWidgetConfig[];

/** 本地配置版本：模块集合变化时升级，并对旧配置做安全合并。 */
const STORAGE_VERSION = 1;
const STORAGE_PREFIX = "xuewei.today.dashboard.v1";

export const DEFAULT_DASHBOARD: DashboardConfig = [
  { id: "metrics", visible: true },
  { id: "deadline-chart", visible: true },
  { id: "course-breakdown", visible: true },
  { id: "tonight-plan", visible: true },
  { id: "notices", visible: true },
  { id: "courses", visible: true },
  { id: "todos", visible: true },
  { id: "recent-minutes", visible: true },
];

/** 将本地或云端的未知配置规范化为完整模块列表，忽略重复和未知 ID。 */
export function parseDashboardConfig(value: unknown): DashboardConfig | null {
  if (!value || typeof value !== "object") return null;
  const parsed = value as {
    version?: unknown;
    widgets?: Array<{ id?: unknown; visible?: unknown }>;
  };
  if (parsed.version !== STORAGE_VERSION || !Array.isArray(parsed.widgets)) return null;
  const saved = parsed.widgets.filter(
    (item): item is { id: DashboardWidgetId; visible: boolean } =>
      typeof item?.id === "string" &&
      DASHBOARD_WIDGET_IDS.includes(item.id as DashboardWidgetId) &&
      typeof item.visible === "boolean",
  );
  const seen = new Set<DashboardWidgetId>();
  // 以保存的顺序为准，忽略重复项；新增模块按默认顺序追加到末尾。
  const ordered = saved
    .filter((widget) => {
      if (seen.has(widget.id)) return false;
      seen.add(widget.id);
      return true;
    })
    .map((widget) => ({ ...widget }));
  for (const widget of DEFAULT_DASHBOARD) {
    if (!seen.has(widget.id)) ordered.push({ ...widget });
  }
  return ordered;
}

/** 读取当前账号的本地记录；exists 用于把旧版仅本机配置迁移到云端。 */
export function readDashboardLocal(userId?: string): {
  config: DashboardConfig;
  exists: boolean;
  pending: boolean;
} {
  const fallback = {
    config: DEFAULT_DASHBOARD.map((widget) => ({ ...widget })),
    exists: false,
    pending: false,
  };
  if (!userId || typeof window === "undefined") return fallback;
  try {
    const raw = window.localStorage.getItem(`${STORAGE_PREFIX}.${userId}`);
    if (!raw) return fallback;
    const parsed = JSON.parse(raw) as { pending?: unknown };
    return {
      config: parseDashboardConfig(parsed) ?? fallback.config,
      exists: true,
      pending: parsed.pending === true,
    };
  } catch {
    return fallback;
  }
}

/** 读取当前账号的看板配置；存储不可用或内容损坏时返回默认值。 */
export function loadDashboardConfig(userId?: string): DashboardConfig {
  return readDashboardLocal(userId).config;
}

/** 保存当前账号配置；pending 表示仍需上传云端，隐私模式失败不影响页面使用。 */
export function saveDashboardConfig(
  userId: string | undefined,
  config: DashboardConfig,
  pending = true,
): void {
  if (!userId || typeof window === "undefined") return;
  try {
    window.localStorage.setItem(
      `${STORAGE_PREFIX}.${userId}`,
      JSON.stringify({ version: STORAGE_VERSION, widgets: config, pending }),
    );
  } catch {
    // 存储不可用时仅本次会话有效，不打断用户编辑。
  }
}

/** 仅清除待同步标记，保留最近一次云端确认的配置。 */
export function markDashboardSynced(userId: string, config: DashboardConfig): void {
  saveDashboardConfig(userId, config, false);
}

/** 恢复默认配置并标记待同步，避免刷新后旧云端配置覆盖重置操作。 */
export function resetDashboardConfig(userId?: string): DashboardConfig {
  const config = DEFAULT_DASHBOARD.map((widget) => ({ ...widget }));
  saveDashboardConfig(userId, config, true);
  return config;
}

/** 待办统计：只统计当前返回的记录，调用方需在界面注明“最近 N 条”。 */
export function summarizeTodos(todos: Schemas["DdlOut"][], now = new Date()) {
  const pending = todos.filter((todo) => todo.status === "pending");
  const completed = todos.filter((todo) => todo.status === "completed");
  const overdue = pending.filter((todo) => todo.is_overdue).length;
  const nextSevenDaysEnd = now.getTime() + 7 * 24 * 60 * 60 * 1000;
  const nextSevenDays = pending.filter((todo) => {
    if (!todo.due_at || todo.is_overdue) return false;
    const due = new Date(todo.due_at).getTime();
    return Number.isFinite(due) && due <= nextSevenDaysEnd;
  }).length;
  const weekStart = startOfLocalWeek(now);
  const completedThisWeek = completed.filter((todo) => {
    if (!todo.completed_at) return false;
    const completedAt = new Date(todo.completed_at).getTime();
    return Number.isFinite(completedAt) && completedAt >= weekStart.getTime();
  }).length;
  return { pending, completed, overdue, nextSevenDays, completedThisWeek };
}

/** 计算本周一 00:00（按用户本地时区），用于“本周完成”口径。 */
function startOfLocalWeek(now: Date): Date {
  const day = now.getDay();
  const offsetToMonday = day === 0 ? 6 : day - 1;
  const start = new Date(now);
  start.setHours(0, 0, 0, 0);
  start.setDate(start.getDate() - offsetToMonday);
  return start;
}

/** 未来 7 天按本地日期分桶；无截止时间和已逾期单独展示，不混入日期柱。 */
export function buildDeadlineBars(todos: Schemas["DdlOut"][], now = new Date()) {
  const days = Array.from({ length: 7 }, (_, index) => {
    const date = new Date(now);
    date.setHours(0, 0, 0, 0);
    date.setDate(date.getDate() + index);
    const next = new Date(date);
    next.setDate(next.getDate() + 1);
    return {
      key: `${date.getFullYear()}-${date.getMonth()}-${date.getDate()}`,
      label: index === 0 ? "今天" : `${date.getMonth() + 1}/${date.getDate()}`,
      count: 0,
      start: date.getTime(),
      end: next.getTime(),
    };
  });
  for (const todo of todos) {
    if (todo.status !== "pending" || !todo.due_at) continue;
    const due = new Date(todo.due_at).getTime();
    const bucket = days.find((day) => due >= day.start && due < day.end);
    if (bucket) bucket.count += 1;
  }
  return days.map(({ key, label, count }) => ({ key, label, count }));
}

/** 按课程聚合待办，未关联课程的记录归入“其他”。 */
export function buildCourseBreakdown(todos: Schemas["DdlOut"][], limit = 5) {
  const counts = new Map<string, { name: string; count: number }>();
  for (const todo of todos) {
    if (todo.status !== "pending") continue;
    const key = todo.course_id ?? "other";
    const name = todo.course_name || "未关联课程";
    const current = counts.get(key);
    if (current) current.count += 1;
    else counts.set(key, { name, count: 1 });
  }
  return [...counts.entries()]
    .map(([id, value]) => ({ id, ...value }))
    .sort((a, b) => b.count - a.count)
    .slice(0, limit);
}
