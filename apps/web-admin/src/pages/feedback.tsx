import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, request, type Schemas } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardBody,
  EmptyState,
  Icon,
  SkeletonList,
  Stagger,
  StaggerItem,
  Tag,
} from "@xuewei/ui";
import { MessageSquare } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";
import { formatDateTime } from "../lib/format";

/** 反馈状态到标签的映射，契约未约束枚举，未知值原样展示 */
const STATUS_MAP: Record<string, { label: string; tone: "danger" | "info" | "muted" }> = {
  open: { label: "未处理", tone: "danger" },
  pending: { label: "未处理", tone: "danger" },
  processing: { label: "处理中", tone: "info" },
  resolved: { label: "已处理", tone: "muted" },
  closed: { label: "已关闭", tone: "muted" },
};

/**
 * 反馈页。卡片流，每条带状态标签，可标记处理并留备注。
 */
export function FeedbackPage() {
  const [status, setStatus] = useState("");
  const [page, setPage] = useState(1);

  const feedback = useQuery({
    queryKey: ["admin", "feedback", status, page],
    queryFn: () =>
      request("get", "/api/admin/feedback", {
        query: { status: status || undefined, page, page_size: 20 },
      }),
  });

  return (
    <div className="flex flex-col gap-8">
      <header className="flex items-end justify-between">
        <div>
          <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">反馈</h1>
          <p className="mt-1.5 text-[14px] text-pencil">共 {feedback.data?.meta.total ?? 0} 条</p>
        </div>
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
          <option value="open">未处理</option>
          <option value="processing">处理中</option>
          <option value="resolved">已处理</option>
          <option value="closed">已关闭</option>
        </select>
      </header>

      {feedback.isLoading ? (
        <SkeletonList rows={4} />
      ) : feedback.data && feedback.data.items.length > 0 ? (
        <>
          <Stagger className="flex flex-col gap-4">
            {feedback.data.items.map((item) => (
              <StaggerItem key={item.id}>
                <FeedbackCard item={item} />
              </StaggerItem>
            ))}
          </Stagger>

          <div className="flex items-center justify-between text-[13px] text-pencil">
            <span className="tabular-nums">
              第 {feedback.data.meta.page} 页 · 共 {feedback.data.meta.total} 条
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
                disabled={page * feedback.data.meta.page_size >= feedback.data.meta.total}
                onClick={() => setPage((p) => p + 1)}
              >
                下一页
              </Button>
            </div>
          </div>
        </>
      ) : (
        <Card>
          <EmptyState
            icon={<Icon icon={MessageSquare} size="lg" />}
            title="没有反馈"
            description="用户在移动端提交的问题会出现在这里。"
          />
        </Card>
      )}
    </div>
  );
}

/**
 * 单条反馈。可切换为处理中、已处理或已关闭，并同步保存管理员备注；
 * 备注只给管理员看，不回传给用户。
 */
function FeedbackCard({ item }: { item: Schemas["FeedbackOut"] }) {
  const queryClient = useQueryClient();
  const [note, setNote] = useState(item.admin_note ?? "");
  const status = STATUS_MAP[item.status] ?? { label: item.status, tone: "muted" as const };

  const update = useMutation({
    mutationFn: (nextStatus: "processing" | "resolved" | "closed") =>
      request("patch", "/api/admin/feedback/{feedback_id}", {
        path: { feedback_id: item.id },
        body: { status: nextStatus, admin_note: note || null },
      }),
    onSuccess: () => {
      toast.success("反馈已更新");
      void queryClient.invalidateQueries({ queryKey: ["admin", "feedback"] });
    },
    onError: (error) => {
      toast.error(error instanceof ApiError ? error.message : "更新失败");
    },
  });

  /** 提交真实状态变更；三个操作都携带当前备注，避免切换状态时丢失处理记录。 */
  function handleStatusChange(nextStatus: "processing" | "resolved" | "closed") {
    update.mutate(nextStatus);
  }

  return (
    <Card>
      <CardBody className="flex flex-col gap-3">
        <div className="flex items-center justify-between gap-3">
          <span className="text-[12px] text-pencil tabular-nums">
            {formatDateTime(item.created_at)}
            {item.page ? ` · ${item.page}` : ""}
            {item.contact ? ` · ${item.contact}` : ""}
          </span>
          <Tag tone={status.tone}>{status.label}</Tag>
        </div>

        <p className="text-[14px] leading-[1.6] text-ink">{item.content}</p>

        <div className="flex flex-wrap items-center gap-2">
          <input
            value={note}
            onChange={(e) => setNote(e.target.value)}
            placeholder="处理备注（仅管理员可见）"
            className="h-9 min-w-[200px] flex-1 rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink placeholder:text-pencil focus:border-pen focus:outline-none"
            aria-label={`${item.content} 的处理备注`}
          />
          <div className="flex flex-wrap gap-2">
            <Button
              variant="secondary"
              size="md"
              disabled={update.isPending}
              onClick={() => handleStatusChange("processing")}
            >
              处理中
            </Button>
            <Button
              variant="secondary"
              size="md"
              disabled={update.isPending}
              onClick={() => handleStatusChange("resolved")}
            >
              标记已处理
            </Button>
            <Button
              variant="ghost"
              size="md"
              disabled={update.isPending}
              onClick={() => handleStatusChange("closed")}
            >
              关闭
            </Button>
          </div>
        </div>
      </CardBody>
    </Card>
  );
}
