import { describe, expect, it } from "vitest";
import {
  DEFAULT_EMAIL_CODE_RESEND_SECONDS,
  decrementResendSeconds,
  formatResendButtonLabel,
  getEmailCodeRetryAfter,
  normalizeEmailCodeForm,
  validateEmailCodeForm,
} from "./email-code-login";

describe("邮箱验证码表单", () => {
  it("规范化邮箱与验证码中的空白", () => {
    expect(normalizeEmailCodeForm({ email: " Student@EDU.cn ", code: "12 34 56" })).toEqual({
      email: "student@edu.cn",
      code: "123456",
    });
  });

  it("校验邮箱必填、格式和六位数字验证码", () => {
    expect(validateEmailCodeForm({ email: "", code: "" })).toEqual({
      email: "请输入邮箱",
      code: "请输入验证码",
    });
    expect(validateEmailCodeForm({ email: "not-an-email", code: "123456" }).email).toContain(
      "有效",
    );
    expect(validateEmailCodeForm({ email: "student@edu.cn", code: "12345" }).code).toContain(
      "6 位数字",
    );
    expect(validateEmailCodeForm({ email: "student@edu.cn", code: "12345a" }).code).toContain(
      "6 位数字",
    );
    expect(validateEmailCodeForm({ email: "student@edu.cn", code: "123456" })).toEqual({});
  });
});

describe("重发倒计时", () => {
  it("逐秒递减且不会出现负数，并生成按钮文案", () => {
    expect(decrementResendSeconds(60)).toBe(59);
    expect(decrementResendSeconds(1)).toBe(0);
    expect(decrementResendSeconds(0)).toBe(0);
    expect(formatResendButtonLabel(0)).toBe("发送验证码");
    expect(formatResendButtonLabel(9)).toBe("9 秒后重发");
    expect(DEFAULT_EMAIL_CODE_RESEND_SECONDS).toBe(60);
  });

  it("只从重发限流错误提取等待秒数，忽略其他错误", () => {
    expect(
      getEmailCodeRetryAfter({
        code: "RATE_LIMITED",
        message: "请稍后再试",
        details: { resend_after: 42 },
      }),
    ).toBe(42);
    expect(getEmailCodeRetryAfter({ code: "RATE_LIMITED", message: "请 18 秒后重试" })).toBe(18);
    expect(
      getEmailCodeRetryAfter({ code: "TOKEN_INVALID_OR_EXPIRED", message: "还有 18 秒" }),
    ).toBe(null);
    expect(getEmailCodeRetryAfter({ code: "RATE_LIMITED", message: "操作频繁" })).toBeNull();
  });
});
