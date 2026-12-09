import { describe, expect, it } from "vitest";
import {
  formatDate,
  formatDateTime,
  formatDuration,
  formatOffset,
  formatTime,
  shortTime,
  weekdayName,
} from "./format";

/**
 * 学生端格式化函数的单元测试。
 * 时间一律按 Asia/Shanghai 断言，避免测试结果随运行机器时区漂移。
 */
describe("weekdayName", () => {
  it("把 1~7 映射成周一到周日", () => {
    expect(weekdayName(1)).toBe("周一");
    expect(weekdayName(5)).toBe("周五");
    expect(weekdayName(7)).toBe("周日");
  });

  it("越界值返回空字符串而不是 undefined", () => {
    expect(weekdayName(0)).toBe("");
    expect(weekdayName(8)).toBe("");
  });
});

describe("shortTime", () => {
  it("把 HH:MM:SS 截成 HH:MM", () => {
    expect(shortTime("10:00:00")).toBe("10:00");
    expect(shortTime("14:30:59")).toBe("14:30");
  });

  it("空值返回空字符串", () => {
    expect(shortTime(null)).toBe("");
    expect(shortTime(undefined)).toBe("");
  });
});

describe("时间戳格式化", () => {
  it("formatDateTime 输出 MM-DD HH:mm", () => {
    // UTC 06:30 对应北京时间 14:30
    expect(formatDateTime("2026-12-04T06:30:00Z")).toBe("12-04 14:30");
  });

  it("formatTime 输出 HH:mm", () => {
    expect(formatTime("2026-12-04T06:30:00Z")).toBe("14:30");
  });

  it("formatDate 输出 YYYY-MM-DD", () => {
    expect(formatDate("2026-12-04T06:30:00Z")).toBe("2026-12-04");
  });

  it("跨时区边界时按北京时间归日", () => {
    // UTC 23:30 是北京时间次日 07:30
    expect(formatDate("2026-12-04T23:30:00Z")).toBe("2026-12-05");
  });

  it("空值与非法值返回占位符", () => {
    expect(formatDateTime(null)).toBe("—");
    expect(formatTime(undefined)).toBe("—");
    expect(formatDate("not-a-date")).toBe("—");
  });
});

describe("formatOffset", () => {
  it("把毫秒偏移格式化成 mm:ss", () => {
    expect(formatOffset(0)).toBe("00:00");
    expect(formatOffset(65_000)).toBe("01:05");
    expect(formatOffset(3_599_000)).toBe("59:59");
  });
});

describe("formatDuration", () => {
  it("不足一小时输出 mm:ss", () => {
    expect(formatDuration(0)).toBe("00:00");
    expect(formatDuration(125)).toBe("02:05");
  });

  it("满一小时输出 h:mm:ss", () => {
    expect(formatDuration(3725)).toBe("1:02:05");
  });

  it("负数按 0 处理", () => {
    expect(formatDuration(-10)).toBe("00:00");
  });
});
