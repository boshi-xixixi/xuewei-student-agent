import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useParams } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import { Button, Card, CardBody, CardHeader, Checkbox, Icon, SkeletonList, Tag } from "@xuewei/ui";
import { ArrowLeft, CheckCheck, FileText, LoaderCircle, RotateCcw, Sparkles } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { PageState } from "../components/page-state";
import { ensureAiConsent, isAiConsentRequired } from "../lib/ai-consent";
import { formatDuration, formatOffset } from "../lib/format";

/**
 * 纪要详情：录音信息 → 纪要 → 转写分段。
 * 纪要里的重点内容用荧光笔高亮，这是产品里荧光笔的第二个合法用途。
 */
export function MinuteDetailPage() {
  const { recordingId } = useParams({ from: "/app/minutes/$recordingId" });
  const recording = useQuery({
    queryKey: ["recordings", recordingId],
    queryFn: () =>
      request("get", "/api/v1/recordings/{recording_id}", {
        path: { recording_id: recordingId },
      }),
    // 课后 ASR 由后台任务推进；排队或识别中每 4 秒同步一次，失败/完成后停止。
    refetchInterval: (query) =>
      query.state.data?.asr_status === "queued" || query.state.data?.asr_status === "transcribing"
        ? 4000
        : false,
  });

  const minute = useQuery({
    queryKey: ["recordings", recordingId, "minute"],
    queryFn: () =>
      request("get", "/api/v1/recordings/{recording_id}/minute", {
        path: { recording_id: recordingId },
      }),
    // 纪要生成是异步任务：处于 generating 时每 4 秒查看一次，完成或失败后停止轮询。
    refetchInterval: (query) => (query.state.data?.status === "generating" ? 4000 : false),
  });

  const transcript = useQuery({
    queryKey: ["recordings", recordingId, "transcript"],
    queryFn: () =>
      request("get", "/api/v1/recordings/{recording_id}/transcript", {
        path: { recording_id: recordingId },
      }),
    // 录音状态变为 completed 后重新拉取字幕，避免任务结束但页面仍显示“暂无内容”。
    enabled:
      recording.data?.asr_status !== "queued" && recording.data?.asr_status !== "transcribing",
  });

  /** 录音从识别中变为完成时重新拉取字幕；用 ref 记录上一次状态，避免重复请求。 */
  const asrStatus = recording.data?.asr_status;
  const previousAsrStatus = useRef(asrStatus);
  useEffect(() => {
    if (previousAsrStatus.current !== asrStatus && asrStatus === "completed") {
      void transcript.refetch();
    }
    previousAsrStatus.current = asrStatus;
  }, [asrStatus, transcript.refetch]);

  if (recording.isLoading) return <SkeletonList rows={5} />;

  if (recording.isError || !recording.data) {
    return (
      <PageState
        kind="missing"
        embedded
        backTo="/minutes"
        backLabel="返回纪要列表"
        description="链接可能不完整，或录音已删除、移动，也可能不属于当前账号。请返回纪要列表重新选择。"
        diagnostic={recording.error}
      />
    );
  }

  return (
    <div className="flex flex-col gap-6">
      <Link
        to="/minutes"
        className="inline-flex items-center gap-1.5 self-start text-[13px] text-pencil hover:text-ink"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回纪要列表
      </Link>

      <header>
        <p className="mb-1 text-[13px] text-pencil">
          时长 {formatDuration(recording.data.duration_sec)} · 转写{" "}
          {asrStatusLabel(recording.data.asr_status)}
        </p>
        <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">课堂纪要</h1>
      </header>

      <TranscriptionSection
        recording={recording.data}
        hasTranscript={(transcript.data?.length ?? 0) > 0}
        onChanged={async () => {
          await recording.refetch();
          await transcript.refetch();
        }}
      />

      <MinuteSection
        recordingId={recordingId}
        minute={minute.data}
        isLoading={minute.isLoading}
        isError={minute.isError}
      />

      <Card>
        <CardHeader icon={<Icon icon={FileText} size="sm" />}>转写分段</CardHeader>
        <CardBody className="flex flex-col gap-3">
          {transcript.isLoading ? (
            <SkeletonList rows={4} />
          ) : transcript.data && transcript.data.length > 0 ? (
            transcript.data.map((segment) => (
              <div key={segment.id} className="caption-enter flex gap-3">
                <span className="w-12 shrink-0 pt-1 text-right text-[11px] text-pencil tabular-nums">
                  {formatOffset(segment.start_ms)}
                </span>
                <p className="flex-1 rounded-card border border-line border-l-[3px] border-l-amber bg-surface px-3.5 py-2.5 text-[14px] leading-[1.6] text-ink">
                  {segment.text}
                </p>
              </div>
            ))
          ) : (
            <p className="text-[13px] text-pencil">暂无转写内容。</p>
          )}
        </CardBody>
      </Card>
    </div>
  );
}

