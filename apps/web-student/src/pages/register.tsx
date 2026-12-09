import { Link, useNavigate } from "@tanstack/react-router";
import { ApiError } from "@xuewei/api-client";
import { Button, Icon, Input } from "@xuewei/ui";
import {
  ArrowLeft,
  ArrowRight,
  Eye,
  EyeOff,
  LoaderCircle,
  Lock,
  Mail,
  UserRound,
} from "lucide-react";
import { type FormEvent, useState } from "react";
import { AuthBrandPanel, AuthMobileBrand } from "../components/auth-brand";
import { useRegister, useRegistrationStatus } from "../lib/auth";
import {
  getRegistrationAccess,
  normalizeRegistrationForm,
  type RegistrationField,
  type RegistrationFormErrors,
  type RegistrationFormValues,
  validateRegistrationForm,
} from "../lib/registration";

/** 密码输入框属性；可见性只保存在当前组件内。 */
interface PasswordFieldProps {
  id: string;
  label: string;
  value: string;
  onChange: (value: string) => void;
  error?: string;
  hint?: string;
}

/**
 * 带显示/隐藏按钮的密码输入框。
 * 错误通过 aria-describedby 关联，按钮有可访问名称和按下状态。
 */
function PasswordField({ id, label, value, onChange, error, hint }: PasswordFieldProps) {
  const [visible, setVisible] = useState(false);
  const descriptionId = error ? `${id}-error` : hint ? `${id}-hint` : undefined;

  return (
    <div className="flex flex-col gap-1.5">
      <label htmlFor={id} className="text-[13px] text-pencil">
        {label}
      </label>
      <div className="relative">
        <Input
          id={id}
          type={visible ? "text" : "password"}
          value={value}
          onChange={(event) => onChange(event.target.value)}
          autoComplete="new-password"
          minLength={8}
          maxLength={128}
          placeholder="至少 8 位，含字母和数字"
          icon={<Icon icon={Lock} size="sm" />}
          className="pr-10"
          aria-invalid={error ? true : undefined}
          aria-describedby={descriptionId}
          required
        />
        <button
          type="button"
          onClick={() => setVisible((current) => !current)}
          aria-label={visible ? `隐藏${label}` : `显示${label}`}
          aria-pressed={visible}
          className="absolute inset-y-0 right-0 flex h-9 w-9 items-center justify-center rounded-btn text-pencil transition-colors hover:text-ink focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen"
        >
          <Icon icon={visible ? EyeOff : Eye} size="sm" />
        </button>
      </div>
      {error ? (
        <p id={`${id}-error`} className="text-[12px] leading-[1.5] text-redpen">
          {error}
        </p>
      ) : hint ? (
        <p id={`${id}-hint`} className="text-[11px] leading-[1.5] text-pencil">
          {hint}
        </p>
      ) : null}
    </div>
  );
}

/**
 * 学生自助注册页。
 * 只有明确拿到 open 状态才渲染可提交表单；邀请制、加载中和未知状态均不提供假表单。
 */
