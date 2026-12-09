import { describe, expect, it } from "vitest";
import { validateQuestion, validateQuestionImage } from "./questions";

describe("题目表单校验", () => {
  it("题干必填，文本长度上限为后端 20000", () => {
    expect(validateQuestion("", "答案", "")).toMatch(/题干/);
    expect(validateQuestion("题干", "答案", "解析")).toBeNull();
    expect(validateQuestion("x".repeat(20001), "", "")).toMatch(/20000/);
    expect(validateQuestion("题干", "x".repeat(20001), "")).toMatch(/答案/);
    expect(validateQuestion("题干", "", "x".repeat(20001))).toMatch(/解析/);
  });
});

describe("题目图片校验", () => {
  it("接受 JPG/PNG/WebP 且不超过 10MB", () => {
    const file = new File(["image"], "question.png", { type: "image/png" });
    expect(validateQuestionImage(file)).toBeNull();
    expect(validateQuestionImage(new File(["x"], "question.JPG"))).toBeNull();
  });

  it("拒绝不支持的扩展名、空文件和超大文件", () => {
    expect(validateQuestionImage(new File(["x"], "question.gif"))).toMatch(/JPG/);
    expect(validateQuestionImage(new File([], "question.png"))).toMatch(/空图片/);
    const huge = new File([new Uint8Array(10 * 1024 * 1024 + 1)], "question.png");
    expect(validateQuestionImage(huge)).toMatch(/10MB/);
  });
});
