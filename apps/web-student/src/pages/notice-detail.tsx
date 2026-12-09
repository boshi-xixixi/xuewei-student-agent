import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useParams } from "@tanstack/react-router";
import { ApiError, request, type Schemas } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardBody,
  CardHeader,
  Checkbox,
  Icon,
  Input,
  SkeletonList,
  Tag,
} from "@xuewei/ui";
import { ArrowLeft, CheckCheck, LoaderCircle, Quote, Save } from "lucide-react";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import { formatDateTime } from "../lib/format";

/**
 * 通知详情：逐项核对候选事项。
 * 支持修改标题、截止原文和选中状态；每项单独保存，确认后才写入正式待办。
 */
export function NoticeDetailPage() {
  const { noticeId } = useParams({ from: "/app/notices/$noticeId" });
  const notice = useQuery({
    queryKey: ["notices", noticeId],
    queryFn: () =>
      request("get", "/api/v1/notices/{notice_id}", {
        path: { notice_id: noticeId },
      }),
  });

  if (notice.isLoading) return <SkeletonList rows={5} />;
  if (notice.isError || !notice.data) {
    const status = notice.error instanceof ApiError ? notice.error.status : undefined;
    const missing = status === 404 || status === 422 || !notice.data;
    return (
      <PageState
        kind={missing ? "missing" : "network"}
        embedded
        title={missing ? "找不到这份通知" : "通知暂时没有打开"}
        description={
          missing
            ? "链接可能不完整，或通知已删除、移动，也可能不属于当前账号。请返回通知列表重新选择。"
            : friendlyErrorMessage(notice.error)
        }
        backTo="/notices"
        backLabel="返回通知列表"
        onRetry={!missing ? () => void notice.refetch() : undefined}
        diagnostic={notice.error}
      />
    );
  }

  return (
    <div className="flex flex-col gap-6">
      <Link
        to="/notices"
        className="inline-flex items-center gap-1.5 self-start text-[13px] text-pencil hover:text-ink"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回通知列表
      </Link>
      <header>
        <p className="mb-1 text-[13px] text-pencil">
          {notice.data.source_label ?? notice.data.source_type}
        </p>
        <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">通知解析核对</h1>
      </header>

      {notice.data.raw_text ? (
        <Card>
          <CardHeader icon={<Icon icon={Quote} size="sm" />}>通知原文</CardHeader>
          <CardBody>
            <p className="whitespace-pre-wrap text-[13px] leading-[1.75] text-pencil">
              {notice.data.raw_text}
            </p>
          </CardBody>
        </Card>
      ) : null}

      <div className="flex flex-col gap-4">
        {(notice.data.items ?? []).map((item) => (
          <NoticeItemEditor key={item.id} notice={notice.data} item={item} />
        ))}
      </div>
    </div>
  );
}

/**
 * 单条候选事项的本地编辑状态。
 * 已确认事项只读，避免修改已经写入时间轴的历史依据。
 */
