import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  getApiOptions,
  parseApiError,
  request,
  type Schemas,
  tokenStore,
  upload,
} from "@xuewei/api-client";
import { toast } from "sonner";
import { friendlyErrorMessage } from "../components/page-state";

/** 文件任务列表查询键。 */
export const fileJobKeys = {
  list: () => ["file-jobs"] as const,
  detail: (jobId: string) => ["file-jobs", jobId] as const,
};

/** 最近 30 条任务；结果全文不随列表返回。 */
export function useFileJobs() {
  return useQuery({
    queryKey: fileJobKeys.list(),
    queryFn: () =>
      request("get", "/api/v1/file-tools/jobs", {
        query: { page: 1, page_size: 30 },
      }),
    // 只要列表里有未结束任务，每 3 秒刷新；全部结束后停止轮询。
    refetchInterval: (query) => {
      const items = query.state.data?.items ?? [];
      return items.some((job) => job.status === "queued" || job.status === "processing")
        ? 3000
        : false;
    },
  });
}

/** 单任务状态；上传后立即开始轮询，成功或失败后停止。 */
export function useFileJob(jobId: string | null) {
  return useQuery({
    queryKey: fileJobKeys.detail(jobId ?? ""),
    queryFn: () =>
      request("get", "/api/v1/file-tools/jobs/{job_id}", {
        path: { job_id: jobId as string },
      }),
    enabled: Boolean(jobId),
    refetchInterval: (query) => {
      const status = query.state.data?.status;
      return status === "queued" || status === "processing" ? 2500 : false;
    },
  });
}

/** 创建任务的 multipart 响应类型。 */
type FileJob = Schemas["FileJobOut"];

/** 上传文件、操作类型、页码选项和稳定幂等键。 */
export function useCreateFileJob() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: ({
      operation,
      files,
      pages,
      clientJobId,
    }: {
      operation: string;
      files: File[];
      pages?: string;
      clientJobId: string;
    }) => {
      const form = new FormData();
      form.append("operation", operation);
      form.append("client_job_id", clientJobId);
      if (operation === "pdf_split") form.append("options", JSON.stringify({ pages }));
      for (const file of files) form.append("files", file, file.name);
      return upload<FileJob>("/api/v1/file-tools/jobs", form);
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: fileJobKeys.list() });
      toast.success("文件任务已提交，处理完成后可下载结果");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "文件任务创建失败")),
  });
}

/** 删除任务；处理中任务后端会拒绝，前端按错误提示。 */
export function useDeleteFileJob() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (jobId: string) =>
      request("delete", "/api/v1/file-tools/jobs/{job_id}", {
        path: { job_id: jobId },
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: fileJobKeys.list() });
      toast.success("任务记录已删除");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "任务删除失败")),
  });
}

/** 把成功的 PDF/TXT 复制到指定课程资料，并刷新课程资料列表。 */
export function useImportFileResult() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: ({ jobId, courseId }: { jobId: string; courseId: string }) =>
      request("post", "/api/v1/file-tools/jobs/{job_id}/import-material", {
        path: { job_id: jobId },
        query: { course_id: courseId },
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["course-materials"] });
      await queryClient.invalidateQueries({ queryKey: ["courses"] });
      toast.success("已加入课程资料，解析将按现有流程进行");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "加入课程资料失败")),
  });
}

/**
 * 鉴权下载文件结果并触发浏览器保存。
 * 先读取 Blob，避免把访问令牌放进 URL；文件名优先使用任务元数据。
 */
export async function downloadFileJob(job: FileJob): Promise<void> {
  const tokens = tokenStore.get();
  const response = await fetch(
    `${getApiOptions().baseUrl}/api/v1/file-tools/jobs/${encodeURIComponent(job.id)}/download`,
    { headers: tokens ? { Authorization: `Bearer ${tokens.accessToken}` } : undefined },
  );
  if (!response.ok) {
    const payload = await response.json().catch(() => null);
    throw parseApiError(response.status, payload);
  }
  const blob = await response.blob();
  const objectUrl = URL.createObjectURL(blob);
  const anchor = document.createElement("a");
  anchor.href = objectUrl;
  anchor.download = job.result_name || `${job.operation}-result`;
  document.body.appendChild(anchor);
  anchor.click();
  anchor.remove();
  window.setTimeout(() => URL.revokeObjectURL(objectUrl), 1000);
}
