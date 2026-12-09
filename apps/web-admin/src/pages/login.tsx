import { useNavigate } from "@tanstack/react-router";
import { ApiError } from "@xuewei/api-client";
import { Avatar, Button, Icon, Input } from "@xuewei/ui";
import { ArrowRight, Lock, Mail } from "lucide-react";
import { type FormEvent, useState } from "react";
import { useLogin } from "../lib/auth";

/**
 * 管理端登录页。只有 role=admin 的账号能进入，
 * 角色不符时后端管理接口会返回 403，这里在登录成功后立即校验并提示。
 */
export function LoginPage() {
  const navigate = useNavigate();
  const login = useLogin();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [roleError, setRoleError] = useState<string | null>(null);

  /**
   * 提交登录。成功后校验角色，非管理员直接拒绝进入。
   */
  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setRoleError(null);
    login.mutate(
      { email, password },
      {
        onSuccess: (pair) => {
          if (pair.user.role !== "admin") {
            setRoleError("该账号不是管理员，无法进入管理端");
            return;
          }
          void navigate({ to: "/" });
        },
      },
    );
  };

  const errorMessage =
    roleError ??
    (login.error instanceof ApiError
      ? login.error.message
      : login.isError
        ? "登录失败，请重试"
        : null);

  return (
    <div className="flex min-h-screen items-center justify-center bg-paper px-6">
      <div className="enter w-full max-w-sm">
        <div className="mb-8 flex flex-col items-center gap-3">
          <Avatar size="lg" />
          <h1 className="text-page-title font-bold tracking-[-0.3px] text-ink">学委 · 管理端</h1>
          <p className="text-[13px] text-pencil">运营与止血开关</p>
        </div>

        <form onSubmit={handleSubmit} className="flex flex-col gap-4">
          <label htmlFor="admin-email" className="flex flex-col gap-1.5">
            <span className="text-[13px] text-pencil">邮箱</span>
            <Input
              id="admin-email"
              type="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              placeholder="admin@example.com"
              autoComplete="email"
              icon={<Icon icon={Mail} size="sm" />}
              required
            />
          </label>

          <label htmlFor="admin-password" className="flex flex-col gap-1.5">
            <span className="text-[13px] text-pencil">密码</span>
            <Input
              id="admin-password"
              type="password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              autoComplete="current-password"
              icon={<Icon icon={Lock} size="sm" />}
              required
            />
          </label>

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
          >
            {login.isPending ? "登录中…" : "登录"}
          </Button>
        </form>
      </div>
    </div>
  );
}
