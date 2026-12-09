import type { Schemas } from "@xuewei/api-client";
import { describe, expect, it } from "vitest";
import {
  formatActualSeconds,
  selectedMinutes,
  tonightItemKey,
  validateAvailableMinutes,
} from "./study-plan";

/** 构造排序建议所需的最小条目。 */
function tonightItem(overrides: Partial<Schemas["TonightItem"]>): Schemas["TonightItem"] {
  return {
    ddl_id: "ddl-1",
    title: "复习",
    estimated_minutes: 25,
    score: 60,
    ...overrides,
  };
}

describe("今晚计划表单", () => {
  it("可用时间接受 15 和 600 的整数边界", () => {
    expect(validateAvailableMinutes("15")).toBeNull();
    expect(validateAvailableMinutes("120")).toBeNull();
    expect(validateAvailableMinutes("600")).toBeNull();
  });

  it("拒绝空白、小数和越界时间", () => {
    expect(validateAvailableMinutes("")).toMatch(/15–600/);
    expect(validateAvailableMinutes("14")).toMatch(/15–600/);
    expect(validateAvailableMinutes("601")).toMatch(/15–600/);
    expect(validateAvailableMinutes("25.5")).toMatch(/整数/);
    expect(validateAvailableMinutes("abc")).toMatch(/15–600/);
  });
});

describe("今晚建议选择", () => {
  it("子任务与 DDL 使用不同键，避免同 DDL 多子任务互相覆盖", () => {
    expect(tonightItemKey(tonightItem({ subtask_id: "sub-1" }))).toBe("subtask:sub-1");
    expect(tonightItemKey(tonightItem({ subtask_id: null }))).toBe("ddl:ddl-1");
  });

  it("只累计勾选任务的预计分钟，空预计值按 25 分钟", () => {
    const items = [
      tonightItem({ subtask_id: "sub-1", estimated_minutes: 30 }),
      tonightItem({ subtask_id: "sub-2", estimated_minutes: 45 }),
      tonightItem({ estimated_minutes: 0 }),
    ];
    const selected = new Set(["subtask:sub-1", "ddl:ddl-1"]);
    expect(selectedMinutes(items, selected)).toBe(55);
  });
});

describe("专注秒数展示", () => {
  it("不足一分钟显示秒，超过一分钟四舍五入为分钟", () => {
    expect(formatActualSeconds(0)).toBe("0 秒");
    expect(formatActualSeconds(45)).toBe("45 秒");
    expect(formatActualSeconds(600)).toBe("10 分钟");
  });
});