/** 把后端 ASR 状态转成学生可读文案；未知状态保留原文，避免掩盖新状态。 */
function asrStatusLabel(status: string): string {
  const labels: Record<string, string> = {
    pending: "尚未转写",
    queued: "排队中",
    transcribing: "识别中",
    completed: "已完成",
    failed: "失败",
    audio_only: "仅录音",
  };
  return labels[status] ?? status;
}

/**
 * 课后转写操作区。只有音频已合并上传时才允许提交；进行中只展示进度，不重复建任务。
 * onChanged 在提交后立即刷新录音与字幕，后续状态由录音查询的轮询继续同步。
 */
function TranscriptionSection({
  recording,
  hasTranscript,
  onChanged,
}: {
  recording: Schemas["RecordingOut"];
  /** 已有字幕时，completed 状态可折叠操作卡；空字幕仍保留重新识别入口。 */
  hasTranscript: boolean;
  onChanged: () => Promise<void>;
}) {
  const [error, setError] = useState<string | null>(null);
  const running = recording.asr_status === "queued" || recording.asr_status === "transcribing";
  const completed = recording.asr_status === "completed";

  const transcribe = useMutation({
    mutationFn: async (force: boolean) => {
      try {
        return await request("post", "/api/v1/recordings/{recording_id}/transcribe", {
          path: { recording_id: recording.id },
          query: force ? { force: true } : undefined,
        });
      } catch (error) {
        if (!isAiConsentRequired(error)) throw error;
        if (!(await ensureAiConsent(recording.id))) {
          throw new Error("未同意 AI 处理，仍可保留录音和手动编辑的文字");
        }
        return request("post", "/api/v1/recordings/{recording_id}/transcribe", {
          path: { recording_id: recording.id },
          query: force ? { force: true } : undefined,
        });
      }
    },
    onSuccess: async (result) => {
      setError(null);
      await onChanged();
      if (result.status === "not_queued") setError(result.message);
    },
    onError: (caught) =>
      setError(caught instanceof Error ? caught.message : "转写任务提交失败，请稍后重试"),
  });

  // 已完成且有字幕时不重复占用版面；失败、空字幕、未转写和进行中才显示操作卡片。
  if (completed && hasTranscript && recording.failure_reason === null) return null;

  return (
    <Card>
      <CardHeader icon={<Icon icon={FileText} size="sm" />}>课后转写</CardHeader>
      <CardBody className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <p className="text-[14px] font-medium text-ink">
              {asrStatusLabel(recording.asr_status)}
            </p>
            <p className="mt-1 text-[12px] leading-[1.6] text-pencil">
              {recording.audio_uploaded_at
                ? "完整音频已保存。转写按实际音频时长计入今日用量。"
                : "尚未收到完整音频。请先在移动端上传录音，网页端不能凭空生成转写。"}
            </p>
          </div>
          {recording.audio_object_key && !running ? (
            <Button
              size="sm"
              variant="secondary"
              disabled={transcribe.isPending}
              onClick={() => transcribe.mutate(completed)}
              icon={<Icon icon={transcribe.isPending ? LoaderCircle : RotateCcw} size="sm" />}
            >
              {transcribe.isPending
                ? "提交中…"
                : completed
                  ? "重新识别"
                  : recording.asr_status === "failed"
                    ? "重试转写"
                    : "开始转写"}
            </Button>
          ) : null}
        </div>
        {running ? (
          <p className="text-[12px] text-pencil">
            任务进行中，页面每 4 秒自动检查一次，请保持网络连接。
          </p>
        ) : null}
        {recording.failure_reason || error ? (
          <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
            {error ?? recording.failure_reason}
          </p>
        ) : null}
      </CardBody>
    </Card>
  );
}

/**
 * 纪要主体。未配置模型时后端返回 AI_NOT_CONFIGURED，不会生成假纪要，这里如实展示状态。
 */
