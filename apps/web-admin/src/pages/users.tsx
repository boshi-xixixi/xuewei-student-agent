import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, request, type Schemas } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardHeader,
  EmptyState,
  Icon,
  Input,
  Progress,
  SkeletonList,
  Tag,
} from "@xuewei/ui";
import { KeyRound, Search, UserPlus, Users } from "lucide-react";
import { type FormEvent, useEffect, useState } from "react";
import { toast } from "sonner";
import { relativeTime, secondsToMinutes } from "../lib/format";

/**
 * 用户页：搜索筛选 → 发号 → 表格（邮箱 / 状态 / 今日转写 / 最近活跃 / 操作）。
 * 契约里只有单条发号接口，没有批量导入，所以这里不做批量导入按钮。
 */
export function UsersPage() {
  const queryClient = useQueryClient();
  const [search, setSearch] = useState("");
  const [status, setStatus] = useState("");
  const [page, setPage] = useState(1);
  const [showCreate, setShowCreate] = useState(false);
  const [resetUser, setResetUser] = useState<Schemas["AdminUserListItem"] | null>(null);
  const [quotaUser, setQuotaUser] = useState<Schemas["AdminUserListItem"] | null>(null);

  const users = useQuery({
    queryKey: ["admin", "users", search, status, page],
    queryFn: () =>
      request("get", "/api/admin/users", {
        query: { search: search || undefined, status: status || undefined, page, page_size: 20 },
      }),
  });

  /** 禁用 / 启用账号。禁用会使旧令牌失效。 */
  const toggleStatus = useMutation({
    mutationFn: (params: { userId: string; nextStatus: string }) =>
      request("patch", "/api/admin/users/{user_id}", {
        path: { user_id: params.userId },
        body: { status: params.nextStatus },
      }),
    onSuccess: () => {
      toast.success("状态已更新");
      void queryClient.invalidateQueries({ queryKey: ["admin", "users"] });
    },
    onError: (error) => {
      toast.error(error instanceof ApiError ? error.message : "操作失败");
    },
  });

  return (
    <div className="flex flex-col gap-8">
      <header>
        <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">用户</h1>
        <p className="mt-1.5 text-[14px] text-pencil">
          邀请制，账号由管理员发放。共 {users.data?.meta.total ?? 0} 人
        </p>
      </header>

      <Card>
        <CardHeader
          extra={
            <div className="flex items-center gap-2">
              <Input
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value);
                  setPage(1);
                }}
                placeholder="搜索邮箱"
                icon={<Icon icon={Search} size="sm" />}
                className="w-[200px]"
              />
              <select
                value={status}
                onChange={(e) => {
                  setStatus(e.target.value);
                  setPage(1);
                }}
                className="h-9 rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink focus:border-pen focus:outline-none"
                aria-label="按状态筛选"
              >
                <option value="">全部状态</option>
                <option value="active">正常</option>
                <option value="disabled">已禁用</option>
              </select>
              <Button
                icon={<Icon icon={UserPlus} size="sm" />}
                onClick={() => setShowCreate((v) => !v)}
              >
                新建账号
              </Button>
            </div>
          }
        >
          用户列表
        </CardHeader>

        {showCreate ? <CreateUserForm onDone={() => setShowCreate(false)} /> : null}

        {users.isLoading ? (
          <div className="p-6">
            <SkeletonList rows={5} />
          </div>
        ) : users.data && users.data.items.length > 0 ? (
          <>
            <div className="overflow-x-auto">
              <table className="w-full border-collapse">
                <thead>
                  <tr className="border-b border-line bg-table-head">
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      邮箱
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      状态
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      今日转写
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      每日配额
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      最近活跃
                    </th>
                    <th className="px-6 py-3 text-right text-[12px] font-semibold whitespace-nowrap text-pencil">
                      操作
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {users.data.items.map((user) => (
                    <UserRow
                      key={user.id}
                      user={user}
                      onToggle={(nextStatus) =>
                        toggleStatus.mutate({ userId: user.id, nextStatus })
                      }
                      onResetPassword={() => setResetUser(user)}
                      onEditQuota={() => setQuotaUser(user)}
                      pending={toggleStatus.isPending}
                    />
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex items-center justify-between px-6 py-4 text-[13px] text-pencil">
              <span className="tabular-nums">
                第 {users.data.meta.page} 页 · 共 {users.data.meta.total} 人
              </span>
              <div className="flex gap-2">
                <Button
                  variant="secondary"
                  size="sm"
                  disabled={page <= 1}
                  onClick={() => setPage((p) => Math.max(1, p - 1))}
                >
                  上一页
                </Button>
                <Button
                  variant="secondary"
                  size="sm"
                  disabled={page * users.data.meta.page_size >= users.data.meta.total}
                  onClick={() => setPage((p) => p + 1)}
                >
                  下一页
                </Button>
              </div>
            </div>
          </>
        ) : (
          <EmptyState
            icon={<Icon icon={Users} size="lg" />}
            title="没有匹配的用户"
            description="换个搜索词或清空状态筛选。"
          />
        )}
      </Card>

      {resetUser ? (
        <ResetPasswordDialog user={resetUser} onClose={() => setResetUser(null)} />
      ) : null}
      {quotaUser ? <QuotaDialog user={quotaUser} onClose={() => setQuotaUser(null)} /> : null}
    </div>
  );
}

/**
 * 用户表格行。今日转写进度条按「已用秒数 ÷ 每日配额分钟」计算，超出配额转红笔。
 */
function UserRow({
  user,
  onToggle,
  onResetPassword,
  onEditQuota,
  pending,
}: {
  user: Schemas["AdminUserListItem"];
  onToggle: (nextStatus: string) => void;
  onResetPassword: () => void;
  onEditQuota: () => void;
  pending: boolean;
}) {
  const limit = user.daily_recording_minutes ?? 0;
  const used = secondsToMinutes(user.today_realtime_seconds);
  const ratio = limit > 0 ? used / limit : 0;
  const isActive = user.status === "active";

  return (
    <tr className="border-b border-line-soft transition-colors duration-(--dur-fast) ease-(--ease-in-out) last:border-b-0 hover:bg-row-hover">
      <td className="px-6 py-3.5 text-[14px] text-ink">
        <div>{user.email}</div>
        {user.display_name ? (
          <div className="text-[12px] text-pencil">{user.display_name}</div>
        ) : null}
      </td>
      <td className="px-6 py-3.5">
        <span className="inline-flex items-center gap-2 text-[14px] text-ink">
          <span
            className={`h-[7px] w-[7px] rounded-full ${isActive ? "bg-ok" : "bg-pencil"}`}
            aria-hidden="true"
          />
          {isActive ? "正常" : "已禁用"}
        </span>
      </td>
      <td className="px-6 py-3.5">
        <Progress
          value={ratio}
          label={`${user.email} 今日转写进度`}
          hint={limit > 0 ? `${used} / ${limit} 分钟` : `${used} 分钟`}
        />
      </td>
      <td className="px-6 py-3.5 text-[12px] leading-[1.7] text-pencil tabular-nums whitespace-nowrap">
        <div>转写 {formatQuota(user.daily_recording_minutes, "分钟")}</div>
        <div>推送 {formatQuota(user.daily_push_limit, "次")}</div>
      </td>
      <td className="px-6 py-3.5 text-[13px] text-pencil tabular-nums">
        {relativeTime(user.last_active_at)}
      </td>
      <td className="px-6 py-3.5 text-right">
        <div className="inline-flex items-center gap-2">
          {user.role === "admin" ? <Tag tone="info">管理员</Tag> : null}
          <Button variant="ghost" size="sm" aria-haspopup="dialog" onClick={onEditQuota}>
            调整配额
          </Button>
          {user.role === "student" ? (
            <Button variant="ghost" size="sm" onClick={onResetPassword}>
              重置密码
            </Button>
          ) : null}
          <Button
            variant="secondary"
            size="sm"
            disabled={pending}
            onClick={() => onToggle(isActive ? "disabled" : "active")}
          >
            {isActive ? "禁用" : "启用"}
          </Button>
        </div>
      </td>
    </tr>
  );
}

/**
 * 格式化用户行的配额。null 表示未单独设置，由后端使用系统默认值；
 * 数字 0 必须原样展示，不能与 null 合并成同一种文案。
 */
function formatQuota(value: number | null, unit: string): string {
  return value === null ? "跟随默认" : `${value} ${unit}`;
}

/**
 * 配额编辑对话框。留空表示跟随系统默认，而不是 0；
 * 0 是明确停用对应能力。保存后后端写审计日志，前端不伪造生效结果。
 */
function QuotaDialog({
  user,
  onClose,
}: {
  user: Schemas["AdminUserListItem"];
  onClose: () => void;
}) {
  const queryClient = useQueryClient();
  const [minutes, setMinutes] = useState(
    user.daily_recording_minutes === null ? "" : String(user.daily_recording_minutes),
  );
  const [pushLimit, setPushLimit] = useState(
    user.daily_push_limit === null ? "" : String(user.daily_push_limit),
  );
  const [error, setError] = useState<string | null>(null);

  const update = useMutation({
    mutationFn: (body: Schemas["AdminUserUpdate"]) =>
      request("patch", "/api/admin/users/{user_id}", {
        path: { user_id: user.id },
        body,
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["admin", "users"] });
      toast.success("配额已保存");
      onClose();
    },
    onError: (caught) => setError(caught instanceof ApiError ? caught.message : "保存失败"),
  });

  // Escape 关闭；请求进行中不允许误关。
  useEffect(() => {
    /** 响应 Escape 键并关闭对话框。 */
    function handleKeyDown(event: KeyboardEvent) {
      if (event.key === "Escape" && !update.isPending) onClose();
    }
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [onClose, update.isPending]);

  /** 校验整数范围后提交；空字符串转为 null，表示使用系统默认。 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const minuteValue = minutes.trim() === "" ? null : Number(minutes);
    const pushValue = pushLimit.trim() === "" ? null : Number(pushLimit);
    if (
      minuteValue !== null &&
      (!Number.isInteger(minuteValue) || minuteValue < 0 || minuteValue > 1440)
    ) {
      setError("每日转写分钟必须是 0–1440 的整数");
      return;
    }
    if (pushValue !== null && (!Number.isInteger(pushValue) || pushValue < 0 || pushValue > 20)) {
      setError("每日主动推送必须是 0–20 的整数");
      return;
    }
    setError(null);
    update.mutate({
      daily_recording_minutes: minuteValue,
      daily_push_limit: pushValue,
    });
  }

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-ink/30 px-4"
      role="dialog"
      aria-modal="true"
      aria-labelledby="quota-dialog-title"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget && !update.isPending) onClose();
      }}
    >
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-md rounded-card border border-line bg-surface p-6"
      >
        <h2 id="quota-dialog-title" className="text-[18px] font-bold text-ink">
          调整配额
        </h2>
        <p className="mt-2 text-[13px] leading-[1.65] text-pencil">
          {user.email}。留空表示跟随系统默认；转写填 0 表示禁用，推送填 0 表示不主动推送。
        </p>
        <div className="mt-4 grid grid-cols-2 gap-3">
          <label htmlFor="quota-minutes" className="flex flex-col gap-1.5">
            <span className="text-[12px] font-medium text-ink">每日转写分钟</span>
            <Input
              id="quota-minutes"
              type="number"
              min={0}
              max={1440}
              step={1}
              value={minutes}
              onChange={(event) => setMinutes(event.target.value)}
              placeholder="系统默认"
            />
          </label>
          <label htmlFor="quota-push" className="flex flex-col gap-1.5">
            <span className="text-[12px] font-medium text-ink">每日主动推送</span>
            <Input
              id="quota-push"
              type="number"
              min={0}
              max={20}
              step={1}
              value={pushLimit}
              onChange={(event) => setPushLimit(event.target.value)}
              placeholder="系统默认"
            />
          </label>
        </div>
        {error ? (
          <p role="alert" className="mt-3 text-[12px] text-redpen">
            {error}
          </p>
        ) : null}
        <div className="mt-5 flex justify-end gap-2">
          <Button type="button" variant="secondary" disabled={update.isPending} onClick={onClose}>
            取消
          </Button>
          <Button type="submit" disabled={update.isPending}>
            {update.isPending ? "保存中…" : "保存配额"}
          </Button>
        </div>
      </form>
    </div>
  );
}

/**
 * 重置学生密码对话框。成功后只提示一次，不展示、不复制、不记录新密码；
 * 后端会撤销该学生的全部登录会话，需要通过安全渠道把新密码告知本人。
 */
function ResetPasswordDialog({
  user,
  onClose,
}: {
  user: Schemas["AdminUserListItem"];
  onClose: () => void;
}) {
  const [password, setPassword] = useState("");
  const [confirmation, setConfirmation] = useState("");
  const [error, setError] = useState<string | null>(null);

  const reset = useMutation({
    mutationFn: () =>
      request("post", "/api/admin/users/{user_id}/reset-password", {
        path: { user_id: user.id },
        body: { new_password: password },
      }),
    onSuccess: () => {
      toast.success("密码已重置，该用户的其他登录已失效");
      onClose();
    },
    onError: (caught) => setError(caught instanceof ApiError ? caught.message : "重置失败"),
  });

  // Escape 关闭；请求进行中禁止关闭，避免管理员误以为操作未提交。
  useEffect(() => {
    /** 监听 Escape 键关闭对话框。 */
    function handleKeyDown(event: KeyboardEvent) {
      if (event.key === "Escape" && !reset.isPending) onClose();
    }
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [onClose, reset.isPending]);

  /** 提交前校验两次输入和密码强度，避免把可在浏览器拦截的请求发到后端。 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    if (password.length < 8 || !/[A-Za-z]/.test(password) || !/\d/.test(password)) {
      setError("新密码至少 8 位，并同时包含字母和数字");
      return;
    }
    if (password !== confirmation) {
      setError("两次输入的新密码不一致");
      return;
    }
    if (window.confirm(`确定重置 ${user.email} 的密码？该用户现有登录将全部失效。`)) {
      reset.mutate();
    }
  }

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-ink/30 px-4"
      role="dialog"
      aria-modal="true"
      aria-labelledby="reset-password-title"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget && !reset.isPending) onClose();
      }}
    >
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-md rounded-card border border-line bg-surface p-6"
      >
        <h2 id="reset-password-title" className="text-[18px] font-bold text-ink">
          重置学生密码
        </h2>
        <p className="mt-2 text-[13px] leading-[1.65] text-pencil">
          账号：{user.email}
          。重置后现有登录全部失效；请通过安全渠道告知本人，不要在公开群聊中发送密码。
        </p>
        <div className="mt-4 flex flex-col gap-3">
          <label htmlFor="reset-new-password" className="flex flex-col gap-1.5">
            <span className="text-[12px] font-medium text-ink">新密码</span>
            <Input
              id="reset-new-password"
              type="password"
              value={password}
              onChange={(event) => setPassword(event.target.value)}
              autoComplete="new-password"
              minLength={8}
              maxLength={128}
              required
              autoFocus
            />
          </label>
          <label htmlFor="reset-confirm-password" className="flex flex-col gap-1.5">
            <span className="text-[12px] font-medium text-ink">确认新密码</span>
            <Input
              id="reset-confirm-password"
              type="password"
              value={confirmation}
              onChange={(event) => setConfirmation(event.target.value)}
              autoComplete="new-password"
              minLength={8}
              maxLength={128}
              required
            />
          </label>
        </div>
        {error ? (
          <p role="alert" className="mt-3 text-[12px] text-redpen">
            {error}
          </p>
        ) : null}
        <div className="mt-5 flex justify-end gap-2">
          <Button type="button" variant="secondary" disabled={reset.isPending} onClick={onClose}>
            取消
          </Button>
          <Button
            type="submit"
            disabled={reset.isPending}
            icon={<Icon icon={KeyRound} size="sm" />}
          >
            {reset.isPending ? "重置中…" : "确认重置"}
          </Button>
        </div>
      </form>
    </div>
  );
}

/**
 * 发号表单。密码由管理员设置后通过安全渠道告知用户，页面不做明文回显。
 */
function CreateUserForm({ onDone }: { onDone: () => void }) {
  const queryClient = useQueryClient();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [dailyMinutes, setDailyMinutes] = useState("180");
  const [dailyPush, setDailyPush] = useState("3");

  const create = useMutation({
    mutationFn: () =>
      request("post", "/api/admin/users", {
        body: {
          email,
          password,
          display_name: displayName || null,
          role: "student",
          daily_recording_minutes: dailyMinutes === "" ? null : Number(dailyMinutes),
          daily_push_limit: dailyPush === "" ? null : Number(dailyPush),
        },
      }),
    onSuccess: () => {
      toast.success("账号已创建");
      void queryClient.invalidateQueries({ queryKey: ["admin", "users"] });
      onDone();
    },
    onError: (error) => {
      toast.error(error instanceof ApiError ? error.message : "创建失败");
    },
  });

  /**
   * 提交发号表单。
   */
  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    create.mutate();
  };

  return (
    <form
      onSubmit={handleSubmit}
      className="flex flex-wrap items-end gap-3 border-b border-line bg-paper px-6 py-4"
    >
      <label htmlFor="create-email" className="flex flex-col gap-1">
        <span className="text-[12px] text-pencil">邮箱</span>
        <Input
          id="create-email"
          type="email"
          value={email}
          onChange={(e) => setEmail(e.target.value)}
          placeholder="name@school.edu.cn"
          className="w-[200px]"
          required
        />
      </label>
      <label htmlFor="create-password" className="flex flex-col gap-1">
        <span className="text-[12px] text-pencil">初始密码</span>
        <Input
          id="create-password"
          type="password"
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          placeholder="至少 8 位含字母数字"
          className="w-[180px]"
          required
        />
      </label>
      <label htmlFor="create-display-name" className="flex flex-col gap-1">
        <span className="text-[12px] text-pencil">昵称</span>
        <Input
          id="create-display-name"
          value={displayName}
          onChange={(e) => setDisplayName(e.target.value)}
          placeholder="可选"
          className="w-[120px]"
        />
      </label>
      <label htmlFor="create-daily-minutes" className="flex flex-col gap-1">
        <span className="text-[12px] text-pencil">每日转写分钟</span>
        <Input
          id="create-daily-minutes"
          type="number"
          min={0}
          value={dailyMinutes}
          onChange={(e) => setDailyMinutes(e.target.value)}
          className="w-[100px] tabular-nums"
        />
      </label>
      <label htmlFor="create-daily-push" className="flex flex-col gap-1">
        <span className="text-[12px] text-pencil">每日推送上限</span>
        <Input
          id="create-daily-push"
          type="number"
          min={0}
          value={dailyPush}
          onChange={(e) => setDailyPush(e.target.value)}
          className="w-[100px] tabular-nums"
        />
      </label>
      <div className="flex gap-2">
        <Button type="submit" disabled={create.isPending}>
          {create.isPending ? "创建中…" : "创建"}
        </Button>
        <Button type="button" variant="secondary" onClick={onDone}>
          取消
        </Button>
      </div>
    </form>
  );
}
