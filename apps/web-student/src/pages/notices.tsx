import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardBody,
  CardHeader,
  Checkbox,
  EmptyState,
  Icon,
  SkeletonList,
  Stagger,
  StaggerItem,
  Tag,
} from "@xuewei/ui";
import {
  Bell,
  Check,
  CheckCheck,
  EyeOff,
  LoaderCircle,
  Mail,
  Plus,
  Quote,
  ThumbsDown,
  ThumbsUp,
} from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";
import { NoticeComposer } from "../components/notice-composer";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import { formatDateTime } from "../lib/format";

/** 通知解析状态到标签的映射 */
const NOTICE_STATUS: Record<string, { label: string; tone: "info" | "warn" | "danger" | "muted" }> =
  {
    needs_confirmation: { label: "待确认", tone: "warn" },
    needs_manual: { label: "需手动填写", tone: "danger" },
    partially_confirmed: { label: "部分确认", tone: "info" },
    confirmed: { label: "已确认", tone: "muted" },
  };

/**
 * 通知页。展示通知解析结果与主动提醒记录。
 * 支持粘贴/截图录入、勾选候选事项并确认写入正式待办；未确认的解析结果不会进入时间轴。
 */
export function NoticesPage() {
  const [composerOpen, setComposerOpen] = useState(false);
  const notices = useQuery({
    queryKey: ["notices", "all"],
    queryFn: () => request("get", "/api/v1/notices", { query: { status: "all", limit: 50 } }),
  });

  const notifications = useQuery({
    queryKey: ["notifications"],
    queryFn: () => request("get", "/api/v1/notifications", { query: { limit: 50 } }),
  });
  const queryClient = useQueryClient();
  const unreadCount = notifications.data?.filter((item) => !item.read_at).length ?? 0;

  const markAllRead = useMutation({
    // 后端尚未声明响应模型，这里只信任页面需要的计数字段。
    mutationFn: async () => {
      const result = await request("post", "/api/v1/notifications/read-batch", {
        body: { all: true },
      });
      return result as { updated_count: number };
    },
    onMutate: async () => {
      await queryClient.cancelQueries({ queryKey: ["notifications"] });
      const previous = queryClient.getQueryData<Schemas["NotificationOut"][]>(["notifications"]);
      const readAt = new Date().toISOString();
      queryClient.setQueryData<Schemas["NotificationOut"][]>(["notifications"], (items) =>
        items?.map((item) => (item.read_at ? item : { ...item, read_at: readAt })),
      );
      return { previous };
    },
    onError: (caught, _variables, context) => {
      if (context) queryClient.setQueryData(["notifications"], context.previous);
      toast.error(friendlyErrorMessage(caught, "全部已读失败，请稍后重试"));
    },
    onSuccess: async (result) => {
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["notifications"] }),
        queryClient.invalidateQueries({ queryKey: ["today"] }),
      ]);
      toast.success(
        result.updated_count > 0 ? `已将 ${result.updated_count} 条提醒标为已读` : "没有未读提醒",
      );
    },
  });

  return (
    <div className="flex flex-col gap-8">
      <header className="flex items-end justify-between gap-4">
        <div>
          <p className="mb-1 text-[13px] text-pencil">通知解析与主动提醒</p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">通知</h1>
        </div>
        <Button
          size="sm"
          variant={composerOpen ? "secondary" : "primary"}
          onClick={() => setComposerOpen((open) => !open)}
          icon={<Icon icon={Plus} size="sm" />}
          aria-expanded={composerOpen}
        >
          录入通知
        </Button>
      </header>

      {composerOpen ? <NoticeComposer onClose={() => setComposerOpen(false)} /> : null}

      <section>
        <h2 className="mb-3 text-[13px] font-semibold text-pencil">通知解析</h2>
        {notices.isLoading ? (
          <SkeletonList rows={3} />
        ) : notices.isError ? (
          <PageState
            kind="network"
            embedded
            title="通知暂时没有加载出来"
            description={friendlyErrorMessage(notices.error)}
            onRetry={() => void notices.refetch()}
            diagnostic={notices.error}
          />
        ) : notices.data && notices.data.length > 0 ? (
          <Stagger className="flex flex-col gap-3">
            {notices.data.map((notice) => (
              <StaggerItem key={notice.id}>
                <NoticeCard notice={notice} />
              </StaggerItem>
            ))}
          </Stagger>
        ) : (
          <Card>
            <EmptyState
              icon={<Icon icon={Mail} size="lg" />}
              title="还没有解析过通知"
              description="粘贴群通知或上传截图，AI 提取事项与原文依据，你确认后才会写入待办。"
              action={
                <Button size="sm" onClick={() => setComposerOpen(true)}>
                  录入第一条通知
                </Button>
              }
            />
          </Card>
        )}
      </section>

      <section>
        <div className="mb-3 flex items-center justify-between gap-3">
          <h2 className="text-[13px] font-semibold text-pencil">
            学委提醒{unreadCount > 0 ? ` · ${unreadCount} 条未读` : ""}
          </h2>
          {unreadCount > 0 ? (
            <button
              type="button"
              disabled={markAllRead.isPending}
              onClick={() => markAllRead.mutate()}
              className="pressable inline-flex h-8 items-center gap-1.5 rounded-btn px-2 text-[12px] font-medium text-pen hover:bg-pen-soft disabled:opacity-45"
            >
              <Icon icon={CheckCheck} size="sm" />
              {markAllRead.isPending ? "处理中…" : "全部已读"}
            </button>
          ) : null}
        </div>
        {notifications.isLoading ? (
          <SkeletonList rows={3} />
        ) : notifications.data && notifications.data.length > 0 ? (
          <Stagger className="flex flex-col gap-3">
            {notifications.data.map((notification) => (
              <StaggerItem key={notification.id}>
                <NotificationItem notification={notification} />
              </StaggerItem>
            ))}
          </Stagger>
        ) : (
          <Card>
            <EmptyState
              icon={<Icon icon={Bell} size="lg" />}
              title="没有提醒记录"
              description="每天最多 3 条主动推送，低优先级只进今日流。"
            />
          </Card>
        )}
      </section>
    </div>
  );
}

