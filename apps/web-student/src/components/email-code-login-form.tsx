import { Link, useNavigate } from "@tanstack/react-router";
import type { Schemas } from "@xuewei/api-client";
import { ApiError } from "@xuewei/api-client";
import { Button, Icon, Input } from "@xuewei/ui";
import { ArrowRight, Lock, Mail } from "lucide-react";
import { type FormEvent, useEffect, useState } from "react";
import { useLoginWithCode, useSendEmailCode } from "../lib/auth";
import {
  DEFAULT_EMAIL_CODE_RESEND_SECONDS,
  decrementResendSeconds,
  type EmailCodeFormErrors,
  formatResendButtonLabel,
  getEmailCodeRetryAfter,
  normalizeEmailCodeForm,
  validateEmailCodeEmail,
  validateEmailCodeForm,
} from "../lib/email-code-login";
import type { RegistrationAccess } from "../lib/registration";

/** 验证码登录表单所需的页面状态，邮箱与密码表单共享以保留用户输入。 */
interface EmailCodeLoginFormProps {
  email: string;
  onEmailChange: (email: string) => void;
  registrationAccess: RegistrationAccess;
  onUsePassword: () => void;
}

/**
 * 邮箱验证码登录。
 * 发送结果严格按 sent 与 debug_code 展示，不把开发环境的调试码描述成已发邮件。
 */