function MinuteSection({
  recordingId,
  minute,
  isLoading,
  isError,
}: {
  /** 录音 id；纪要尚未生成时也要用它调用生成接口 */
  recordingId: string;
  /** 没有纪要时后端返回 null，不是 undefined */
  minute: Schemas["MinuteOut"] | null | undefined;
  isLoading: boolean;
  isError: boolean;
}) {
  const queryClient = useQueryClient();
  const [generateError, setGenerateError] = useState<string | null>(null);

  const generate = useMutation({
    mutationFn: async () => {
      try {
        return await request("post", "/api/v1/recordings/{recording_id}/minute/generate", {
          path: { recording_id: recordingId },
          query: { sync: true },
        });
      } catch (error) {
        if (!isAiConsentRequired(error)) throw error;
        if (!(await ensureAiConsent(recordingId))) {
          throw new Error("未同意 AI 处理，无法生成纪要");
        }
        return request("post", "/api/v1/recordings/{recording_id}/minute/generate", {
          path: { recording_id: recordingId },
          query: { sync: true },
        });
      }
    },
    onSuccess: async () => {
      setGenerateError(null);
      await queryClient.invalidateQueries({
        queryKey: ["recordings", recordingId, "minute"],
      });
    },
    onError: (error) =>
      setGenerateError(error instanceof Error ? error.message : "纪要生成失败，请稍后重试"),
  });

  if (isLoading) return <SkeletonList rows={4} />;

  if (isError || !minute) {
    return (
      <Card>
        <CardBody className="flex flex-col items-start gap-3">
          <p className="text-[13px] leading-[1.6] text-pencil">
            还没有纪要。已有转写文本时可以立即让 AI 整理；没有转写内容时需先在移动端完成录音转写。
          </p>
          <Button
            size="sm"
            variant="secondary"
            onClick={() => generate.mutate()}
            disabled={generate.isPending}
            icon={<Icon icon={generate.isPending ? LoaderCircle : Sparkles} size="sm" />}
          >
            {generate.isPending ? "正在整理…" : "生成课堂纪要"}
          </Button>
          {generateError ? (
            <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
              {generateError}
            </p>
          ) : null}
        </CardBody>
      </Card>
    );
  }

  if (minute.status === "failed") {
    return (
      <Card>
        <CardBody>
          <p className="text-[14px] font-medium text-redpen">纪要生成失败</p>
          <p className="mt-1 text-[13px] text-pencil">{minute.error_message ?? "未提供原因"}</p>
        </CardBody>
      </Card>
    );
  }

  if (minute.status === "generating") {
    return (
      <Card>
        <CardBody>
          <p className="text-[13px] text-pencil">纪要生成中，稍后刷新查看。</p>
        </CardBody>
      </Card>
    );
  }

  return (
    <Card>
      <CardHeader
        icon={<Icon icon={Sparkles} size="sm" />}
        extra={<Tag tone="info">{minute.status}</Tag>}
      >
        {minute.topic ?? "本节要点"}
      </CardHeader>
      <CardBody className="flex flex-col gap-5">
        {minute.summary ? (
          <p className="text-[14px] leading-[1.6] text-ink">{minute.summary}</p>
        ) : null}

        {minute.key_points.length > 0 ? (
          <div>
            <h3 className="mb-2 text-[13px] font-semibold text-pencil">要点</h3>
            <ul className="flex flex-col gap-1.5">
              {minute.key_points.map((point, index) => (
                // 契约里 key_points 是纯字符串数组，没有稳定 id，且只读不重排
                // biome-ignore lint/suspicious/noArrayIndexKey: 后端未提供稳定 id
                <li key={index} className="flex gap-2 text-[14px] leading-[1.6] text-ink">
                  <span className="text-pencil tabular-nums">{index + 1}.</span>
                  <span>{String(point)}</span>
                </li>
              ))}
            </ul>
          </div>
        ) : null}

        {minute.emphasis.length > 0 ? (
          <div>
            <h3 className="mb-2 text-[13px] font-semibold text-pencil">重点</h3>
            <ul className="flex flex-col gap-1.5">
              {minute.emphasis.map((item, index) => (
                // biome-ignore lint/suspicious/noArrayIndexKey: 后端未提供稳定 id
                <li key={index} className="text-[14px] leading-[1.6] text-ink">
                  {/* 重点内容用荧光笔，这是荧光笔的合法用途之一 */}
                  <span className="highlighter is-on px-1">{String(item)}</span>
                </li>
              ))}
            </ul>
          </div>
        ) : null}

        {minute.keywords.length > 0 ? (
          <div className="flex flex-wrap gap-2">
            {minute.keywords.map((keyword, index) => (
              // biome-ignore lint/suspicious/noArrayIndexKey: 后端未提供稳定 id
              <Tag key={index} tone="muted">
                {String(keyword)}
              </Tag>
            ))}
          </div>
        ) : null}

        <MinuteTodoList minute={minute} recordingId={recordingId} />
      </CardBody>
    </Card>
  );
}

