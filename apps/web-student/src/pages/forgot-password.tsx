import { useMutation } from "@tanstack/react-query";
import { Link, useNavigate } from "@tanstack/react-router";
import { ApiError, request, type Schemas } from "@xuewei/api-client";
import { Button, Icon, Input } from "@xuewei/ui";
import { ArrowLeft, CheckCircle2, KeyRound, Lock, Mail } from "lucide-react";
import { type FormEvent, useState } from "react";
import { XueweiMascot } from "../components/xuewei-mascot";

/** 找回流程：先请求验证码，再重置密码，最后明确提示返回登录。 */
type ResetStep = "request" | "confirm" | "success";

/**
 * 读取接口错误；SMTP 未配置时补充具体原因，避免只显示笼统的“服务不可用”。
 */
function getErrorMessage(error: unknown, fallback: string): string {
  if (error instanceof ApiError && error.code === "EMAIL_NOT_CONFIGURED") {
    return "邮件服务（SMTP）尚未配置，请联系管理员处理。";
  }
  return error instanceof Error ? error.message : fallback;
}

/**
 * 校验新密码，规则与设置页修改密码保持一致。
 */
function validatePassword(password: string, confirmPassword: string): string | null {
  if (password.length < 8 || !/[A-Za-z]/.test(password) || !/\d/.test(password)) {
    return "新密码至少 8 位，并同时包含字母和数字";
  }
  if (password !== confirmPassword) return "两次输入的新密码不一致";
  return null;
}

/**
 * 忘记密码页。邮箱找回与验证码重置均为公开接口；
 * 调试验证码只在 Vite 开发环境展示，生产构建不会显示或兜底生成验证码。
 */
