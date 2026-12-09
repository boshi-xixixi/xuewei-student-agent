import type { Schemas } from "@xuewei/api-client";
import { describe, expect, it } from "vitest";
import {
  activeFocusSeconds,
  formatFocusClock,
  formatFocusDuration,
  readFocusLink,
  validatePlannedMinutes,
} from "./focus";

/** 构造计时测试所需的最小会话。 */
function session(overrides: Partial<Schemas["FocusOut"]>): Schemas["FocusOut"] {
  return {
    id: "session-1",
    client_session_id: "client-1",
    ddl_id: null,
    subtask_id: null,
    plan_item_id: null,
    course_id: null,
    status: "active",
    planned_minutes: 25,
    focus_seconds: 60,
    interruptions: 0,
    started_at: "2026-12-07T10:00:00.000Z",
    last_resumed_at: "2026-12-07T10:05:00.000Z",
    paused_at: null,
    ended_at: null,
    created_at: "2026-12-07T10:00:00.000Z",
    ...overrides,
  };
}

describe("专注时长校验", () => {
  it("接受 1–180 的整数分钟", () => {
    expect(validatePlannedMinutes("1")).toBeNull();
    expect(validatePlannedMinutes("25")).toBeNull();
    expect(validatePlannedMinutes("180")).toBeNull();
  });

  it("拒绝空白、小数和越界值", () => {
    expect(validatePlannedMinutes("")).toMatch(/1–180/);
    expect(validatePlannedMinutes("0")).toMatch(/1–180/);
    expect(validatePlannedMinutes("181")).toMatch(/1–180/);
    expect(validatePlannedMinutes("25.5")).toMatch(/整数/);
    expect(validatePlannedMinutes("abc")).toMatch(/1–180/);
  });
});

describe("专注绝对时间", () => {
  const now = new Date("2026-12-07T10:06:30.000Z");

  it("进行中时累加最近恢复点之后的秒数", () => {
    expect(activeFocusSeconds(session({}), now)).toBe(150);
  });

  it("暂停和已结束只使用服务端结算值，不继续增长", () => {
    expect(
      activeFocusSeconds(
        session({ status: "paused", last_resumed_at: null, focus_seconds: 90 }),
        now,
      ),
    ).toBe(90);
    expect(
      activeFocusSeconds(
        session({ status: "completed", last_resumed_at: null, focus_seconds: 150 }),
        now,
      ),
    ).toBe(150);
  });

  it("缺少恢复点或恢复点非法时不猜开始时间", () => {
    expect(activeFocusSeconds(session({ last_resumed_at: null }), now)).toBe(60);
    expect(activeFocusSeconds(session({ last_resumed_at: "bad-date" }), now)).toBe(60);
  });

  it("最多展示后端允许的 6 小时", () => {
    expect(
      activeFocusSeconds(
        session({ focus_seconds: 6 * 3600 - 10, last_resumed_at: "2026-12-06T10:00:00.000Z" }),
        now,
      ),
    ).toBe(6 * 3600);
  });
});

describe("专注格式化与深链", () => {
  it("时钟支持分钟和小时", () => {
    expect(formatFocusClock(0)).toBe("00:00");
    expect(formatFocusClock(125)).toBe("02:05");
    expect(formatFocusClock(3725)).toBe("1:02:05");
  });

  it("统计时长不足一分钟时保留秒，避免显示 0 分钟", () => {
    expect(formatFocusDuration(45)).toBe("45 秒");
    expect(formatFocusDuration(600)).toBe("10 分钟");
    expect(formatFocusDuration(5400)).toBe("1 小时 30 分钟");
  });

  it("只保留合法长度的关联 ID", () => {
    expect(readFocusLink("ddl-1")).toBe("ddl-1");
    expect(readFocusLink("")).toBeUndefined();
    expect(readFocusLink("x".repeat(40))).toBeUndefined();
    expect(readFocusLink(undefined)).toBeUndefined();
  });
});