/**
 * 通知解析卡：来源 → 候选事项 → 原文依据 → 确认写入。
 * 原文没写的时间显示「未提及」，不替模型补内容；已写入事项不能重复提交。
 */
function NoticeCard({ notice }: { notice: Schemas["NoticeOut"] }) {
  const queryClient = useQueryClient();
  const status = NOTICE_STATUS[notice.status] ?? { label: notice.status, tone: "muted" as const };
  const items = notice.items ?? [];
  const unconfirmedItems = items.filter((item) => !item.confirmed);
  const [selectedIds, setSelectedIds] = useState<Set<string>>(
    () => new Set(unconfirmedItems.filter((item) => item.selected).map((item) => item.id)),
  );
  const [feedback, setFeedback] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  const confirm = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/notices/{notice_id}/confirm", {
        path: { notice_id: notice.id },
        body: { item_ids: [...selectedIds] },
      }),
    onSuccess: async (result) => {
      setFeedback(
        `已写入 ${result.created_count} 条待办${
          result.skipped_count > 0 ? `，跳过 ${result.skipped_count} 条重复事项` : ""
        }`,
      );
      setActionError(null);
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["notices"] }),
        queryClient.invalidateQueries({ queryKey: ["today"] }),
        queryClient.invalidateQueries({ queryKey: ["notifications"] }),
      ]);
    },
    onError: (error) =>
      setActionError(error instanceof Error ? error.message : "确认失败，请稍后重试"),
  });

  /** 勾选或取消一条候选事项 */
  function toggleItem(id: string, checked: boolean) {
    setSelectedIds((previous) => {
      const next = new Set(previous);
      if (checked) next.add(id);
      else next.delete(id);
      return next;
    });
    setFeedback(null);
    setActionError(null);
  }

  return (
    <Card lift>
      <CardHeader
        icon={<Icon icon={Mail} size="sm" />}
        extra={<Tag tone={status.tone}>{status.label}</Tag>}
      >
        {notice.source_label ?? notice.source_type}
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        {items.length > 0 ? (
          <div className="flex flex-col gap-3">
            <Link
              to="/notices/$noticeId"
              params={{ noticeId: notice.id }}
              className="self-start text-[12px] font-medium text-pen hover:underline"
            >
              打开详情逐项核对与修改
            </Link>
            {items.map((item) => {
              const checked = item.confirmed || selectedIds.has(item.id);
              return (
                <div key={item.id} className="flex items-start gap-3">
                  <Checkbox
                    checked={checked}
                    onChange={(next) => toggleItem(item.id, next)}
                    disabled={item.confirmed || confirm.isPending}
                    label={`选择待办：${item.title}`}
                    className="mt-0.5"
                  />
                  <div className="min-w-0 flex-1">
                    <div className="mb-0.5 flex flex-wrap items-center gap-2">
                      <span className="text-[14px] font-medium text-ink">{item.title}</span>
                      {item.confirmed ? <Tag tone="muted">已写入</Tag> : null}
                    </div>
                    <span className="text-[13px] text-pencil">
                      {item.due_text ??
                        (item.due_at ? formatDateTime(item.due_at) : "未提及截止时间")}
                    </span>
                    {item.details ? (
                      <p className="mt-1 text-[12px] leading-[1.6] text-pencil">{item.details}</p>
                    ) : null}
                    {item.evidence ? (
                      <p className="mt-1.5 flex gap-1.5 rounded-[0_4px_4px_0] border-l-2 border-l-amber bg-paper px-2.5 py-2 text-[12px] leading-[1.6] text-pencil">
                        <Icon icon={Quote} size="sm" />
                        {item.evidence}
                      </p>
                    ) : null}
                  </div>
                </div>
              );
            })}
          </div>
        ) : (
          <p className="text-[13px] text-pencil">没有解析出明确任务。</p>
        )}

        {notice.raw_text ? (
          <details className="text-[13px] text-pencil">
            <summary className="cursor-pointer hover:text-ink">查看原文</summary>
            <p className="mt-2 whitespace-pre-wrap leading-[1.6]">{notice.raw_text}</p>
          </details>
        ) : null}

        {notice.parse_error ? (
          <p className="text-[12px] text-redpen">{notice.parse_error}</p>
        ) : null}

        {unconfirmedItems.length > 0 ? (
          <div className="flex flex-wrap items-center justify-between gap-3 border-t border-line-soft pt-3">
            <p className="text-[12px] text-pencil">
              已选 {selectedIds.size} 项，确认后才会进入「今日」待办
            </p>
            <Button
              size="sm"
              onClick={() => confirm.mutate()}
              disabled={selectedIds.size === 0 || confirm.isPending}
              icon={
                <Icon
                  icon={confirm.isPending ? LoaderCircle : CheckCheck}
                  size="sm"
                  className={confirm.isPending ? "animate-spin" : undefined}
                />
              }
            >
              {confirm.isPending ? "写入中…" : "确认写入选中待办"}
            </Button>
          </div>
        ) : null}

        {feedback ? <p className="text-[12px] text-ok">{feedback}</p> : null}
        {actionError ? (
          <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
            {actionError}
          </p>
        ) : null}
      </CardBody>
    </Card>
  );
}