export function RegisterPage() {
  const navigate = useNavigate();
  const registrationStatus = useRegistrationStatus();
  const register = useRegister();
  const access = getRegistrationAccess(registrationStatus.data, {
    isPending: registrationStatus.isPending,
    hasError: registrationStatus.isError,
  });
  // 页面打开后开关可能被关闭；以提交时的稳定错误码为准立即收起表单。
  const registrationClosed =
    register.isError &&
    register.error instanceof ApiError &&
    register.error.code === "REGISTRATION_DISABLED";
  const showInviteOnly = access === "invite_only" || registrationClosed;

  const [values, setValues] = useState<RegistrationFormValues>({
    email: "",
    displayName: "",
    password: "",
    confirmPassword: "",
  });
  const [errors, setErrors] = useState<RegistrationFormErrors>({});

  /**
   * 更新单个字段并清除该字段旧错误，避免用户修正后仍展示过时提示。
   */
  function updateField(field: keyof RegistrationFormValues, nextValue: string) {
    setValues((current) => ({ ...current, [field]: nextValue }));
    setErrors((current) => {
      if (!current[field]) return current;
      const next = { ...current };
      delete next[field];
      return next;
    });
  }

  /**
   * 校验并提交注册。邮箱和昵称先规范化；成功后由 mutation 保存会话并进入今日流，
   * 首次协议确认仍由工作台的 ConsentGate 接管。
   */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (register.isPending) return;

    const normalized = normalizeRegistrationForm(values);
    const nextErrors = validateRegistrationForm(normalized);
    setValues(normalized);
    setErrors(nextErrors);

    const firstInvalidField = (
      ["email", "displayName", "password", "confirmPassword"] as RegistrationField[]
    ).find((field) => nextErrors[field]);
    if (firstInvalidField) {
      document.getElementById(`register-${firstInvalidField}`)?.focus();
      return;
    }

    register.reset();
    register.mutate(
      {
        email: normalized.email,
        password: normalized.password,
        displayName: normalized.displayName || undefined,
      },
      { onSuccess: () => void navigate({ to: "/today" }) },
    );
  }

  const submitError = register.isError
    ? register.error instanceof ApiError
      ? register.error.message
      : "注册失败，请稍后重试"
    : null;
  const duplicateEmail =
    register.error instanceof ApiError && register.error.code === "EMAIL_ALREADY_EXISTS";
  const statusError =
    registrationStatus.error instanceof ApiError
      ? registrationStatus.error.message
      : "请检查网络后重试。为避免误操作，暂时不会显示注册表。";

  return (
    <div className="grid min-h-screen bg-paper lg:grid-cols-[1.05fr_0.95fr]">
      <AuthBrandPanel
        title={
          <>
            从今天开始。
            <br />
            <span className="relative inline-block">
              学委帮你记着。
              <span className="hero-highlight absolute -bottom-1 left-0 -z-10 h-[14px] w-full origin-left bg-amber" />
            </span>
          </>
        }
        description="课表、纪要、DDL 和通知都在同一个地方。创建账号后，从今天的学习安排开始。"
      />

      <main className="relative flex min-h-screen items-start justify-center px-6 py-20 lg:items-center lg:py-12">
        <Link
          to="/login"
          className="absolute top-6 left-6 flex items-center gap-1.5 rounded-btn text-[13px] text-pencil transition-colors hover:text-ink focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-pen lg:left-10"
        >
          <Icon icon={ArrowLeft} size="sm" />
          返回登录
        </Link>

        <div className="enter w-full max-w-[380px]">
          <AuthMobileBrand />

          {access === "loading" ? (
            <section aria-labelledby="register-status-title" role="status">
              <Icon icon={LoaderCircle} size="md" className="animate-spin text-pen" />
              <h1
                id="register-status-title"
                className="mt-4 font-display text-[30px] font-semibold tracking-[-0.035em] text-ink"
              >
                正在确认注册方式
              </h1>
              <p className="mt-2 text-[13px] leading-[1.7] text-pencil">
                请稍候，确认当前是否开放自助注册。
              </p>
            </section>
          ) : null}

          {showInviteOnly ? (
            <section aria-labelledby="register-status-title">
              <h1
                id="register-status-title"
                className="font-display text-[30px] font-semibold tracking-[-0.035em] text-ink"
              >
                当前为邀请制
              </h1>
              <p className="mt-3 text-[13px] leading-[1.8] text-pencil">
                自助注册暂未开放，账号由管理员统一发放。已有账号可直接登录，首次登录后请修改初始密码。
              </p>
              {registrationClosed && submitError ? (
                <p role="alert" className="mt-3 text-[13px] leading-[1.7] text-redpen">
                  {submitError}
                </p>
              ) : null}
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
          ) : null}

          {access === "unknown" && !registrationClosed ? (
            <section aria-labelledby="register-status-title">
              <h1
                id="register-status-title"
                className="font-display text-[30px] font-semibold tracking-[-0.035em] text-ink"
              >
                暂时无法确认注册状态
              </h1>
              <p role="alert" className="mt-3 text-[13px] leading-[1.8] text-redpen">
                {statusError}
              </p>
              <p className="mt-2 text-[12px] leading-[1.7] text-pencil">
                注册入口是否开放尚未确认，因此当前不显示注册表。你也可以先返回登录。
              </p>
              <div className="mt-7 flex flex-col gap-3">
                <Button
                  type="button"
                  size="lg"
                  block
                  disabled={registrationStatus.isFetching}
                  onClick={() => void registrationStatus.refetch()}
                  icon={
                    registrationStatus.isFetching ? (
                      <Icon icon={LoaderCircle} size="sm" className="animate-spin" />
                    ) : undefined
                  }
                >
                  {registrationStatus.isFetching ? "正在重试…" : "重新检查"}
                </Button>
                <Button
                  type="button"
                  size="lg"
                  variant="secondary"
                  block
                  onClick={() => void navigate({ to: "/login" })}
                >
                  返回登录
                </Button>
              </div>
            </section>
          ) : null}

          {access === "open" && !registrationClosed ? (
            <>
              <h1 className="font-display text-[30px] font-semibold tracking-[-0.035em] text-ink">
                创建账号
              </h1>
              <p className="mt-2 text-[13px] leading-[1.7] text-pencil">
                用邮箱设置登录密码即可，无需邮箱验证码。首次进入仍需确认用户协议与隐私政策。
              </p>

              <form onSubmit={handleSubmit} noValidate className="mt-7 flex flex-col gap-3.5">
                <div className="flex flex-col gap-1.5">
                  <label htmlFor="register-email" className="text-[13px] text-pencil">
                    邮箱
                  </label>
                  <Input
                    id="register-email"
                    type="email"
                    value={values.email}
                    onChange={(event) => updateField("email", event.target.value)}
                    placeholder="name@school.edu.cn"
                    autoComplete="email"
                    inputMode="email"
                    maxLength={254}
                    icon={<Icon icon={Mail} size="sm" />}
                    aria-invalid={errors.email ? true : undefined}
                    aria-describedby={errors.email ? "register-email-error" : undefined}
                    required
                  />
                  {errors.email ? (
                    <p id="register-email-error" className="text-[12px] text-redpen">
                      {errors.email}
                    </p>
                  ) : null}
                </div>

                <div className="flex flex-col gap-1.5">
                  <label htmlFor="register-displayName" className="text-[13px] text-pencil">
                    昵称 <span className="text-pencil/80">（可选）</span>
                  </label>
                  <Input
                    id="register-displayName"
                    type="text"
                    value={values.displayName}
                    onChange={(event) => updateField("displayName", event.target.value)}
                    placeholder="怎么称呼你"
                    autoComplete="nickname"
                    maxLength={80}
                    icon={<Icon icon={UserRound} size="sm" />}
                    aria-invalid={errors.displayName ? true : undefined}
                    aria-describedby={errors.displayName ? "register-displayName-error" : undefined}
                  />
                  {errors.displayName ? (
                    <p id="register-displayName-error" className="text-[12px] text-redpen">
                      {errors.displayName}
                    </p>
                  ) : null}
                </div>

                <PasswordField
                  id="register-password"
                  label="密码"
                  value={values.password}
                  onChange={(nextValue) => updateField("password", nextValue)}
                  error={errors.password}
                  hint="至少 8 位，同时包含字母和数字；不强制特殊字符。"
                />

                <PasswordField
                  id="register-confirmPassword"
                  label="确认密码"
                  value={values.confirmPassword}
                  onChange={(nextValue) => updateField("confirmPassword", nextValue)}
                  error={errors.confirmPassword}
                />

                {submitError ? (
                  <div role="alert" className="flex flex-col gap-1 text-[13px] leading-[1.6]">
                    <p className="text-redpen">{submitError}</p>
                    {duplicateEmail ? (
                      <p className="text-pencil">
                        这个邮箱已有账号，请
                        <Link to="/login" className="mx-1 font-medium text-pen hover:underline">
                          返回登录
                        </Link>
                        ；忘记密码可在登录页找回。
                      </p>
                    ) : null}
                  </div>
                ) : null}

                <Button
                  type="submit"
                  size="lg"
                  block
                  disabled={register.isPending}
                  icon={register.isPending ? undefined : <Icon icon={ArrowRight} size="sm" />}
                  className="mt-1"
                >
                  {register.isPending ? "创建中…" : "创建账号"}
                </Button>
              </form>

              <p className="mt-5 text-center text-[12px] leading-[1.7] text-pencil">
                已有账号？
                <Link to="/login" className="ml-1 font-medium text-pen hover:underline">
                  返回登录
                </Link>
              </p>
            </>
          ) : null}

          <p className="mt-5 text-center text-[12px] leading-[1.8] text-pencil">
            注册前请阅读
            <Link to="/legal/terms" target="_blank" className="mx-1 text-pen hover:underline">
              《用户服务协议》
            </Link>
            和
            <Link to="/legal/privacy" target="_blank" className="mx-1 text-pen hover:underline">
              《隐私政策》
            </Link>
            ，首次进入需主动确认。
          </p>
        </div>
      </main>
    </div>
  );
}
