import { useMutation } from "@tanstack/react-query";
import { Link, useNavigate } from "@tanstack/react-router";
import { ApiError, request } from "@xuewei/api-client";
import { Button, Icon, Input } from "@xuewei/ui";
import { ArrowLeft, ArrowRight, Lock, Mail } from "lucide-react";
import { type FormEvent, useState } from "react";
import { AuthBrandPanel, AuthMobileBrand } from "../components/auth-brand";
import { EmailCodeLoginForm } from "../components/email-code-login-form";
import { useLogin, useRegistrationStatus } from "../lib/auth";
import { getLoginRegistrationCopy, getRegistrationAccess } from "../lib/registration";

/** 登录方式；两种方式共用邮箱与注册状态，但表单状态彼此独立。 */
type LoginMode = "password" | "code";

/**
 * 登录页。
 * 左侧复用品牌区，右侧是登录表单；注册入口和邀请制说明由公开状态接口决定。
 */
export function LoginPage() {
  const navigate = useNavigate();
  const login = useLogin();
  const registrationStatus = useRegistrationStatus();
  const registrationAccess = getRegistrationAccess(registrationStatus.data, {
    isPending: registrationStatus.isPending,
    hasError: registrationStatus.isError,
  });
  const registrationCopy = getLoginRegistrationCopy(registrationAccess);
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [mode, setMode] = useState<LoginMode>("password");
  const [showReactivate, setShowReactivate] = useState(false);
  const [reactivated, setReactivated] = useState(false);
  const reactivate = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/account/reactivate", {
        body: { email: email.trim().toLowerCase(), password },
      }),
    onSuccess: () => setReactivated(true),
  });

  /**
   * 提交登录。错误信息直接用后端 message，不自行编造文案。
   * 登录成功后回到今日流。
   */
  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    login.mutate({ email, password }, { onSuccess: () => void navigate({ to: "/today" }) });
  };

  const errorMessage =
    login.error instanceof ApiError
      ? login.error.message
      : login.isError
        ? "登录失败，请重试"
        : null;
  const reactivateError =
    reactivate.error instanceof Error ? reactivate.error.message : "恢复失败，请稍后重试";

  return (
    <div className="grid min-h-screen bg-paper lg:grid-cols-[1.05fr_0.95fr]">
      <AuthBrandPanel
        title={
          <>
            欢迎回来。
            <br />
            <span className="relative inline-block">
              今天也帮你记着。
              <span className="hero-highlight absolute -bottom-1 left-0 -z-10 h-[14px] w-full origin-left bg-amber" />
            </span>
          </>
        }
        description="课表、纪要、DDL 和通知都在同一个地方。登录后继续看今天该做什么。"
      />

      {/* ============ 右侧表单区 ============ */}
      <main className="relative flex items-center justify-center px-6 py-12">
        <Link
          to="/"
          className="absolute top-6 left-6 flex items-center gap-1.5 text-[13px] text-pencil transition-colors hover:text-ink lg:left-10"
        >
          <Icon icon={ArrowLeft} size="sm" />
          返回首页
        </Link>

        <div className="enter w-full max-w-[360px]">
          <AuthMobileBrand />

          <h2 className="font-display text-[30px] font-semibold tracking-[-0.035em] text-ink">
            登录
          </h2>
          <p className="mt-2 text-[13px] text-pencil">
            {mode === "code" ? "使用邮箱接收验证码，无需输入密码。" : registrationCopy.description}
          </p>

          <div className="mt-6 grid grid-cols-2 border-b border-line">
            <button
              type="button"
              aria-pressed={mode === "password"}
              onClick={() => {
                setMode("password");
                setShowReactivate(false);
              }}
              className={`h-9 border-b-2 text-[13px] transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen ${
                mode === "password"
                  ? "border-pen font-medium text-pen"
                  : "border-transparent text-pencil hover:text-ink"
              }`}
            >
              密码登录
            </button>
            <button
              type="button"
              aria-pressed={mode === "code"}
              onClick={() => {
                setMode("code");
                setShowReactivate(false);
              }}
              className={`h-9 border-b-2 text-[13px] transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen ${
                mode === "code"
                  ? "border-pen font-medium text-pen"
                  : "border-transparent text-pencil hover:text-ink"
              }`}
            >
              验证码登录
            </button>
          </div>

          {mode === "code" ? (
            <EmailCodeLoginForm
              email={email}
              onEmailChange={setEmail}
              registrationAccess={registrationAccess}
              onUsePassword={() => setMode("password")}
            />
          ) : (
            <form onSubmit={handleSubmit} className="mt-6 flex flex-col gap-4">
              <label htmlFor="login-email" className="flex flex-col gap-1.5">
                <span className="text-[13px] text-pencil">邮箱</span>
                <Input
                  id="login-email"
                  type="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder="name@school.edu.cn"
                  autoComplete="email"
                  icon={<Icon icon={Mail} size="sm" />}
                  required
                />
              </label>

              <label htmlFor="login-password" className="flex flex-col gap-1.5">
                <span className="text-[13px] text-pencil">密码</span>
                <Input
                  id="login-password"
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="输入你的密码"
                  autoComplete="current-password"
                  icon={<Icon icon={Lock} size="sm" />}
                  required
                />
              </label>

              <div className="-mt-1 flex justify-end">
                <Link
                  to="/forgot-password"
                  className="rounded-btn text-[12px] text-pen hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen"
                >
                  忘记密码？
                </Link>
              </div>

              {errorMessage ? (
                <p role="alert" className="text-[13px] text-redpen">
                  {errorMessage}
                </p>
              ) : null}

              <Button
                type="submit"
                size="lg"
                block
                disabled={login.isPending}
                icon={login.isPending ? undefined : <Icon icon={ArrowRight} size="sm" />}
                className="mt-2"
              >
                {login.isPending ? "登录中…" : "登录"}
              </Button>
            </form>
          )}

          <div className="mt-6 text-center text-[12px] leading-[1.7] text-pencil">
            <p>
              {registrationCopy.prompt}
              {registrationCopy.showLink ? (
                <Link
                  to="/register"
                  className="ml-1 rounded-btn font-medium text-pen hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen"
                >
                  {registrationCopy.linkLabel}
                </Link>
              ) : null}
            </p>
            {mode === "code" ? (
              <p className="mt-1">未注册邮箱需先创建账号，验证码登录不会自动注册。</p>
            ) : registrationAccess === "open" ? (
              <p className="mt-1">注册后需确认用户协议与隐私政策，无需邮箱验证码。</p>
            ) : (
              <p className="mt-1">首次登录后请修改初始密码。</p>
            )}
            <p className="mt-1">
              登录前请阅读
              <Link to="/legal/terms" target="_blank" className="mx-1 text-pen hover:underline">
                《用户服务协议》
              </Link>
              和
              <Link to="/legal/privacy" target="_blank" className="mx-1 text-pen hover:underline">
                《隐私政策》
              </Link>
              ，首次登录需主动确认。
            </p>
            <button
              type="button"
              onClick={() => {
                setShowReactivate((open) => !open);
                setReactivated(false);
                reactivate.reset();
              }}
              aria-expanded={showReactivate}
              className="mt-2 rounded-btn text-pen hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen"
            >
              曾停用账号？恢复登录
            </button>
          </div>

          {showReactivate ? (
            <form
              className="mt-4 flex flex-col gap-3 rounded-card border border-line bg-paper p-3"
              onSubmit={(event) => {
                event.preventDefault();
                setReactivated(false);
                reactivate.mutate();
              }}
            >
              <p className="text-[12px] leading-[1.6] text-pencil">
                使用原邮箱和密码恢复。仅适用于本人停用的账号；管理员停用的账号需联系管理员。
              </p>
              {reactivated ? (
                <p role="status" className="text-[12px] leading-[1.6] text-ok">
                  账号已恢复，请直接在上方登录。
                </p>
              ) : null}
              {reactivate.isError ? (
                <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
                  {reactivateError}
                </p>
              ) : null}
              <Button
                type="submit"
                size="sm"
                variant="secondary"
                disabled={reactivate.isPending || !email || !password}
              >
                {reactivate.isPending ? "恢复中…" : "恢复账号"}
              </Button>
            </form>
          ) : null}
        </div>
      </main>
    </div>
  );
}
