import type { Schemas } from "@xuewei/api-client";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  buildCourseBreakdown,
  buildDeadlineBars,
  DEFAULT_DASHBOARD,
  loadDashboardConfig,
  parseDashboardConfig,
  readDashboardLocal,
  resetDashboardConfig,
  saveDashboardConfig,
} from "./dashboard";

/** 构造统计所需的最小待办对象，其余字段不参与看板计算。 */
function todo(overrides: Partial<Schemas["DdlOut"]>): Schemas["DdlOut"] {
  return {
    id: crypto.randomUUID(),
    course_id: null,
    course_name: null,
    title: "测试待办",
    description: null,
    due_at: null,
    kind: "assignment",
    hardness: "soft",
    status: "pending",
    priority: "normal",
    source: "manual",
    source_id: null,
    evidence: null,
    extra: {},
    completed_at: null,
    postponed_to: null,
    created_at: new Date().toISOString(),
    is_overdue: false,
    urgency: "none",
    ...overrides,
  };
}

/** Node 测试环境没有 window，用最小内存存储验证配置持久化。 */
const storage = new Map<string, string>();
vi.stubGlobal("window", {
  localStorage: {
    getItem: (key: string) => storage.get(key) ?? null,
    setItem: (key: string, value: string) => storage.set(key, value),
    removeItem: (key: string) => storage.delete(key),
  },
});

beforeEach(() => storage.clear());

describe("dashboard config", () => {
  it("没有存储时返回完整默认配置", () => {
    expect(loadDashboardConfig("user-1")).toEqual(DEFAULT_DASHBOARD);
  });

  it("保存后按账号恢复显隐与顺序", () => {
    const config = DEFAULT_DASHBOARD.map((widget, index) => ({
      ...widget,
      visible: index !== 0,
    }));
    saveDashboardConfig("user-save", config);
    expect(loadDashboardConfig("user-save")).toEqual(config);
    expect(loadDashboardConfig("other-user")).toEqual(DEFAULT_DASHBOARD);
  });

  it("损坏配置自动回退，恢复默认会保留待同步标记", () => {
    window.localStorage.setItem("xuewei.today.dashboard.v1.user-broken", "{bad json");
    expect(loadDashboardConfig("user-broken")).toEqual(DEFAULT_DASHBOARD);
    saveDashboardConfig("user-reset", DEFAULT_DASHBOARD);
    expect(resetDashboardConfig("user-reset")).toEqual(DEFAULT_DASHBOARD);
    expect(readDashboardLocal("user-reset").pending).toBe(true);
    expect(loadDashboardConfig("user-reset")).toEqual(DEFAULT_DASHBOARD);
  });

  it("本地保存记录 pending，云端配置会规范化并补齐新模块", () => {
    const config = DEFAULT_DASHBOARD.slice(0, 2);
    saveDashboardConfig("user-pending", config, true);
    expect(readDashboardLocal("user-pending")).toMatchObject({ exists: true, pending: true });
    saveDashboardConfig("user-pending", config, false);
    expect(readDashboardLocal("user-pending").pending).toBe(false);

    const normalized = parseDashboardConfig({
      version: 1,
      widgets: [
        { id: "todos", visible: false },
        { id: "todos", visible: true },
        { id: "unknown", visible: true },
      ],
    });
    expect(normalized?.[0]).toEqual({ id: "todos", visible: false });
    expect(normalized).toHaveLength(DEFAULT_DASHBOARD.length);
    expect(parseDashboardConfig({ version: 2, widgets: [] })).toBeNull();
  });
});

describe("dashboard data", () => {
  it("未来七天按本地日期计数，忽略已完成和无截止时间", () => {
    const now = new Date("2026-12-07T10:00:00+08:00");
    const tomorrow = new Date(now);
    tomorrow.setDate(tomorrow.getDate() + 1);
    const rows = [
      todo({ due_at: now.toISOString() }),
      todo({ due_at: tomorrow.toISOString() }),
      todo({ due_at: tomorrow.toISOString(), status: "completed" }),
      todo({ due_at: null }),
    ];
    const bars = buildDeadlineBars(rows, now);
    expect(bars).toHaveLength(7);
    expect(bars[0].count).toBe(1);
    expect(bars[1].count).toBe(1);
    expect(bars.slice(2).every((day) => day.count === 0)).toBe(true);
  });

  it("课程分布只统计未完成并按数量倒序", () => {
    const rows = [
      todo({ course_id: "a", course_name: "数据结构" }),
      todo({ course_id: "a", course_name: "数据结构" }),
      todo({ course_id: "b", course_name: "大学英语" }),
      todo({ course_id: "b", course_name: "大学英语", status: "completed" }),
    ];
    expect(buildCourseBreakdown(rows)).toEqual([
      { id: "a", name: "数据结构", count: 2 },
      { id: "b", name: "大学英语", count: 1 },
    ]);
  });
});