function NoticeItemEditor({
  notice,
  item,
}: {
  notice: Schemas["NoticeOut"];
  item: Schemas["NoticeItemOut"];
}) {
  const queryClient = useQueryClient();
  const [title, setTitle] = useState(item.title);
  const [dueText, setDueText] = useState(item.due_text ?? "");
  const [selected, setSelected] = useState(item.selected);
  const [feedback, setFeedback] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    setTitle(item.title);
    setDueText(item.due_text ?? "");
    setSelected(item.selected);
  }, [item.title, item.due_text, item.selected]);

  const update = useMutation({
    mutationFn: () =>
      request("patch", "/api/v1/notices/{notice_id}/items/{item_id}", {
        path: { notice_id: notice.id, item_id: item.id },
        body: {
          title: title.trim(),
          due_text: dueText.trim() || null,
          selected,
        },
      }),
    onSuccess: async () => {
      setFeedback("已保存");
      setError(null);
      await queryClient.invalidateQueries({ queryKey: ["notices"] });
    },
    onError: (caught) => setError(caught instanceof Error ? caught.message : "保存失败"),
  });

  const confirm = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/notices/{notice_id}/confirm", {
        path: { notice_id: notice.id },
        body: { item_ids: [item.id] },
      }),
    onSuccess: async (result) => {
      setFeedback(
        `已写入 ${result.created_count} 条待办${result.skipped_count ? `，跳过 ${result.skipped_count} 条重复` : ""}`,
      );
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["notices"] }),
        queryClient.invalidateQueries({ queryKey: ["today"] }),
        queryClient.invalidateQueries({ queryKey: ["ddls"] }),
      ]);
      toast.success("已确认写入待办");
    },
    onError: (caught) => setError(caught instanceof Error ? caught.message : "确认失败"),
  });

  return (
    <Card>
      <CardBody className="flex flex-col gap-3">
        <div className="flex items-start gap-3">
          <Checkbox
            checked={selected}
            onChange={setSelected}
            disabled={item.confirmed || update.isPending}
            label={`选择事项 ${item.title}`}
            className="mt-2"
          />
          <div className="min-w-0 flex-1">
            {item.confirmed ? <Tag tone="muted">已写入待办</Tag> : null}
            <label
              htmlFor={`notice-title-${item.id}`}
              className="mt-1 flex flex-col gap-1 text-[11px] text-pencil"
            >
              事项标题
              <Input
                id={`notice-title-${item.id}`}
                value={title}
                onChange={(event) => {
                  setTitle(event.target.value);
                  setFeedback(null);
                }}
                maxLength={300}
                disabled={item.confirmed}
              />
            </label>
          </div>
        </div>

        <label
          htmlFor={`notice-due-${item.id}`}
          className="flex flex-col gap-1 text-[11px] text-pencil"
        >
          截止时间原文
          <Input
            id={`notice-due-${item.id}`}
            value={dueText}
            onChange={(event) => {
              setDueText(event.target.value);
              setFeedback(null);
            }}
            maxLength={200}
            disabled={item.confirmed}
            placeholder="例如：周五 18:00；原文没写就留空"
          />
        </label>

        {item.evidence ? (
          <p className="flex gap-1.5 rounded-[0_4px_4px_0] border-l-2 border-l-amber bg-paper px-3 py-2 text-[12px] leading-[1.7] text-pencil">
            <Icon icon={Quote} size="sm" />
            <span>{item.evidence}</span>
          </p>
        ) : (
          <p className="text-[12px] text-redpen">缺少原文依据，确认写入前需补全证据。</p>
        )}

        {error ? (
          <p role="alert" className="text-[12px] text-redpen">
            {error}
          </p>
        ) : null}
        {feedback ? (
          <p role="status" className="text-[12px] text-ok">
            {feedback}
          </p>
        ) : null}

        {!item.confirmed ? (
          <div className="flex flex-wrap items-center justify-between gap-2 border-t border-line-soft pt-3">
            <span className="text-[11px] text-pencil">
              通知时间：{formatDateTime(notice.created_at)}
            </span>
            <div className="flex gap-2">
              <Button
                size="sm"
                variant="secondary"
                disabled={update.isPending || !title.trim()}
                onClick={() => update.mutate()}
                icon={
                  <Icon
                    icon={update.isPending ? LoaderCircle : Save}
                    size="sm"
                    className={update.isPending ? "animate-spin" : undefined}
                  />
                }
              >
                保存修改
              </Button>
              <Button
                size="sm"
                disabled={confirm.isPending || !title.trim()}
                onClick={() => confirm.mutate()}
                icon={
                  <Icon
                    icon={confirm.isPending ? LoaderCircle : CheckCheck}
                    size="sm"
                    className={confirm.isPending ? "animate-spin" : undefined}
                  />
                }
              >
                确认写入
              </Button>
            </div>
          </div>
        ) : null}
      </CardBody>
    </Card>
  );
}
