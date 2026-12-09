import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import { Button, Card, CardBody, Icon, Input, SkeletonList, Tag } from "@xuewei/ui";
import {
  ArrowDown,
  ArrowLeft,
  ArrowUp,
  Download,
  FileText,
  FolderPlus,
  LoaderCircle,
  Plus,
  Trash2,
} from "lucide-react";
import { type FormEvent, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import {
  canImportMaterial,
  FILE_OPERATIONS,
  FILE_STATUS_LABELS,
  type FileOperation,
  isJobExpired,
  newClientJobId,
  validateFiles,
  validatePageSelection,
} from "../lib/file-tools";
import {
  downloadFileJob,
  useCreateFileJob,
  useDeleteFileJob,
  useFileJobs,
  useImportFileResult,
} from "../lib/file-tools-hooks";
import { formatDateTime } from "../lib/format";
import { formatBytes } from "../lib/format-bytes";

/** 待上传文件及稳定本地 ID，排序时 ID 随文件移动。 */
interface SelectedFile {
  id: string;
  file: File;
}

/** 生成文件列表的临时 ID，不参与服务端请求。 */
function newSelectedFile(file: File): SelectedFile {
  return {
    id:
      typeof crypto !== "undefined" && "randomUUID" in crypto
        ? crypto.randomUUID()
        : `${Date.now()}-${Math.random()}`,
    file,
  };
}

/** 文件工具箱：真实异步任务，不模拟进度，不在前端伪造 OCR 文本。 */
export function FileToolsPage() {
  const [operation, setOperation] = useState<FileOperation>("image_to_pdf");
  const [files, setFiles] = useState<SelectedFile[]>([]);
  const [pages, setPages] = useState("1-3");
  const [error, setError] = useState<string | null>(null);
  const [clientJobId, setClientJobId] = useState(() => newClientJobId("image_to_pdf"));
  const [downloadingId, setDownloadingId] = useState<string | null>(null);
  const jobs = useFileJobs();
  const create = useCreateFileJob();
  const remove = useDeleteFileJob();
  const fileInput = useRef<HTMLInputElement>(null);
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });
  const rule = FILE_OPERATIONS[operation];

  /** 切换操作时清空不兼容文件，并更换幂等键。 */
  function changeOperation(next: FileOperation) {
    setOperation(next);
    setFiles([]);
    setError(null);
    setClientJobId(newClientJobId(next));
    if (fileInput.current) fileInput.current.value = "";
  }

  /** 追加文件并按当前操作做即时校验。 */
  function addFiles(list: FileList | null) {
    if (!list) return;
    const next = [...files, ...Array.from(list).map(newSelectedFile)];
    const validation = validateFiles(
      operation,
      next.map((item) => item.file),
    );
    setFiles(next.slice(0, rule.maxFiles));
    setError(validation);
    if (fileInput.current) fileInput.current.value = "";
  }

  /** 提交任务；网络失败保留同一幂等键和文件，允许安全重试。 */
  function submit(event: FormEvent) {
    event.preventDefault();
    const fileError = validateFiles(
      operation,
      files.map((item) => item.file),
    );
    if (fileError) return setError(fileError);
    if (operation === "pdf_split") {
      const pageError = validatePageSelection(pages);
      if (pageError) return setError(pageError);
    }
    setError(null);
    create.mutate(
      { operation, files: files.map((item) => item.file), pages, clientJobId },
      {
        onSuccess: () => {
          setFiles([]);
          setClientJobId(newClientJobId(operation));
          if (fileInput.current) fileInput.current.value = "";
        },
      },
    );
  }

  /** 下载结果并只在当前行显示加载状态。 */
  async function download(job: Schemas["FileJobOut"]) {
    setDownloadingId(job.id);
    try {
      await downloadFileJob(job);
    } catch (caught) {
      toast.error(friendlyErrorMessage(caught, "下载失败，请稍后重试"));
    } finally {
      setDownloadingId(null);
    }
  }

  return (
    <div className="mx-auto flex w-full max-w-4xl flex-col gap-6">
      <Link
        to="/me"
        className="inline-flex w-fit items-center gap-1.5 text-[13px] text-pencil hover:text-ink"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回我的
      </Link>
      <header>
        <p className="mb-1 text-[13px] text-pencil">
          文件在临时结果中保留 24 小时，加入课程资料后独立保存
        </p>
        <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">文件工具</h1>
      </header>

      <fieldset className="grid gap-2 sm:grid-cols-2 lg:grid-cols-4">
        <legend className="sr-only">文件操作类型</legend>
        {(Object.keys(FILE_OPERATIONS) as FileOperation[]).map((value) => (
          <button
            key={value}
            type="button"
            aria-pressed={operation === value}
            onClick={() => changeOperation(value)}
            className={`rounded-card border px-3 py-3 text-left ${operation === value ? "border-pen bg-pen-soft" : "border-line bg-surface hover:border-pen/40"}`}
          >
            <span
              className={`block text-[13px] font-semibold ${operation === value ? "text-pen" : "text-ink"}`}
            >
              {FILE_OPERATIONS[value].label}
            </span>
            <span className="mt-1 block text-[11px] leading-relaxed text-pencil">
              {FILE_OPERATIONS[value].minFiles === FILE_OPERATIONS[value].maxFiles
                ? `单个文件 · ≤${FILE_OPERATIONS[value].maxFileBytes / 1024 / 1024}MB`
                : `${FILE_OPERATIONS[value].minFiles}–${FILE_OPERATIONS[value].maxFiles} 个文件`}
            </span>
          </button>
        ))}
      </fieldset>

      <Card>
        <CardBody>
          <form onSubmit={submit} className="flex flex-col gap-4">
            <div>
              <h2 className="text-[15px] font-semibold text-ink">{rule.label}</h2>
              <p className="mt-1 text-[12px] leading-relaxed text-pencil">{rule.description}</p>
            </div>
            {operation === "pdf_split" ? (
              <label htmlFor="file-pages" className="text-[12px] text-pencil">
                提取页码
                <Input
                  id="file-pages"
                  className="mt-1.5"
                  value={pages}
                  onChange={(event) => setPages(event.target.value)}
                  placeholder="例如：1-3,5"
                />
              </label>
            ) : null}
            <div className="rounded-btn border border-dashed border-line-strong bg-paper p-4 text-center">
              <input
                ref={fileInput}
                type="file"
                accept={rule.accept}
                multiple={rule.maxFiles > 1}
                className="sr-only"
                id="file-job-input"
                onChange={(event) => addFiles(event.target.files)}
              />
              <label
                htmlFor="file-job-input"
                className="inline-flex h-9 cursor-pointer items-center rounded-btn border border-line-strong bg-surface px-4 text-[13px] font-medium text-ink hover:bg-row-hover"
              >
                选择文件
              </label>
              <p className="mt-2 text-[11px] text-pencil">
                {files.length
                  ? `已选择 ${files.length} 个文件`
                  : `还未选择文件，总大小上限 ${rule.maxTotalBytes / 1024 / 1024}MB`}
              </p>
            </div>
            {files.length > 0 ? (
              <ul className="flex flex-col divide-y divide-line-soft">
                {files.map(({ id, file }, index) => (
                  <li key={id} className="flex items-center gap-2 py-2">
                    <Icon icon={FileText} size="sm" className="shrink-0 text-pencil" />
                    <span className="min-w-0 flex-1 truncate text-[12px] text-ink">
                      {index + 1}. {file.name}
                    </span>
                    <span className="shrink-0 text-[11px] text-pencil">
                      {formatBytes(file.size)}
                    </span>
                    {operation === "pdf_merge" || operation === "image_to_pdf" ? (
                      <>
                        <button
                          type="button"
                          aria-label={`上移 ${file.name}`}
                          disabled={index === 0}
                          onClick={() =>
                            setFiles((previous) => moveSelectedFile(previous, index, -1))
                          }
                          className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover disabled:opacity-30"
                        >
                          <Icon icon={ArrowUp} size="sm" />
                        </button>
                        <button
                          type="button"
                          aria-label={`下移 ${file.name}`}
                          disabled={index === files.length - 1}
                          onClick={() =>
                            setFiles((previous) => moveSelectedFile(previous, index, 1))
                          }
                          className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover disabled:opacity-30"
                        >
                          <Icon icon={ArrowDown} size="sm" />
                        </button>
                      </>
                    ) : null}
                    <button
                      type="button"
                      aria-label={`移除 ${file.name}`}
                      onClick={() =>
                        setFiles((previous) =>
                          previous.filter((_, fileIndex) => fileIndex !== index),
                        )
                      }
                      className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-redpen-soft hover:text-redpen"
                    >
                      <Icon icon={Trash2} size="sm" />
                    </button>
                  </li>
                ))}
              </ul>
            ) : null}
            {error ? (
              <p role="alert" className="text-[12px] text-redpen">
                {error}
              </p>
            ) : null}
            <div className="flex justify-end">
              <Button
                type="submit"
                size="sm"
                disabled={create.isPending || files.length === 0}
                icon={
                  <Icon
                    icon={create.isPending ? LoaderCircle : Plus}
                    size="sm"
                    className={create.isPending ? "animate-spin" : undefined}
                  />
                }
              >
                {create.isPending ? "上传并提交中…" : "开始处理"}
              </Button>
            </div>
          </form>
        </CardBody>
      </Card>

      <section aria-label="文件任务记录" className="flex flex-col gap-3">
        <h2 className="text-[15px] font-semibold text-ink">最近任务</h2>
        {jobs.isLoading ? <SkeletonList rows={3} /> : null}
        {jobs.isError ? (
          <PageState
            kind="network"
            embedded
            title="文件任务暂时没有加载"
            description={friendlyErrorMessage(jobs.error)}
            onRetry={() => void jobs.refetch()}
          />
        ) : null}
        {jobs.data?.items.length === 0 ? (
          <p className="py-6 text-center text-[12px] text-pencil">还没有文件任务。</p>
        ) : null}
        {jobs.data?.items.map((job) => (
          <JobRow
            key={job.id}
            job={job}
            courses={courses.data ?? []}
            downloading={downloadingId === job.id}
            deleting={remove.isPending}
            onDownload={() => void download(job)}
            onDelete={() => {
              if (window.confirm("删除这条任务记录？临时输入和结果也会进入清理队列。"))
                remove.mutate(job.id);
            }}
          />
        ))}
      </section>
    </div>
  );
}