/**
 * 纪要候选待办。只有用户勾选并确认后才写入正式 DDL；
 * 缺少老师原话证据的事项由后端拒绝，前端如实展示错误，不伪造证据。
 */
function MinuteTodoList({
  minute,
  recordingId,
}: {
  minute: Schemas["MinuteOut"];
  recordingId: string;
}) {
  const queryClient = useQueryClient();
  const todos = minute.todos as Array<{
    title?: string;
    due_text?: string | null;
    evidence?: string | null;
    selected?: boolean;
  }>;
  const [selectedIndexes, setSelectedIndexes] = useState<Set<number>>(
    () =>
      new Set(
        todos
          .map((todo, index) => (todo.selected === false ? -1 : index))
          .filter((index) => index >= 0),
      ),
  );
  const [feedback, setFeedback] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  const confirm = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/recordings/{recording_id}/minute/confirm-todos", {
        path: { recording_id: recordingId },
        body: { indexes: [...selectedIndexes] },
      }),
    onSuccess: async (result) => {
      setFeedback(
        `已写入 ${result.created_count} 条待办${
          result.skipped_count > 0 ? `，跳过 ${result.skipped_count} 条重复事项` : ""
        }`,
      );
      setActionError(null);
      await queryClient.invalidateQueries({ queryKey: ["today"] });
    },
    onError: (error) =>
      setActionError(error instanceof Error ? error.message : "写入待办失败，请稍后重试"),
  });

  if (todos.length === 0) return null;

  /** 勾选或取消一条候选待办，index 与后端 todos 数组下标严格对应 */
  function toggleTodo(index: number, checked: boolean) {
    setSelectedIndexes((previous) => {
      const next = new Set(previous);
      if (checked) next.add(index);
      else next.delete(index);
      return next;
    });
    setFeedback(null);
    setActionError(null);
  }

  return (
    <div className="border-t border-line-soft pt-4">
      <h3 className="mb-2 text-[13px] font-semibold text-pencil">候选作业与 DDL</h3>
      <div className="flex flex-col gap-2.5">
        {todos.map((todo, index) => (
          // 候选待办没有稳定 id，确认接口以下标定位，且列表只读不可重排
          // biome-ignore lint/suspicious/noArrayIndexKey: 后端以数组下标作为确认标识
          <div key={index} className="flex items-start gap-2.5">
            <Checkbox
              checked={selectedIndexes.has(index)}
              onChange={(checked) => toggleTodo(index, checked)}
              disabled={confirm.isPending}
              label={`选择待办：${todo.title ?? `第 ${index + 1} 项`}`}
              className="mt-0.5"
            />
            <div className="min-w-0 flex-1">
              <p className="text-[14px] leading-[1.55] text-ink">{todo.title ?? "未命名待办"}</p>
              <p className="text-[12px] text-pencil">
                {todo.due_text || "未提及截止时间"}
                {todo.evidence ? ` · 依据：${todo.evidence}` : " · 缺少原话证据，需补全后才能写入"}
              </p>
            </div>
          </div>
        ))}
      </div>

      <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
        <p className="text-[12px] text-pencil">确认后才会进入「今日」待办</p>
        <Button
          size="sm"
          variant="secondary"
          onClick={() => confirm.mutate()}
          disabled={selectedIndexes.size === 0 || confirm.isPending}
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
      {feedback ? <p className="mt-2 text-[12px] text-ok">{feedback}</p> : null}
      {actionError ? (
        <p role="alert" className="mt-2 text-[12px] leading-[1.6] text-redpen">
          {actionError}
        </p>
      ) : null}
    </div>
  );
}