export function ForgotPasswordPage() {
  const navigate = useNavigate();
  const [step, setStep] = useState<ResetStep>("request");
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [validationError, setValidationError] = useState<string | null>(null);
  const [sendResult, setSendResult] = useState<Schemas["EmailActionResult"] | null>(null);

  const sendCode = useMutation({
    mutationFn: (payload: { email: string }) =>
      request("post", "/api/v1/auth/forgot-password", { body: payload }),
    onSuccess: (result) => setSendResult(result),
  });

  const resetPassword = useMutation({
    mutationFn: (payload: { email: string; code: string; password: string }) =>
      request("post", "/api/v1/auth/reset-password", { body: payload }),
    onSuccess: () => {
      setPassword("");
      setConfirmPassword("");
      setCode("");
      setStep("success");
    },
  });

  /** 请求验证码成功后进入第二步；失败时保留邮箱便于重试。 */
  function handleRequestCode(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setValidationError(null);
    const normalizedEmail = email.trim().toLowerCase();
    if (!normalizedEmail) {
      setValidationError("请输入登录邮箱");
      return;
    }
    setEmail(normalizedEmail);
    sendCode.mutate(
      { email: normalizedEmail },
      {
        onSuccess: (result) => {
          setSendResult(result);
          setCode("");
          resetPassword.reset();
          setStep("confirm");
        },
      },
    );
  }

  /** 校验两次密码后提交验证码和新密码，不把验证码写入 URL。 */
  function handleResetPassword(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const passwordError = validatePassword(password, confirmPassword);
    setValidationError(passwordError);
    if (passwordError) return;
    resetPassword.mutate({ email, code: code.trim(), password });
  }

  /** 返回邮箱步骤，清空旧验证码与错误，避免把旧验证码带到新邮箱。 */
  function handleChangeEmail() {
    setStep("request");
    setCode("");
    setPassword("");
    setConfirmPassword("");
    setSendResult(null);
    setValidationError(null);
    sendCode.reset();
    resetPassword.reset();
  }

  const sendError = sendCode.isError
    ? getErrorMessage(sendCode.error, "验证码发送失败，请稍后重试")
    : null;
  const resetError = resetPassword.isError
    ? getErrorMessage(resetPassword.error, "密码重置失败，请检查验证码")
    : null;
  const error = validationError ?? sendError ?? resetError;
  const debugCode = import.meta.env.DEV && sendCode.isSuccess ? sendResult?.debug_code : undefined;

  return (
    <main className="relative flex min-h-screen items-center justify-center bg-paper px-6 py-14">
      <Link
        to="/login"
        className="absolute top-6 left-6 flex items-center gap-1.5 rounded-btn text-[13px] text-pencil transition-colors hover:text-ink focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen lg:left-10"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回登录
      </Link>

      <div className="enter w-full max-w-[400px]">
        <div className="mb-8 flex items-center gap-2.5">
          <XueweiMascot size={38} />
          <span className="text-[20px] font-bold text-ink">学委</span>
        </div>

        {step === "success" ? (
          <section aria-labelledby="reset-success-title">
            <Icon icon={CheckCircle2} size="lg" className="text-ok" />
            <h1
              id="reset-success-title"
              className="mt-4 text-[26px] font-bold tracking-[-0.5px] text-ink"
            >
              密码已重置
            </h1>
            <p className="mt-2 text-[13px] leading-[1.7] text-pencil">
              请使用新密码登录。为保障账号安全，原有登录会话已失效。
            </p>
            <Button
              type="button"
              size="lg"
              block
              className="mt-8"
              onClick={() => void navigate({ to: "/login" })}
            >
              返回登录
            </Button>
          </section>
        ) : (
          <>
            <h1 className="text-[26px] font-bold tracking-[-0.5px] text-ink">
              {step === "request" ? "找回密码" : "设置新密码"}
            </h1>
            <p className="mt-2 text-[13px] leading-[1.7] text-pencil">
              {step === "request"
                ? "输入登录邮箱，我们会发送 6 位重置验证码。"
                : `验证码已发送至 ${email}，请查收邮件并完成重置。`}
            </p>

            {step === "request" ? (
              <form onSubmit={handleRequestCode} className="mt-8 flex flex-col gap-4">
                <label htmlFor="forgot-email" className="flex flex-col gap-1.5">
                  <span className="text-[13px] text-pencil">邮箱</span>
                  <Input
                    id="forgot-email"
                    type="email"
                    value={email}
                    onChange={(event) => setEmail(event.target.value)}
                    placeholder="name@school.edu.cn"
                    autoComplete="email"
                    maxLength={254}
                    icon={<Icon icon={Mail} size="sm" />}
                    required
                  />
                </label>

                {error ? (
                  <p role="alert" className="text-[13px] leading-[1.6] text-redpen">
                    {error}
                  </p>
                ) : null}

                <Button type="submit" size="lg" block disabled={sendCode.isPending}>
                  {sendCode.isPending ? "发送中…" : "发送验证码"}
                </Button>
              </form>
            ) : (
              <form onSubmit={handleResetPassword} className="mt-7 flex flex-col gap-4">
                {sendCode.isSuccess && sendResult?.message ? (
                  <p role="status" className="text-[12px] leading-[1.6] text-pencil">
                    {sendResult.message}
                  </p>
                ) : null}

                {import.meta.env.DEV && debugCode ? (
                  <p className="rounded-btn border border-line bg-amber/35 px-3 py-2 text-[12px] leading-[1.6] text-ink">
                    开发环境验证码：<span className="font-bold tabular-nums">{debugCode}</span>
                    <br />
                    仅用于本地联调，生产环境不会显示。
                  </p>
                ) : null}

                <label htmlFor="reset-code" className="flex flex-col gap-1.5">
                  <span className="text-[13px] text-pencil">6 位验证码</span>
                  <Input
                    id="reset-code"
                    type="text"
                    inputMode="numeric"
                    pattern="[0-9]{6}"
                    value={code}
                    onChange={(event) => setCode(event.target.value.replace(/\D/g, "").slice(0, 6))}
                    placeholder="请输入邮件中的验证码"
                    autoComplete="one-time-code"
                    maxLength={6}
                    icon={<Icon icon={KeyRound} size="sm" />}
                    required
                  />
                </label>

                <label htmlFor="reset-password" className="flex flex-col gap-1.5">
                  <span className="text-[13px] text-pencil">新密码</span>
                  <Input
                    id="reset-password"
                    type="password"
                    value={password}
                    onChange={(event) => setPassword(event.target.value)}
                    autoComplete="new-password"
                    minLength={8}
                    maxLength={128}
                    aria-describedby="reset-password-hint"
                    icon={<Icon icon={Lock} size="sm" />}
                    required
                  />
                </label>

                <label htmlFor="reset-confirm-password" className="flex flex-col gap-1.5">
                  <span className="text-[13px] text-pencil">确认新密码</span>
                  <Input
                    id="reset-confirm-password"
                    type="password"
                    value={confirmPassword}
                    onChange={(event) => setConfirmPassword(event.target.value)}
                    autoComplete="new-password"
                    minLength={8}
                    maxLength={128}
                    icon={<Icon icon={Lock} size="sm" />}
                    required
                  />
                </label>

                <p id="reset-password-hint" className="text-[11px] text-pencil">
                  至少 8 位，同时包含字母和数字；不强制特殊字符。
                </p>

                {error ? (
                  <p role="alert" className="text-[13px] leading-[1.6] text-redpen">
                    {error}
                  </p>
                ) : null}

                <Button type="submit" size="lg" block disabled={resetPassword.isPending}>
                  {resetPassword.isPending ? "重置中…" : "确认重置密码"}
                </Button>

                <div className="flex flex-wrap items-center justify-between gap-2 text-[12px]">
                  <button
                    type="button"
                    onClick={handleChangeEmail}
                    disabled={sendCode.isPending || resetPassword.isPending}
                    className="rounded-btn text-pencil hover:text-ink focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen disabled:opacity-55"
                  >
                    使用其他邮箱找回
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setValidationError(null);
                      resetPassword.reset();
                      sendCode.mutate({ email });
                    }}
                    disabled={sendCode.isPending || resetPassword.isPending}
                    className="rounded-btn font-medium text-pen hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen disabled:opacity-55"
                  >
                    {sendCode.isPending ? "重新发送中…" : "重新发送验证码"}
                  </button>
                </div>
              </form>
            )}
          </>
        )}
      </div>
    </main>
  );
}
