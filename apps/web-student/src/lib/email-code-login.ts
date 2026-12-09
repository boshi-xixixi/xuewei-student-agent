/** 邮箱验证码登录的纯函数：输入规范化、校验与重发倒计时。 */

/** 后端约定的验证码长度。 */
export const EMAIL_CODE_LENGTH = 6;

/** 发送接口未给出等待秒数时使用的重发间隔。 */
export const DEFAULT_EMAIL_CODE_RESEND_SECONDS = 60;

/** 验证码表单原始值或规范化后的值。 */
export interface EmailCodeFormValues {
  email: string;
  code: string;
}

/** 按字段保存的校验错误。 */
export type EmailCodeFormErrors = Partial<Record<keyof EmailCodeFormValues, string>>;

/** 邮箱去首尾空白并转小写；验证码仅去除粘贴时带入的空白。 */
export function normalizeEmailCodeForm(values: EmailCodeFormValues): EmailCodeFormValues {
  return {
    email: values.email.trim().toLowerCase(),
    code: values.code.replace(/\s/g, ""),
  };
}

/** 只校验邮箱，供“发送验证码”按钮在不检查验证码字段时复用。 */
export function validateEmailCodeEmail(value: string): string | undefined {
  const email = value.trim();
  if (!email) return "请输入邮箱";
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return "请输入有效的邮箱地址";
  }
  return undefined;
}

/** 校验邮箱与六位数字验证码，不替后端判断验证码是否正确。 */
export function validateEmailCodeForm(values: EmailCodeFormValues): EmailCodeFormErrors {
  const errors: EmailCodeFormErrors = {};
  const emailError = validateEmailCodeEmail(values.email);
  if (emailError) errors.email = emailError;

  const code = values.code.replace(/\s/g, "");
  if (!code) {
    errors.code = "请输入验证码";
  } else if (!/^\d{6}$/.test(code)) {
    errors.code = "验证码为 6 位数字";
  }

  return errors;
}

/** 倒计时逐秒递减，到零后保持为零。 */
export function decrementResendSeconds(seconds: number): number {
  return Math.max(0, seconds - 1);
}

/** 生成发送按钮文案；加载状态由组件另行覆盖。 */
export function formatResendButtonLabel(seconds: number): string {
  return seconds > 0 ? `${seconds} 秒后重发` : "发送验证码";
}

/** 从限流错误的 details 或中文 message 中提取可展示的等待秒数。 */
export function getEmailCodeRetryAfter(error: unknown): number | null {
  if (typeof error !== "object" || error === null) return null;

  const candidate = error as {
    code?: unknown;
    message?: unknown;
    details?: unknown;
  };
  if (candidate.code !== "RATE_LIMITED") return null;

  const details = candidate.details;
  if (typeof details === "object" && details !== null) {
    const record = details as Record<string, unknown>;
    for (const key of ["resend_after", "retry_after", "retry_after_seconds"]) {
      const seconds = toPositiveSeconds(record[key]);
      if (seconds !== null) return seconds;
    }
  }

  if (typeof candidate.message === "string") {
    const matched = candidate.message.match(/(\d+)\s*秒/);
    if (matched) return toPositiveSeconds(Number(matched[1]));
  }

  return null;
}

/** 把服务端秒数限制在合理范围，避免异常响应导致按钮长期不可用。 */
function toPositiveSeconds(value: unknown): number | null {
  const seconds = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(seconds) || seconds <= 0) return null;
  return Math.min(3600, Math.floor(seconds));
}
