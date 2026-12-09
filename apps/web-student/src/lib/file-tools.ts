import type { Schemas } from "@xuewei/api-client";

/** 四种后端已实现的文件操作及其输入约束。 */
export const FILE_OPERATIONS = {
  image_to_pdf: {
    label: "图片转 PDF",
    description: "把多张 JPG、PNG、WebP 按选择顺序合并成 PDF",
    extensions: [".jpg", ".jpeg", ".png", ".webp"],
    minFiles: 1,
    maxFiles: 20,
    maxFileBytes: 15 * 1024 * 1024,
    maxTotalBytes: 50 * 1024 * 1024,
    accept: ".jpg,.jpeg,.png,.webp",
  },
  pdf_merge: {
    label: "PDF 合并",
    description: "按选择顺序合并多个未加密 PDF，单个最多 100 页",
    extensions: [".pdf"],
    minFiles: 2,
    maxFiles: 10,
    maxFileBytes: 50 * 1024 * 1024,
    maxTotalBytes: 100 * 1024 * 1024,
    accept: ".pdf,application/pdf",
  },
  pdf_split: {
    label: "PDF 拆分",
    description: "从一个未加密 PDF 提取指定页，最多 100 页",
    extensions: [".pdf"],
    minFiles: 1,
    maxFiles: 1,
    maxFileBytes: 50 * 1024 * 1024,
    maxTotalBytes: 50 * 1024 * 1024,
    accept: ".pdf,application/pdf",
  },
  ocr: {
    label: "文字识别 OCR",
    description: "识别一张图片或一个最多 50 页的 PDF，结果为 TXT",
    extensions: [".jpg", ".jpeg", ".png", ".webp", ".pdf"],
    minFiles: 1,
    maxFiles: 1,
    maxFileBytes: 50 * 1024 * 1024,
    maxTotalBytes: 50 * 1024 * 1024,
    accept: ".jpg,.jpeg,.png,.webp,.pdf,application/pdf",
  },
} as const;

export type FileOperation = keyof typeof FILE_OPERATIONS;

/** 任务状态中文文案；不把 queued/processing 伪装成百分比进度。 */
export const FILE_STATUS_LABELS: Record<Schemas["FileJobOut"]["status"], string> = {
  queued: "排队中",
  processing: "处理中",
  succeeded: "已完成",
  failed: "处理失败",
};

/** 校验页码表达式：1-3,5；语法和最多 100 页与后端保持一致。 */
export function validatePageSelection(value: string): string | null {
  if (!value.trim()) return "请填写要提取的页码，例如 1-3,5";
  if (value.length > 500) return "页码范围过长";
  const seen = new Set<number>();
  let total = 0;
  for (const raw of value.split(",")) {
    const part = raw.trim();
    const bounds = part.split("-");
    if (!part || bounds.length > 2 || bounds.some((item) => !/^\d+$/.test(item))) {
      return "页码格式应为 1-3,5 这样的正整数或范围";
    }
    const start = Number(bounds[0]);
    const end = Number(bounds.at(-1));
    if (start < 1 || end < 1 || start > end) return "页码从 1 开始，且范围起点不能大于终点";
    const width = end - start + 1;
    if (width > 100 || total + width > 100) return "一次最多选择 100 页";
    for (let page = start; page <= end; page += 1) {
      if (seen.has(page)) return `页码 ${page} 重复`;
      seen.add(page);
    }
    total += width;
  }
  return null;
}

/** 按操作校验文件数量、扩展名、单文件和总大小；真实内容由后端继续校验。 */
export function validateFiles(operation: FileOperation, files: readonly File[]): string | null {
  const rule = FILE_OPERATIONS[operation];
  if (files.length < rule.minFiles || files.length > rule.maxFiles) {
    return rule.minFiles === rule.maxFiles
      ? `该操作只能选择 ${rule.minFiles} 个文件`
      : `请选择 ${rule.minFiles}–${rule.maxFiles} 个文件`;
  }
  let total = 0;
  for (const file of files) {
    const suffix = file.name.slice(file.name.lastIndexOf(".")).toLowerCase();
    if (!(rule.extensions as readonly string[]).includes(suffix)) {
      return `${file.name} 的类型不受支持`;
    }
    if (file.size === 0) return `${file.name} 是空文件`;
    if (file.size > rule.maxFileBytes) {
      return `${file.name} 超过单文件 ${rule.maxFileBytes / 1024 / 1024}MB 限制`;
    }
    total += file.size;
  }
  if (total > rule.maxTotalBytes) return `文件总大小不能超过 ${rule.maxTotalBytes / 1024 / 1024}MB`;
  return null;
}

/** 生成幂等键；同一表单重试沿用该键，切换操作后重新生成。 */
export function newClientJobId(operation: string): string {
  const random =
    typeof crypto !== "undefined" && "randomUUID" in crypto
      ? crypto.randomUUID()
      : `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  return `web-${operation}-${random}`;
}

/** 结果是否已超过 24 小时保留期；过期不展示下载和导入按钮。 */
export function isJobExpired(job: Schemas["FileJobOut"], now = new Date()): boolean {
  return Boolean(job.expires_at && Date.parse(job.expires_at) <= now.getTime());
}

/** 只有成功的 PDF/TXT 结果允许导入课程资料。 */
export function canImportMaterial(job: Schemas["FileJobOut"]): boolean {
  if (job.status !== "succeeded" || isJobExpired(job) || !job.result_name) return false;
  return /\.(pdf|txt)$/i.test(job.result_name);
}
