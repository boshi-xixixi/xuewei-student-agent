import { describe, expect, it } from "vitest";
import { learningChunkId, quizToReviewCard } from "./learning-skills";

describe("学习技能复习卡转换", () => {
  it("从 material 引用中提取 chunk，而不是资料 ID", () => {
    expect(learningChunkId("material:chunk-123")).toBe("chunk-123");
    expect(learningChunkId("material:")).toBe("");
    expect(learningChunkId("minute:minute-1")).toBe("");
  });

  it("生成保留课程、知识点和确认状态的复习卡请求", () => {
    const body = quizToReviewCard("course-1", {
      id: "q1",
      prompt: "什么是偏导数？",
      answer: "只对一个变量求变化率。",
      explanation: "固定其他变量。",
      knowledge_point: "偏导数",
      source_ref: "material:chunk-123",
    });
    expect(body).toMatchObject({
      course_id: "course-1",
      source_type: "material_chunk",
      source_id: "chunk-123",
      question: "什么是偏导数？",
      status: "confirmed",
      tags: ["课件自测"],
      knowledge_points: ["偏导数"],
    });
  });

  it("没有真实来源或题干答案时不生成请求", () => {
    expect(
      quizToReviewCard("course-1", {
        id: "q1",
        prompt: "题目",
        answer: "答案",
        source_ref: "material:forged",
      }),
    ).not.toBeNull();
    expect(
      quizToReviewCard("course-1", {
        id: "q1",
        prompt: "题目",
        answer: "答案",
        source_ref: "notice:notice-1",
      }),
    ).toBeNull();
  });
});
