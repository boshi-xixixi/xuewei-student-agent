import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate } from "@tanstack/react-router";
import { request, type Schemas, upload } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardBody,
  CardHeader,
  EmptyState,
  Icon,
  SkeletonList,
  Stagger,
  StaggerItem,
  Tag,
} from "@xuewei/ui";
import { ArrowRight, LoaderCircle, Mic, RotateCw, Upload } from "lucide-react";
import { type ChangeEvent, type FormEvent, useRef, useState } from "react";
import { toast } from "sonner";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import { formatDateTime, formatDuration } from "../lib/format";
import { formatBytes } from "../lib/format-bytes";

/** 录音状态到标签的映射。音频上传成功不代表转写完成，也不代表纪要可生成 */
const STATUS_MAP: Record<string, { label: string; tone: "info" | "warn" | "danger" | "muted" }> = {
  created: { label: "已创建", tone: "muted" },
  recording: { label: "录音中", tone: "danger" },
  stopped: { label: "已停止", tone: "info" },
  uploaded: { label: "音频已上传", tone: "info" },
  processing: { label: "处理中", tone: "warn" },
  transcribed: { label: "已转写", tone: "info" },
  failed: { label: "失败", tone: "danger" },
  interrupted: { label: "被中断", tone: "danger" },
  deleted: { label: "已删除", tone: "muted" },
};

/**
 * 纪要列表。展示录音会话，点击进入详情看转写与纪要。
 * 可查看录音状态并进入详情；纪要生成与候选待办确认在详情页完成。
 */
export function MinutesPage() {
  const [showUpload, setShowUpload] = useState(false);
  const { data, isLoading, isError, isFetching, refetch, error } = useQuery({
    queryKey: ["recordings"],
    queryFn: () => request("get", "/api/v1/recordings", { query: { limit: 50 } }),
    // 上传和转写中的录音需要自动推进状态；全部结束后停止轮询，避免无谓请求。
    refetchInterval: (query) =>
      query.state.data?.some((recording) =>
        ["created", "recording", "stopped", "uploaded", "processing"].includes(recording.status),
      )
        ? 5000
        : false,
  });

  if (isLoading) return <SkeletonList rows={5} />;

  return (
    <div className="flex flex-col gap-8">
      <header className="flex items-end justify-between gap-4">
        <div>
          <p className="mb-1 text-[13px] text-pencil">课堂录音与纪要</p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">纪要</h1>
        </div>
        <div className="flex items-center gap-2">
          <Button size="sm" variant="secondary" onClick={() => setShowUpload((value) => !value)}>
            <Icon icon={Upload} size="sm" />
            上传已有录音
          </Button>
          <button
            type="button"
            onClick={() => void refetch()}
            disabled={isFetching}
            className="pressable inline-flex h-8 items-center gap-1 rounded-btn px-2 text-[12px] text-pencil hover:bg-row-hover hover:text-ink disabled:opacity-55"
          >
            <Icon icon={RotateCw} size="sm" className={isFetching ? "animate-spin" : undefined} />
            刷新
          </button>
        </div>
      </header>

      {showUpload ? <AudioUploadPanel onDone={() => setShowUpload(false)} /> : null}

      {isError ? (
        <PageState
          kind="network"
          embedded
          title="纪要暂时没有加载出来"
          description={friendlyErrorMessage(error, "请稍后重试；你仍可以上传新的录音。")}
          onRetry={() => void refetch()}
          diagnostic={error}
        />
      ) : data && data.length === 0 ? (
        <Card>
          <EmptyState
            icon={<Icon icon={Mic} size="lg" />}
            title="还没有录音"
            description="在移动端上课时录音，或直接上传已有音频；转写与纪要会同步到这里。"
          />
        </Card>
      ) : (
        <Stagger className="flex flex-col gap-3">
          {data?.map((recording) => (
            <StaggerItem key={recording.id}>
              <RecordingItem recording={recording} />
            </StaggerItem>
          ))}
        </Stagger>
      )}
    </div>
  );
}

/** 单个网页上传音频上限 200MB，与后端 max_audio_upload_mb 默认值一致。 */
const MAX_AUDIO_BYTES = 200 * 1024 * 1024;
const AUDIO_EXTENSION = /\.(m4a|aac|mp3|wav|ogg|pcm)$/i;
const ALLOWED_AUDIO_TYPES = new Set([
  "audio/aac",
  "audio/mp4",
  "audio/m4a",
  "audio/x-m4a",
  "audio/mpeg",
  "audio/mp3",
  "audio/wav",
  "audio/x-wav",
  "audio/pcm",
  "audio/ogg",
  "application/octet-stream",
]);

/** 按扩展名修正部分浏览器给出的空 MIME 或 video/mp4，避免后端误判类型。 */
function normalizeAudioType(file: File): string {
  if (ALLOWED_AUDIO_TYPES.has(file.type)) return file.type;
  const extension = file.name.split(".").pop()?.toLowerCase();
  const byExtension: Record<string, string> = {
    m4a: "audio/mp4",
    aac: "audio/aac",
    mp3: "audio/mpeg",
    wav: "audio/wav",
    ogg: "audio/ogg",
    pcm: "audio/pcm",
  };
  return byExtension[extension ?? ""] ?? "application/octet-stream";
}