export function EmailCodeLoginForm({
  email,
  onEmailChange,
  registrationAccess,
  onUsePassword,
}: EmailCodeLoginFormProps) {
  const navigate = useNavigate();
  const sendCode = useSendEmailCode();
  const loginWithCode = useLoginWithCode();
  const [code, setCode] = useState("");
  const [errors, setErrors] = useState<EmailCodeFormErrors>({});
  const [resendSeconds, setResendSeconds] = useState(0);
  const [sentResult, setSentResult] = useState<Schemas["EmailCodeSendResult"] | null>(null);
  const countdownActive = resendSeconds > 0;

  useEffect(() => {
    if (!countdownActive) return;
    const timer = window.setInterval(() => {
      setResendSeconds((seconds) => decrementResendSeconds(seconds));
    }, 1000);
    return () => window.clearInterval(timer);
  }, [countdownActive]);

  /** 修改邮箱后旧的发送提示不再适用于新地址，同时解除旧地址的倒计时。 */
  function changeEmail(nextEmail: string) {
    onEmailChange(nextEmail);
    setErrors((current) => ({ ...current, email: undefined }));
    setSentResult(null);
    setResendSeconds(0);
    sendCode.reset();
    loginWithCode.reset();
  }

  /** 发送前只校验邮箱，不要求用户已经填写验证码。 */
  function handleSendCode() {
    if (sendCode.isPending) return;
    const emailError = validateEmailCodeEmail(email);
    setErrors((current) => ({ ...current, email: emailError }));
    if (emailError) {
      document.getElementById("login-email")?.focus();
      return;
    }

    const normalizedEmail = email.trim().toLowerCase();
    onEmailChange(normalizedEmail);
    setSentResult(null);
    sendCode.reset();
    sendCode.mutate(normalizedEmail, {
      onSuccess: (result) => {
        setSentResult(result);
        setResendSeconds(
          result.resend_after > 0 ? result.resend_after : DEFAULT_EMAIL_CODE_RESEND_SECONDS,
        );
      },
      onError: (error) => {
        const retryAfter = getEmailCodeRetryAfter(error);
        if (retryAfter !== null) setResendSeconds(retryAfter);
      },
    });
  }

  /** 校验六位数字验证码；成功后保存令牌并由既有协议门禁接管。 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (loginWithCode.isPending) return;

    const normalized = normalizeEmailCodeForm({ email, code });
    const nextErrors = validateEmailCodeForm(normalized);
    onEmailChange(normalized.email);
    setCode(normalized.code);
    setErrors(nextErrors);

    if (nextErrors.email || nextErrors.code) {
      const firstInvalid = nextErrors.email ? "login-email" : "login-code";
      document.getElementById(firstInvalid)?.focus();
      return;
    }

    loginWithCode.reset();
    loginWithCode.mutate(normalized, {
      onSuccess: () => void navigate({ to: "/today" }),
    });
  }

  const sendErrorMessage = sendCode.isError
    ? sendCode.error instanceof ApiError
      ? sendCode.error.message
      : "验证码发送失败，请稍后重试"
    : null;
  const loginError = loginWithCode.error;
  const loginErrorCode = loginError instanceof ApiError ? loginError.code : null;
  const loginErrorMessage = loginWithCode.isError
    ? loginError instanceof ApiError
      ? loginError.message
      : "验证码登录失败，请重试"
    : null;
  const debugCode = sentResult?.debug_code?.trim();
  const showDebugCode = !import.meta.env.PROD && Boolean(debugCode);
  const registrationClosed = loginErrorCode === "REGISTRATION_DISABLED";
  const accountDisabled = loginErrorCode === "ACCOUNT_DISABLED";
  const registrationLinkLabel = registrationAccess === "open" ? "前往注册" : "查看注册说明";

  return (
    <form onSubmit={handleSubmit} className="mt-6 flex flex-col gap-4" noValidate>
      <label htmlFor="login-email" className="flex flex-col gap-1.5">
        <span className="text-[13px] text-pencil">邮箱</span>
        <Input
          id="login-email"
          type="email"
          value={email}
          onChange={(event) => changeEmail(event.target.value)}
          placeholder="name@school.edu.cn"
          autoComplete="email"
          icon={<Icon icon={Mail} size="sm" />}
          aria-invalid={errors.email ? true : undefined}
          aria-describedby={errors.email ? "login-email-error" : undefined}
          required
        />
        {errors.email ? (
          <span id="login-email-error" className="text-[12px] text-redpen">
            {errors.email}
          </span>
        ) : null}
      </label>

      <div className="flex flex-col gap-1.5">
        <label htmlFor="login-code" className="text-[13px] text-pencil">
          验证码
        </label>
        <div className="flex items-start gap-2">
          <div className="min-w-0 flex-1">
            <Input
              id="login-code"
              type="text"
              inputMode="numeric"
              pattern="[0-9]*"
              maxLength={6}
              value={code}
              onChange={(event) => {
                setCode(event.target.value.replace(/\D/g, "").slice(0, 6));
                setErrors((current) => ({ ...current, code: undefined }));
                if (loginWithCode.isError) loginWithCode.reset();
              }}
              placeholder="6 位数字"
              autoComplete="one-time-code"
              icon={<Icon icon={Lock} size="sm" />}
              aria-invalid={errors.code ? true : undefined}
              aria-describedby={errors.code ? "login-code-error" : "login-code-hint"}
              required
            />
          </div>
          <Button
            type="button"
            variant="secondary"
            className="h-9 shrink-0 px-3"
            onClick={handleSendCode}
            disabled={sendCode.isPending || countdownActive}
          >
            {sendCode.isPending ? "发送中…" : formatResendButtonLabel(resendSeconds)}
          </Button>
        </div>
        {errors.code ? (
          <span id="login-code-error" className="text-[12px] text-redpen">
            {errors.code}
          </span>
        ) : (
          <span id="login-code-hint" className="text-[11px] text-pencil">
            验证码 5 分钟内有效，只能使用一次。
          </span>
        )}
      </div>

      {sendErrorMessage ? (
        <div role="alert" className="text-[13px] leading-[1.7] text-redpen">
          <p>{sendErrorMessage}</p>
          <button
            type="button"
            onClick={onUsePassword}
            className="mt-1 rounded-btn text-pen hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen"
          >
            改用密码登录
          </button>
        </div>
      ) : null}

      {sentResult?.sent === true ? (
        <p role="status" className="text-[12px] leading-[1.7] text-ok">
          验证码已发送
          {sentResult.expire_minutes > 0 ? `，${sentResult.expire_minutes} 分钟内有效` : ""}
          。如果没有收到，请检查垃圾邮件或稍后重发。
        </p>
      ) : null}

      {sentResult?.sent === false ? (
        <p role="status" className="text-[12px] leading-[1.7] text-pencil">
          当前开发环境未实际发信
          {showDebugCode
            ? "，可直接使用下方开发环境验证码。"
            : "，且未返回可用的开发验证码；请改用密码登录或联系管理员。"}
        </p>
      ) : null}

      {showDebugCode ? (
        <p className="rounded-btn border border-line bg-paper px-3 py-2 text-[12px] leading-[1.7] text-ink">
          开发环境验证码：<span className="font-semibold tracking-[0.18em]">{debugCode}</span>
        </p>
      ) : null}

      {loginErrorMessage ? (
        <div role="alert" className="text-[13px] leading-[1.7] text-redpen">
          <p>{loginErrorMessage}</p>
          {registrationClosed ? (
            <p className="mt-1 text-[12px]">
              该邮箱可能尚未注册，或当前已关闭自助注册。可
              <Link
                to="/register"
                className="mx-1 rounded-btn font-medium text-pen hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen"
              >
                {registrationLinkLabel}
              </Link>
              ，或联系管理员开通账号。
            </p>
          ) : null}
          {accountDisabled ? (
            <p className="mt-1 text-[12px]">管理员停用的账号无法自行恢复，请联系管理员处理。</p>
          ) : null}
        </div>
      ) : null}

      <Button
        type="submit"
        size="lg"
        block
        disabled={loginWithCode.isPending}
        icon={loginWithCode.isPending ? undefined : <Icon icon={ArrowRight} size="sm" />}
        className="mt-1"
      >
        {loginWithCode.isPending ? "登录中…" : "验证码登录"}
      </Button>

      <div className="text-center">
        <button
          type="button"
          onClick={onUsePassword}
          className="rounded-btn text-[12px] text-pen hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen"
        >
          返回密码登录
        </button>
      </div>
    </form>
  );
}
