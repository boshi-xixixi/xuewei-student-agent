import { useMutation, useQueryClient } from "@tanstack/react-query";
import { request, type Schemas, upload } from "@xuewei/api-client";
import { Button, Card, Icon } from "@xuewei/ui";
import { ImagePlus, LoaderCircle, ScanText, X } from "lucide-react";
import { type ChangeEvent, useRef, useState } from "react";

/** 通知原文允许的最大长度，与后端 NoticeCreate 保持一致 */
const MAX_NOTICE_LENGTH = 30000;
/** 通知图片大小上限 10MB，与后端 OCR 限制一致 */
const MAX_IMAGE_BYTES = 10 * 1024 * 1024;

/**
 * 通知录入器。
 * AI 路径：粘贴原文或上传截图 OCR，校对后调用 /notices 解析；
 * 兜底路径：AI 不可用时手动填写一条候选待办，原文仍会保留供回查。
 * 解析成功只生成“待确认事项”，不会直接写入正式 DDL。
 */
export function NoticeComposer({ onClose }: { onClose: () => void }) {
  const queryClient = useQueryClient();
  const [mode, setMode] = useState<"ai" | "manual">("ai");
  const [rawText, setRawText] = useState("");
  const [sourceLabel, setSourceLabel] = useState("");
  const [taskTitle, setTaskTitle] = useState("");
  const [dueText, setDueText] = useState("");
  const [ocrWarnings, setOcrWarnings] = useState<string[]>([]);
  const [formError, setFormError] = useState<string | null>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);

  /** 通知解析与手动补录共用成功后的缓存刷新 */
  function handleCreated() {
    void queryClient.invalidateQueries({ queryKey: ["notices"] });
    void queryClient.invalidateQueries({ queryKey: ["notifications"] });
    setRawText("");
    setTaskTitle("");
    setDueText("");
    setOcrWarnings([]);
    setFormError(null);
    onClose();
  }

  const parseNotice = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/notices", {
        body: {
          raw_text: rawText.trim(),
          source_type: "paste",
          source_label: sourceLabel.trim() || null,
        },
      }),
    onSuccess: handleCreated,
    onError: (error) => setFormError(error instanceof Error ? error.message : "解析失败，请重试"),
  });

  const createManual = useMutation({
    mutationFn: () =>
      request("post", "/api/v1/notices/manual", {
        body: {
          raw_text: rawText.trim() || taskTitle.trim(),
          source_label: sourceLabel.trim() || null,
          tasks: [
            {
              title: taskTitle.trim(),
              due_text: dueText.trim() || null,
              evidence: rawText.trim() || null,
            },
          ],
        },
      }),
    onSuccess: handleCreated,
    onError: (error) => setFormError(error instanceof Error ? error.message : "保存失败，请重试"),
  });

  const ocr = useMutation({
    mutationFn: async (file: File) => {
      const form = new FormData();
      form.append("file", file);
      return upload<Schemas["NoticeOcrResult"]>("/api/v1/notices/ocr", form);
    },
    onSuccess: (result) => {
      setRawText(result.raw_text);
      setOcrWarnings(result.warnings ?? []);
      setFormError(null);
    },
    onError: (error) => setFormError(error instanceof Error ? error.message : "识别失败，请重试"),
  });

  /** 选择图片后先做类型与大小校验，再上传 OCR；识别结果必须由用户校对后才解析 */
  function handleFileChange(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;

    if (!["image/jpeg", "image/png", "image/webp"].includes(file.type)) {
      setFormError("仅支持 JPG、PNG、WebP 图片");
      return;
    }
    if (file.size > MAX_IMAGE_BYTES) {
      setFormError("图片不能超过 10MB");
      return;
    }
    setFormError(null);
    ocr.mutate(file);
  }

  const canParse = rawText.trim().length >= 5 && rawText.length <= MAX_NOTICE_LENGTH;
  const canManual = taskTitle.trim().length > 0 && rawText.trim().length > 0;
  const submitting = parseNotice.isPending || createManual.isPending;

  /** 提交当前模式；AI 原文至少 5 个字，手动任务必须有标题和原文依据 */
  function handleSubmit() {
    setFormError(null);
    if (mode === "ai") {
      if (!canParse) {
        setFormError("通知原文至少需要 5 个字");
        return;
      }
      parseNotice.mutate();
      return;
    }
    if (!canManual) {
      setFormError("请填写待办标题，并粘贴或输入通知原文作为依据");
      return;
    }
    createManual.mutate();
  }

  return (
    <Card className="p-5">
      <div className="mb-4 flex items-center justify-between gap-3">
        <div
          className="flex items-center gap-1 rounded-btn bg-paper p-1"
          role="tablist"
          aria-label="通知录入方式"
        >
          <button
            type="button"
            role="tab"
            aria-selected={mode === "ai"}
            onClick={() => {
              setMode("ai");
              setFormError(null);
            }}
            className={`h-7 rounded-[4px] px-3 text-[12px] font-medium transition-colors ${
              mode === "ai" ? "bg-surface text-ink" : "text-pencil hover:text-ink"
            }`}
          >
            AI 解析
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={mode === "manual"}
            onClick={() => {
              setMode("manual");
              setFormError(null);
            }}
            className={`h-7 rounded-[4px] px-3 text-[12px] font-medium transition-colors ${
              mode === "manual" ? "bg-surface text-ink" : "text-pencil hover:text-ink"
            }`}
          >
            手动补录
          </button>
        </div>
        <button
          type="button"
          onClick={onClose}
          className="pressable flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:text-ink"
          aria-label="关闭通知录入"
        >
          <Icon icon={X} size="sm" />
        </button>
      </div>

      <div className="flex flex-col gap-3">
        <input
          value={sourceLabel}
          onChange={(event) => setSourceLabel(event.target.value)}
          maxLength={200}
          placeholder="来源备注（可选），例如：班群、教务处"
          aria-label="通知来源备注"
          className="h-9 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink placeholder:text-pencil focus:border-pen focus:outline-none"
        />

        {mode === "manual" ? (
          <div className="grid gap-3 sm:grid-cols-2">
            <input
              value={taskTitle}
              onChange={(event) => setTaskTitle(event.target.value)}
              maxLength={300}
              placeholder="待办标题，例如：提交实验报告"
              aria-label="待办标题"
              className="h-9 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink placeholder:text-pencil focus:border-pen focus:outline-none"
            />
            <input
              value={dueText}
              onChange={(event) => setDueText(event.target.value)}
              maxLength={200}
              placeholder="截止时间原文，例如：周五 18:00"
              aria-label="截止时间原文"
              className="h-9 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink placeholder:text-pencil focus:border-pen focus:outline-none"
            />
          </div>
        ) : null}

        <div>
          <textarea
            value={rawText}
            onChange={(event) => setRawText(event.target.value)}
            maxLength={MAX_NOTICE_LENGTH}
            rows={6}
            placeholder={
              mode === "ai"
                ? "把群通知粘贴到这里，AI 会提取事项、截止时间和原文依据；解析后仍需你确认。"
                : "粘贴通知原文，作为这条待办的依据。"
            }
            aria-label="通知原文"
            className="w-full resize-y rounded-btn border border-line-strong bg-surface px-3 py-2.5 text-[14px] leading-[1.65] text-ink placeholder:text-pencil focus:border-pen focus:outline-none"
          />
          <div className="mt-1 flex items-center justify-between gap-3">
            <span className="text-[11px] text-pencil">
              {rawText.length > 0 ? `${rawText.length} 字` : "原文只用于解析与回查"}
            </span>
            {mode === "ai" ? (
              <>
                <input
                  ref={fileInputRef}
                  type="file"
                  accept="image/jpeg,image/png,image/webp"
                  onChange={handleFileChange}
                  className="sr-only"
                  aria-label="选择通知截图"
                />
                <button
                  type="button"
                  onClick={() => fileInputRef.current?.click()}
                  disabled={ocr.isPending || submitting}
                  className="pressable inline-flex h-7 items-center gap-1.5 rounded-btn px-2 text-[12px] text-pencil hover:bg-row-hover hover:text-ink disabled:opacity-45"
                >
                  <Icon icon={ocr.isPending ? LoaderCircle : ImagePlus} size="sm" />
                  {ocr.isPending ? "识别中…" : "截图识别文字"}
                </button>
              </>
            ) : null}
          </div>
        </div>

        {ocrWarnings.length > 0 ? (
          <div className="rounded-btn border border-amber bg-amber px-3 py-2">
            <p className="on-amber text-[12px] font-medium">图片中有需要核对的位置：</p>
            <ul className="on-amber mt-1 list-disc pl-4 text-[12px] leading-[1.6]">
              {ocrWarnings.map((warning, index) => (
                // OCR 警告由模型返回且没有稳定 id，只读展示时允许使用下标
                // biome-ignore lint/suspicious/noArrayIndexKey: 警告文本无稳定 id
                <li key={index}>{warning}</li>
              ))}
            </ul>
          </div>
        ) : null}

        {formError ? (
          <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
            {formError}
          </p>
        ) : null}

        <div className="flex items-center justify-end gap-2">
          <Button variant="ghost" size="sm" onClick={onClose} disabled={submitting}>
            取消
          </Button>
          <Button
            size="sm"
            onClick={handleSubmit}
            disabled={submitting || ocr.isPending}
            icon={
              <Icon
                icon={submitting ? LoaderCircle : mode === "ai" ? ScanText : ImagePlus}
                size="sm"
                className={submitting ? "animate-spin" : undefined}
              />
            }
          >
            {submitting ? "保存中…" : mode === "ai" ? "解析通知" : "保存为待确认事项"}
          </Button>
        </div>
      </div>
    </Card>
  );
}
