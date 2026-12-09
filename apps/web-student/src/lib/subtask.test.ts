import { describe, expect, it } from "vitest";
import { moveSubtaskId, validateSubtask } from "./subtask";

describe("子任务校验", () => {
  it("标题必填且最长 300 字，预计时间可留空", () => {
    expect(validateSubtask("", "25")).toMatch(/标题/);
    expect(validateSubtask("x".repeat(301), "25")).toMatch(/300/);
    expect(validateSubtask("阅读第三章", "")).toBeNull();
    expect(validateSubtask("阅读第三章", "25")).toBeNull();
  });

  it("预计分钟只接受 1–600 的整数", () => {
    expect(validateSubtask("任务", "0")).toMatch(/1–600/);
    expect(validateSubtask("任务", "601")).toMatch(/1–600/);
    expect(validateSubtask("任务", "12.5")).toMatch(/整数/);
    expect(validateSubtask("任务", "abc")).toMatch(/1–600/);
  });
});

describe("子任务表单原生约束", () => {
  it("默认 25 分钟符合 1–600、步长 1 的约束口径", () => {
    const defaultMinutes = 25;
    const min = 1;
    const step = 1;
    expect((defaultMinutes - min) % step).toBe(0);
    expect(validateSubtask("默认任务", String(defaultMinutes))).toBeNull();
  });
});

describe("子任务排序", () => {
  it("交换相邻 ID，边界和不存在的 ID 不改变顺序", () => {
    const ids = ["a", "b", "c"];
    expect(moveSubtaskId(ids, "b", -1)).toEqual(["b", "a", "c"]);
    expect(moveSubtaskId(ids, "b", 1)).toEqual(["a", "c", "b"]);
    expect(moveSubtaskId(ids, "a", -1)).toEqual(ids);
    expect(moveSubtaskId(ids, "c", 1)).toEqual(ids);
    expect(moveSubtaskId(ids, "missing", 1)).toEqual(ids);
    expect(ids).toEqual(["a", "b", "c"]);
  });
});