/**
 * 读取音频元数据时长。无法读取时返回 0，后端 ffprobe 会在转写时校正，
 * 不把网页无法解析元数据误当成文件不可上传。
 */
function readAudioDuration(file: File): Promise<number> {
  return new Promise((resolve) => {
    const audio = document.createElement("audio");
    const url = URL.createObjectURL(file);
    /** 清理临时对象 URL，避免大文件上传期间持续占用内存。 */
    function cleanup() {
      URL.revokeObjectURL(url);
      audio.removeAttribute("src");
      audio.load();
    }
    audio.preload = "metadata";
    audio.onloadedmetadata = () => {
      const seconds = Number.isFinite(audio.duration) ? Math.round(audio.duration) : 0;
      cleanup();
      resolve(Math.max(0, seconds));
    };
    audio.onerror = () => {
      cleanup();
      resolve(0);
    };
    audio.src = url;
  });
}

/**
 * 上传已有录音：创建 audio_only 会话 → 上传完整音频 → 结束会话。
 * 上传成功只代表音频已保存；进入详情后由用户显式开始转写。
 */
function AudioUploadPanel({ onDone }: { onDone: () => void }) {
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const fileRef = useRef<HTMLInputElement>(null);
  const [file, setFile] = useState<File | null>(null);
  const [durationSec, setDurationSec] = useState(0);
  const [courseId, setCourseId] = useState("");
  const [participantsConsent, setParticipantsConsent] = useState(false);
  const [uploadConsent, setUploadConsent] = useState(false);
  const [aiConsent, setAiConsent] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [createdRecordingId, setCreatedRecordingId] = useState<string | null>(null);
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });

  /** 选择音频并读取时长；更换文件后清除上次未完成的会话，防止把新文件传到旧录音。 */
  async function handleFile(event: ChangeEvent<HTMLInputElement>) {
    const selected = event.target.files?.[0] ?? null;
    event.target.value = "";
    setError(null);
    setCreatedRecordingId(null);
    if (!selected) return;
    if (!AUDIO_EXTENSION.test(selected.name)) {
      setError("请选择 M4A、AAC、MP3、WAV、OGG 或 PCM 音频");
      return;
    }
    if (selected.size > MAX_AUDIO_BYTES) {
      setError("音频不能超过 200MB");
      return;
    }
    setFile(selected);
    setDurationSec(await readAudioDuration(selected));
  }

  /** 创建或复用录音会话并上传文件；失败后保留 createdRecordingId 供同文件重试。 */
  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!file || !participantsConsent || !uploadConsent || busy) return;
    setBusy(true);
    setError(null);
    try {
      let recordingId = createdRecordingId;
      if (!recordingId) {
        const duration = durationSec;
        const created = await request("post", "/api/v1/recordings", {
          body: {
            client_recording_id: globalThis.crypto?.randomUUID?.() ?? `web-audio-${Date.now()}`,
            course_id: courseId || null,
            started_at: new Date(Date.now() - duration * 1000).toISOString(),
            asr_mode: "audio_only",
            purpose: "class",
            consent_confirmed: true,
            participants_confirmed: participantsConsent,
            upload_confirmed: uploadConsent,
            ai_processing_confirmed: aiConsent,
            privacy_version: "2026.12-v1",
            consent_scope_version: "recording-v1",
          },
        });
        recordingId = created.id;
        setCreatedRecordingId(recordingId);
      }

      const form = new FormData();
      form.append("file", new File([file], file.name, { type: normalizeAudioType(file) }));
      await upload(`/api/v1/recordings/${recordingId}/audio`, form);

      // 结束接口只负责会话状态与用量结账；即使它失败，音频已上传，仍可进入详情转写。
      try {
        await request("post", "/api/v1/recordings/{recording_id}/stop", {
          path: { recording_id: recordingId },
          body: { duration_sec: durationSec, ended_at: new Date().toISOString() },
        });
      } catch {
        toast.warning("音频已上传，但结束状态未同步；转写时长会以音频探测结果为准");
      }

      await queryClient.invalidateQueries({ queryKey: ["recordings"] });
      toast.success("录音已上传，可在详情中开始转写");
      await navigate({ to: "/minutes/$recordingId", params: { recordingId } });
      onDone();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "录音上传失败，请重试");
    } finally {
      setBusy(false);
    }
  }

  return (
    <Card>
      <CardHeader
        icon={<Icon icon={Mic} size="sm" />}
        extra={
          <Button size="sm" variant="ghost" onClick={onDone}>
            收起
          </Button>
        }
      >
        上传已有录音
      </CardHeader>
      <CardBody>
        <form onSubmit={handleSubmit} className="flex flex-col gap-4">
          <input
            ref={fileRef}
            type="file"
            className="sr-only"
            accept=".m4a,.aac,.mp3,.wav,.ogg,.pcm,audio/*"
            onChange={handleFile}
            aria-label="选择本地录音文件"
          />
          <div className="flex flex-wrap items-center gap-3">
            <Button
              type="button"
              size="sm"
              variant="secondary"
              onClick={() => fileRef.current?.click()}
            >
              <Icon icon={Upload} size="sm" />
              {file ? "更换音频" : "选择音频"}
            </Button>
            {file ? (
              <span className="min-w-0 text-[13px] text-ink">
                <span className="break-all">{file.name}</span>
                <span className="ml-2 text-[12px] text-pencil">
                  {formatBytes(file.size)}
                  {durationSec > 0 ? ` · ${formatDuration(durationSec)}` : ""}
                </span>
              </span>
            ) : (
              <span className="text-[12px] text-pencil">
                M4A / AAC / MP3 / WAV / OGG，最大 200MB
              </span>
            )}
          </div>

          <label className="flex flex-col gap-1.5 sm:max-w-xs">
            <span className="text-[12px] font-medium text-ink">关联课程（可选）</span>
            <select
              value={courseId}
              onChange={(event) => setCourseId(event.target.value)}
              className="h-10 rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink focus:border-pen focus:outline-none"
            >
              <option value="">不关联课程</option>
              {courses.data?.map((course) => (
                <option key={course.id} value={course.id}>
                  {course.name}
                </option>
              ))}
            </select>
          </label>

          <div className="flex flex-col gap-2 rounded-btn border border-line bg-paper p-3">
            <label className="flex items-start gap-2.5 text-[12px] leading-[1.6] text-pencil">
              <input
                type="checkbox"
                checked={participantsConsent}
                onChange={(event) => setParticipantsConsent(event.target.checked)}
                className="mt-0.5 h-4 w-4 accent-[#2F5BEA]"
              />
              <span>我已取得老师及其他必要参与者的许可，或确认该课堂明确允许录音。</span>
            </label>
            <label className="flex items-start gap-2.5 text-[12px] leading-[1.6] text-pencil">
              <input
                type="checkbox"
                checked={uploadConsent}
                onChange={(event) => setUploadConsent(event.target.checked)}
                className="mt-0.5 h-4 w-4 accent-[#2F5BEA]"
              />
              <span>同意上传并在服务器保存原始音频，默认保留 90 天，可随时删除。</span>
            </label>
            <label className="flex items-start gap-2.5 text-[12px] leading-[1.6] text-pencil">
              <input
                type="checkbox"
                checked={aiConsent}
                onChange={(event) => setAiConsent(event.target.checked)}
                className="mt-0.5 h-4 w-4 accent-[#2F5BEA]"
              />
              <span>同时同意用于语音识别和 AI 纪要（可选；不勾选也可以仅上传保存）。</span>
            </label>
          </div>

          {error ? (
            <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
              {error}
            </p>
          ) : null}
          <p className="text-[11px] leading-[1.6] text-pencil">
            上传完成后不会自动转写，也不会自动生成 AI 纪要；需要在录音详情中手动开始。
          </p>
          <div className="flex justify-end">
            <Button
              type="submit"
              size="sm"
              disabled={!file || !participantsConsent || !uploadConsent || busy}
              icon={
                <Icon
                  icon={busy ? LoaderCircle : Upload}
                  size="sm"
                  className={busy ? "animate-spin" : undefined}
                />
              }
            >
              {busy ? "上传中…" : createdRecordingId ? "重试上传" : "上传录音"}
            </Button>
          </div>
        </form>
      </CardBody>
    </Card>
  );
}

