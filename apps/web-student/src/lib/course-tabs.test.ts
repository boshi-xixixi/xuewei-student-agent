import { describe, expect, it } from "vitest";
import { COURSE_TABS, parseCourseTab, validateCourseSearch } from "./course-tabs";

describe("课程详情页签参数", () => {
  it("接受全部六个已接入页签", () => {
    for (const tab of COURSE_TABS) {
      expect(parseCourseTab(tab)).toBe(tab);
    }
  });

  it("缺省、未知和非字符串页签回退到资料", () => {
    expect(parseCourseTab(undefined)).toBe("materials");
    expect(parseCourseTab("unknown")).toBe("materials");
    expect(parseCourseTab(["exams"])).toBe("materials");
  });

  it("保留合法定位 ID，丢弃超长或空 ID", () => {
    expect(
      validateCourseSearch({
        tab: "exams",
        exam: "exam-1",
        material: "material-1",
        grade: "grade-1",
      }),
    ).toEqual({
      tab: "exams",
      exam: "exam-1",
      material: "material-1",
      grade: "grade-1",
    });
    expect(validateCourseSearch({ exam: "x".repeat(300) }).exam).toBeUndefined();
    expect(validateCourseSearch({ grade: "" }).grade).toBeUndefined();
  });
});