/**
 * 主动提醒记录。采纳与否是北极星指标的分子，这里如实展示状态。
 */
function NotificationItem({ notification }: { notification: Schemas["NotificationOut"] }) {
  const queryClient = useQueryClient();
  const [error, setError] = useState<string | null>(null);
  const isActioned = notification.actioned_at !== null;
  const isDismissed = notification.dismissed_at !== null;
  const isUnread = notification.read_at === null;

  /** 提醒操作统一走真实接口，并在成功后刷新通知与今日流 */
  const action = useMutation({
    mutationFn: async (kind: "read" | "action" | "dismiss" | "useful" | "useless") => {
      const path =
        kind === "useful" || kind === "useless"
          ? `/api/v1/notifications/{notification_id}/feedback`
          : `/api/v1/notifications/{notification_id}/${kind}`;
      return request(
        "post",
        path as "/api/v1/notifications/{notification_id}/read",
        {
          path: { notification_id: notification.id },
          ...(kind === "useful" || kind === "useless" ? { body: { feedback: kind } } : {}),
        } as never,
      );
    },
    onSuccess: async () => {
      setError(null);
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["notifications"] }),
        queryClient.invalidateQueries({ queryKey: ["today"] }),
      ]);
    },
    onError: (caught) => setError(caught instanceof Error ? caught.message : "操作失败"),
  });

  return (
    <Card className={`flex items-start gap-3 px-4 py-3.5 ${isDismissed ? "opacity-65" : ""}`}>
      <span
        className={`mt-1 h-2 w-2 shrink-0 rounded-full ${
          isActioned ? "bg-ok" : isUnread ? "bg-pen" : "bg-line-strong"
        }`}
        aria-hidden="true"
      />
      <div className="min-w-0 flex-1">
        <div className="mb-0.5 flex flex-wrap items-center gap-2">
          <span className="text-[15px] font-semibold text-ink">{notification.title}</span>
          {isUnread ? <Tag tone="info">未读</Tag> : null}
          {isActioned ? <Tag tone="info">已采纳</Tag> : null}
          {isDismissed ? <Tag tone="muted">已忽略</Tag> : null}
          {notification.feedback === "useful" ? <Tag tone="info">有用</Tag> : null}
          {notification.feedback === "useless" ? <Tag tone="danger">没用</Tag> : null}
        </div>
        <p className="text-[14px] leading-[1.55] text-ink">{notification.body}</p>
        <p className="mt-1 text-[12px] text-pencil tabular-nums">
          {formatDateTime(notification.created_at)} ·{" "}
          {notification.channel === "push" ? "推送" : "应用内"}
        </p>

        {!isDismissed ? (
          <div className="mt-3 flex flex-wrap items-center gap-1 border-t border-line-soft pt-2.5">
            {isUnread ? (
              <NotificationButton
                label="标为已读"
                icon={Check}
                disabled={action.isPending}
                onClick={() => action.mutate("read")}
              />
            ) : null}
            {!isActioned ? (
              <NotificationButton
                label="我处理了"
                icon={CheckCheck}
                disabled={action.isPending}
                onClick={() => action.mutate("action")}
              />
            ) : null}
            <NotificationButton
              label="忽略"
              icon={EyeOff}
              disabled={action.isPending}
              onClick={() => action.mutate("dismiss")}
            />
            <span className="mx-1 h-4 w-px bg-line" aria-hidden="true" />
            <NotificationButton
              label="有用"
              icon={ThumbsUp}
              active={notification.feedback === "useful"}
              disabled={action.isPending}
              onClick={() => action.mutate("useful")}
            />
            <NotificationButton
              label="没用"
              icon={ThumbsDown}
              active={notification.feedback === "useless"}
              disabled={action.isPending}
              onClick={() => action.mutate("useless")}
            />
          </div>
        ) : null}
        {error ? (
          <p role="alert" className="mt-2 text-[12px] text-redpen">
            {error}
          </p>
        ) : null}
      </div>
    </Card>
  );
}

/** 提醒卡片上的轻量文字操作按钮，移动端保留足够高度 */
function NotificationButton({
  label,
  icon,
  onClick,
  disabled,
  active = false,
}: {
  label: string;
  icon: typeof Check;
  onClick: () => void;
  disabled?: boolean;
  active?: boolean;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      aria-pressed={active}
      className={`pressable inline-flex min-h-8 items-center gap-1 rounded-btn px-2 text-[12px] transition-colors disabled:opacity-45 ${
        active ? "bg-pen-soft text-pen" : "text-pencil hover:bg-row-hover hover:text-ink"
      }`}
    >
      <Icon icon={icon} size="sm" />
      {label}
    </button>
  );
}
