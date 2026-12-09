import { describe, expect, it } from "vitest";
import {
  examCountdown,
  formatExamTime,
  fromChinaDateTimeLocal,
  resolveDefaultCourseId,
  toChinaDateTimeLocal,
  validateGrade,
} from "./academic";

describe("中国考试时间", () => {
  it("带时区时间与 datetime-local 可往返转换", () => {
    const iso = "2026-12-18T01:30:00.000Z";
    const local = toChinaDateTimeLocal(iso);
    expect(local).toBe("2026-12-18T09:30");
    expect(fromChinaDateTimeLocal(local)).toBe(iso);
  });

  it("空值和非法时间返回空字符串或 null", () => {
    expect(toChinaDateTimeLocal(null)).toBe("");
    expect(toChinaDateTimeLocal("not-a-date")).toBe("");
    expect(fromChinaDateTimeLocal("")).toBeNull();
    expect(fromChinaDateTimeLocal("2026-12-18 09:30")).toBeNull();
    expect(fromChinaDateTimeLocal("2026-02-31T09:30")).toBeNull();
  });

  it("格式化使用中国时区，非法结束时间不影响开始时间", () => {
    expect(formatExamTime("2026-12-18T01:30:00.000Z")).toContain("09:30");
    expect(formatExamTime("bad-date")).toBe("时间待定");
    expect(formatExamTime("2026-12-18T01:30:00.000Z", "bad-date")).toContain("09:30");
  });
});

describe("表单默认课程", () => {
  const courses = [{ id: "course-1" }, { id: "course-2" }];

  it("编辑记录和有效筛选优先，空筛选回退第一门课程", () => {
    expect(resolveDefaultCourseId("course-2", "", courses)).toBe("course-2");
    expect(resolveDefaultCourseId("", "course-2", courses)).toBe("course-2");
    expect(resolveDefaultCourseId("", "", courses)).toBe("course-1");
    expect(resolveDefaultCourseId(undefined, null, [])).toBe("");
  });
});

describe("成绩校验", () => {
  it("接受 0 分、100 分和 0、30 学分边界", () => {
    expect(validateGrade("0", "0")).toBeNull();
    expect(validateGrade("100", "30")).toBeNull();
    expect(validateGrade("59.5", "3.5")).toBeNull();
  });

  it("拒绝空白、非数字和越界值", () => {
    expect(validateGrade("", "3")).toMatch(/成绩/);
    expect(validateGrade("80", "")).toMatch(/学分/);
    expect(validateGrade("abc", "3")).toMatch(/成绩/);
    expect(validateGrade("101", "3")).toMatch(/成绩/);
    expect(validateGrade("-1", "3")).toMatch(/成绩/);
    expect(validateGrade("80", "31")).toMatch(/学分/);
    expect(validateGrade("80", "abc")).toMatch(/学分/);
  });
});

describe("考试倒计时", () => {
  const now = new Date("2026-12-07T00:00:00+08:00");

  it("已开始、已过期或无效时间返回空", () => {
    expect(examCountdown("2026-12-06T23:59:00+08:00", now)).toBe("");
    expect(examCountdown(now.toISOString(), now)).toBe("");
    expect(examCountdown("invalid", now)).toBe("");
  });

  it("未来考试返回非空中文倒计时", () => {
    expect(examCountdown("2026-12-07T18:00:00+08:00", now)).toBe("今天");
    expect(examCountdown("2026-12-08T09:00:00+08:00", now)).toBe("明天");
    expect(examCountdown("2026-12-18T09:00:00+08:00", now)).toMatch(/还有 \d+ 天/);
  });
});
