import type { Schemas } from "@xuewei/api-client";
import { describe, expect, it } from "vitest";
import { knowledgeAccuracy, parseListInput, validateReviewCard } from "./review";

describe("复习卡表单", () => {
  it("问题和答案必填且限制长度", () => {
    expect(validateReviewCard("", "答案")).toMatch(/问题/);
    expect(validateReviewCard("问题", "")).toMatch(/答案/);
    expect(validateReviewCard("x".repeat(4001), "答案")).toMatch(/4000/);
    expect(validateReviewCard("问题", "x".repeat(8001))).toMatch(/8000/);
    expect(validateReviewCard("问题", "答案")).toBeNull();
  });

  it("标签和知识点支持逗号、中文逗号与换行并去重", () => {
    expect(parseListInput("算法， 动态规划\n算法，期末")).toEqual(["算法", "动态规划", "期末"]);
    expect(parseListInput("，，\n")).toEqual([]);
  });
});

describe("知识点正确率", () => {
  const stat: Schemas["KnowledgeStatOut"] = {
    key: "动态规划",
    card_count: 3,
    due_count: 1,
    review_count: 0,
    correct_count: 0,
    accuracy: null,
  };

  it("没有评分样本时显示暂无样本而不是 0%", () => {
    expect(knowledgeAccuracy(stat)).toBe("暂无样本");
  });

  it("有真实评分时显示百分比", () => {
    expect(knowledgeAccuracy({ ...stat, review_count: 4, correct_count: 3, accuracy: 0.75 })).toBe(
      "75% 答对",
    );
  });
});
