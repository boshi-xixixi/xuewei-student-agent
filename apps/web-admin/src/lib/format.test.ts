import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  daysAgoDate,
  formatDateTime,
  formatTimeWithSeconds,
  relativeTime,
  secondsToMinutes,
  stringifyProps,
  todayDate,
} from "./format";

/**
 * 管理端格式化函数的单元测试。
 */
describe("secondsToMinutes", () => {
  it("秒转分钟并保留一位小数", () => {
    expect(secondsToMinutes(0)).toBe(0);
    expect(secondsToMinutes(60)).toBe(1);
    expect(secondsToMinutes(90)).toBe(1.5);
    expect(secondsToMinutes(2700)).toBe(45);
  });
});

describe("stringifyProps", () => {
  it("压成 key: value 单行", () => {
    expect(stringifyProps({ course_count: 6, duration_ms: 1200 })).toBe(
      "course_count: 6, duration_ms: 1200",
    );
  });

  it("对象值转 JSON", () => {
    expect(stringifyProps({ extra: { a: 1 } })).toBe('extra: {"a":1}');
  });

  it("空值返回空字符串", () => {
    expect(stringifyProps(null)).toBe("");
    expect(stringifyProps(undefined)).toBe("");
  });
});

describe("时间戳格式化", () => {
  it("formatDateTime 输出 MM-DD HH:mm", () => {
    expect(formatDateTime("2026-12-04T06:30:00Z")).toBe("12-04 14:30");
  });

  it("formatTimeWithSeconds 输出 HH:mm:ss", () => {
    expect(formatTimeWithSeconds("2026-12-04T06:30:15Z")).toBe("14:30:15");
  });

  it("空值与非法值返回占位符", () => {
    expect(formatDateTime(null)).toBe("—");
    expect(formatTimeWithSeconds("bad")).toBe("—");
  });
});

describe("relativeTime", () => {
  /** 把当前时间钉在固定时刻，避免断言随真实时间漂移 */
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-04T12:00:00Z"));
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it("一分钟内显示刚刚", () => {
    expect(relativeTime("2026-12-04T11:59:30Z")).toBe("刚刚");
  });

  it("按分钟、小时、天分级", () => {
    expect(relativeTime("2026-12-04T11:30:00Z")).toBe("30 分钟前");
    expect(relativeTime("2026-12-04T09:00:00Z")).toBe("3 小时前");
    expect(relativeTime("2026-12-01T12:00:00Z")).toBe("3 天前");
  });

  it("从未活跃与非法值", () => {
    expect(relativeTime(null)).toBe("从未");
    expect(relativeTime("bad")).toBe("—");
  });
});

describe("日期工具", () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-04T12:00:00Z"));
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it("todayDate 取北京时间当天", () => {
    expect(todayDate()).toBe("2026-12-04");
  });

  it("daysAgoDate 往前推 N 天", () => {
    expect(daysAgoDate(7)).toBe("2026-11-27");
  });
});