/** 交换文件顺序，返回新数组而不修改原 File 对象。 */
function moveSelectedFile(files: SelectedFile[], index: number, offset: -1 | 1): SelectedFile[] {
  const target = index + offset;
  if (target < 0 || target >= files.length) return files;
  const next = [...files];
  [next[index], next[target]] = [next[target], next[index]];
  return next;
}

/** 单条任务的状态、错误、下载和课程导入。 */
function JobRow({
  job,
  courses,
  downloading,
  deleting,
  onDownload,
  onDelete,
}: {
  job: Schemas["FileJobOut"];
  courses: Schemas["CourseOut"][];
  downloading: boolean;
  deleting: boolean;
  onDownload: () => void;
  onDelete: () => void;
}) {
  const importResult = useImportFileResult();
  const [courseId, setCourseId] = useState("");
  const [now, setNow] = useState(() => new Date());
  const busy = job.status === "queued" || job.status === "processing";
  const expired = isJobExpired(job, now);

  // 每分钟更新过期判断，避免页面长时间打开后仍显示已失效的下载按钮。
  useEffect(() => {
    const timer = window.setInterval(() => setNow(new Date()), 60_000);
    return () => window.clearInterval(timer);
  }, []);

  return (
    <Card className="px-4 py-4">
      <div className="flex flex-wrap items-start gap-3">
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <h3 className="text-[14px] font-semibold text-ink">
              {FILE_OPERATIONS[job.operation]?.label ?? job.operation}
            </h3>
            <Tag
              tone={
                job.status === "succeeded" ? "info" : job.status === "failed" ? "danger" : "warn"
              }
            >
              {busy ? (
                <Icon icon={LoaderCircle} size="sm" className="mr-1 inline animate-spin" />
              ) : null}
              {FILE_STATUS_LABELS[job.status]}
            </Tag>
            {expired ? <Tag tone="muted">结果已过期</Tag> : null}
          </div>
          <p className="mt-1 text-[11px] text-pencil">
            {formatDateTime(job.created_at)}
            {job.page_count > 0 ? ` · ${job.page_count} 页` : ""}
            {job.expires_at ? ` · ${formatDateTime(job.expires_at)} 到期` : ""}
          </p>
          {job.status === "failed" ? (
            <p role="alert" className="mt-2 text-[12px] leading-relaxed text-redpen">
              {job.error_message || "处理失败，请检查文件后重新创建任务"}
              {job.error_code ? `（${job.error_code}）` : ""}
            </p>
          ) : null}
          {job.result_name && job.status === "succeeded" && !expired ? (
            <p className="mt-1 truncate text-[12px] text-ink-soft">{job.result_name}</p>
          ) : null}
        </div>
        <div className="flex flex-wrap items-center gap-2">
          {job.status === "succeeded" && !expired ? (
            <Button
              size="sm"
              variant="secondary"
              disabled={downloading}
              onClick={onDownload}
              icon={<Icon icon={Download} size="sm" />}
            >
              {downloading ? "下载中…" : "下载结果"}
            </Button>
          ) : null}
          <button
            type="button"
            aria-label={`删除任务：${job.id}`}
            disabled={deleting || busy}
            onClick={onDelete}
            className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-redpen-soft hover:text-redpen disabled:opacity-30"
          >
            <Icon icon={Trash2} size="sm" />
          </button>
        </div>
      </div>
      {canImportMaterial(job) ? (
        <div className="mt-3 flex flex-wrap items-center justify-end gap-2 border-t border-line-soft pt-3">
          <label htmlFor={`import-course-${job.id}`} className="text-[11px] text-pencil">
            加入课程资料
          </label>
          <select
            id={`import-course-${job.id}`}
            value={courseId}
            onChange={(event) => setCourseId(event.target.value)}
            className="h-8 max-w-52 rounded-btn border border-line-strong bg-surface px-2 text-[12px] text-ink"
          >
            <option value="">选择课程</option>
            {courses.map((course) => (
              <option key={course.id} value={course.id}>
                {course.name}
              </option>
            ))}
          </select>
          <Button
            size="sm"
            variant="ghost"
            disabled={!courseId || importResult.isPending}
            icon={
              <Icon
                icon={importResult.isPending ? LoaderCircle : FolderPlus}
                size="sm"
                className={importResult.isPending ? "animate-spin" : undefined}
              />
            }
            onClick={() => importResult.mutate({ jobId: job.id, courseId })}
          >
            {importResult.isPending ? "导入中…" : "导入资料"}
          </Button>
        </div>
      ) : null}
    </Card>
  );
}