/**
 * 单条录音。asr_status 与 status 分开展示，避免把「音频已上传」误读成「已转写」。
 */
function RecordingItem({ recording }: { recording: Schemas["RecordingOut"] }) {
  const status = STATUS_MAP[recording.status] ?? {
    label: recording.status,
    tone: "muted" as const,
  };

  return (
    <Card lift className="px-4 py-3.5">
      <Link
        to="/minutes/$recordingId"
        params={{ recordingId: recording.id }}
        className="flex items-center gap-3"
      >
        <span className="h-9 w-[3px] shrink-0 rounded-[2px] bg-pen" aria-hidden="true" />
        <div className="min-w-0 flex-1">
          <div className="mb-0.5 flex items-center gap-2">
            <span className="truncate text-[15px] font-semibold text-ink">
              {formatDateTime(recording.started_at)} 的录音
            </span>
            <Tag tone={status.tone}>{status.label}</Tag>
          </div>
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[13px] text-pencil">
            <span className="tabular-nums">时长 {formatDuration(recording.duration_sec)}</span>
            <span>转写：{recording.asr_status}</span>
            <span>模式：{recording.asr_mode}</span>
          </div>
          {recording.failure_reason ? (
            <p className="mt-1.5 text-[12px] text-redpen">{recording.failure_reason}</p>
          ) : null}
        </div>
        <Icon icon={ArrowRight} size="sm" className="text-pencil" />
      </Link>
    </Card>
  );
}
