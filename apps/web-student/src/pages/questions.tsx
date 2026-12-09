import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request, type Schemas, tokenStore } from "@xuewei/api-client";
import { Button, Card, CardBody, Icon, Input, SkeletonList, Tag } from "@xuewei/ui";
import {
  ArrowLeft,
  ArrowRight,
  ImagePlus,
  Pencil,
  Plus,
  ScanText,
  Star,
  Trash2,
} from "lucide-react";
import { type FormEvent, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import {
  useAddQuestionToReview,
  useCreateQuestion,
  useDeleteQuestion,
  useOcrQuestionMedia,
  useQuestionDetail,
  useQuestions,
  useUpdateQuestion,
  useUploadQuestionMedia,
} from "../lib/question-hooks";
import { QUESTION_TYPE_LABELS, validateQuestion, validateQuestionImage } from "../lib/questions";
import { parseListInput } from "../lib/review";

/** 错题/好题列表与详情；列表只含文本，选中后加载图片等完整详情。 */
export function QuestionsPage() {
  const [type, setType] = useState<"all" | "wrong" | "good">("all");
  const [courseId, setCourseId] = useState("");
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const questions = useQuestions(type, courseId);
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });

  return (
    <div className="mx-auto flex w-full max-w-4xl flex-col gap-6">
      <Link
        to="/me"
        className="inline-flex w-fit items-center gap-1.5 text-[13px] text-pencil hover:text-ink"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回我的
      </Link>
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="mb-1 text-[13px] text-pencil">收藏做错的题和值得再看的好题</p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">错题与好题</h1>
        </div>
        <Button size="sm" onClick={() => setCreating(true)} icon={<Icon icon={Plus} size="sm" />}>
          收藏题目
        </Button>
      </header>

      <div className="flex flex-wrap items-center gap-2">
        <fieldset className="inline-flex rounded-btn border border-line bg-surface p-1">
          <legend className="sr-only">题目类型</legend>
          {(
            [
              ["all", "全部"],
              ["wrong", "错题"],
              ["good", "好题"],
            ] as const
          ).map(([value, label]) => (
            <button
              key={value}
              type="button"
              aria-pressed={type === value}
              onClick={() => setType(value)}
              className={`h-8 rounded-btn px-3 text-[12px] ${type === value ? "bg-row-hover font-semibold text-ink" : "text-pencil hover:text-ink"}`}
            >
              {label}
            </button>
          ))}
        </fieldset>
        <select
          aria-label="按课程筛选题目"
          value={courseId}
          onChange={(event) => setCourseId(event.target.value)}
          className="h-9 rounded-btn border border-line-strong bg-surface px-3 text-[12px] text-ink"
        >
          <option value="">全部课程</option>
          {courses.data?.map((course) => (
            <option key={course.id} value={course.id}>
              {course.name}
            </option>
          ))}
        </select>
      </div>

      {creating ? (
        <QuestionForm
          courses={courses.data ?? []}
          defaultType={type === "good" ? "good" : "wrong"}
          onCancel={() => setCreating(false)}
          onSaved={(question) => {
            setCreating(false);
            setSelectedId(question.id);
          }}
        />
      ) : null}

      {questions.isLoading ? <SkeletonList rows={4} /> : null}
      {questions.isError ? (
        <PageState
          kind="network"
          embedded
          title="题目暂时没有加载"
          description={friendlyErrorMessage(questions.error)}
          onRetry={() => void questions.refetch()}
        />
      ) : null}
      {questions.data ? (
        <div className="flex flex-col gap-3">
          <p className="text-[11px] text-pencil">
            共 {questions.data.total} 道
            {questions.data.total > questions.data.items.length
              ? `，当前显示前 ${questions.data.items.length} 道`
              : ""}
          </p>
          {questions.data.items.length === 0 ? (
            <Card>
              <CardBody className="py-12 text-center text-[13px] text-pencil">
                还没有题目。可手动输入题干，或在详情中上传图片识别。
              </CardBody>
            </Card>
          ) : null}
          {questions.data.items.map((question) => (
            <button
              key={question.id}
              type="button"
              onClick={() => setSelectedId(question.id)}
              className="rounded-card border border-line bg-surface px-4 py-4 text-left transition-colors hover:border-pen/40 hover:bg-row-hover"
            >
              <span className="mb-2 flex flex-wrap gap-2">
                <Tag tone={question.question_type === "wrong" ? "danger" : "info"}>
                  {QUESTION_TYPE_LABELS[question.question_type] ?? question.question_type}
                </Tag>
                {question.is_favorite ? <Tag tone="warn">收藏</Tag> : null}
                {question.knowledge_points.map((point) => (
                  <Tag key={point} tone="muted">
                    {point}
                  </Tag>
                ))}
              </span>
              <span className="line-clamp-3 whitespace-pre-wrap text-[14px] leading-relaxed text-ink">
                {question.stem || "图片题目，点击查看详情"}
              </span>
              <span className="mt-2 flex items-center gap-1 text-[11px] text-pen">
                查看详情与答案
                <Icon icon={ArrowRight} size="sm" />
              </span>
            </button>
          ))}
        </div>
      ) : null}

      {selectedId ? (
        <QuestionDetail questionId={selectedId} onClose={() => setSelectedId(null)} />
      ) : null}
    </div>
  );
}

/** 题目详情弹层使用原生 dialog，提供焦点圈定和 Escape 关闭。 */
function QuestionDetail({ questionId, onClose }: { questionId: string; onClose: () => void }) {
  const detail = useQuestionDetail(questionId);
  const question = detail.data;
  const [editing, setEditing] = useState(false);
  const addToReview = useAddQuestionToReview(questionId);
  const remove = useDeleteQuestion();
  const dialogRef = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog?.open) dialog?.showModal();
  }, []);

  /** 关闭原生模态后通知页面卸载。 */
  function close() {
    dialogRef.current?.close();
    onClose();
  }

  return (
    <dialog
      ref={dialogRef}
      onClose={close}
      className="fixed inset-x-0 top-[6vh] mx-auto max-h-[88vh] w-[calc(100%-32px)] max-w-3xl overflow-y-auto rounded-card border border-line-strong bg-surface p-0 text-ink"
    >
      <div className="sticky top-0 z-10 flex items-center justify-between border-b border-line bg-surface px-5 py-3">
        <h2 className="text-[15px] font-semibold">
          {question ? (QUESTION_TYPE_LABELS[question.question_type] ?? "题目") : "题目详情"}
        </h2>
        <button
          type="button"
          onClick={close}
          className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover"
          aria-label="关闭题目详情"
        >
          ×
        </button>
      </div>
      <div className="flex flex-col gap-4 p-5">
        {detail.isLoading ? <SkeletonList rows={3} /> : null}
        {detail.isError ? (
          <PageState
            kind="network"
            embedded
            title="题目详情没有加载"
            onRetry={() => void detail.refetch()}
          />
        ) : null}
        {question && !editing ? (
          <>
            <div className="flex flex-wrap gap-2">
              <Tag tone={question.question_type === "wrong" ? "danger" : "info"}>
                {QUESTION_TYPE_LABELS[question.question_type] ?? question.question_type}
              </Tag>
              {question.is_favorite ? <Tag tone="warn">重点收藏</Tag> : null}
              {question.source_exam ? <Tag tone="muted">{question.source_exam}</Tag> : null}
            </div>
            <section>
              <h3 className="mb-2 text-[12px] font-semibold text-pencil">题干</h3>
              <p className="whitespace-pre-wrap text-[15px] leading-[1.85] text-ink">
                {question.stem || "暂无文字题干，可上传图片或 OCR 后确认。"}
              </p>
            </section>
            <section className="rounded-btn bg-paper p-3">
              <h3 className="mb-1 text-[12px] font-semibold text-pencil">答案</h3>
              <p className="whitespace-pre-wrap text-[14px] leading-[1.8] text-ink-soft">
                {question.answer || "未填写答案"}
              </p>
            </section>
            {question.analysis ? (
              <section>
                <h3 className="mb-1 text-[12px] font-semibold text-pencil">解析</h3>
                <p className="whitespace-pre-wrap text-[14px] leading-[1.8] text-ink-soft">
                  {question.analysis}
                </p>
              </section>
            ) : null}
            <QuestionMedia
              questionId={question.id}
              media={question.media ?? []}
              onOcrApplied={(text) => {
                void detail.refetch();
                toast.info("OCR 候选已生成，请点击编辑核对并保存题干");
                return text;
              }}
            />
            <div className="flex flex-wrap justify-end gap-2 border-t border-line-soft pt-4">
              <Button
                size="sm"
                variant="ghost"
                disabled={remove.isPending}
                onClick={() => {
                  if (window.confirm("删除这道题及图片？复习卡不会自动删除。"))
                    remove.mutate(question.id, { onSuccess: onClose });
                }}
              >
                <Icon icon={Trash2} size="sm" />
                删除
              </Button>
              <Button
                size="sm"
                variant="secondary"
                onClick={() => setEditing(true)}
                icon={<Icon icon={Pencil} size="sm" />}
              >
                编辑
              </Button>
              {addToReview.isSuccess ? (
                <Link
                  to="/review"
                  className="inline-flex h-9 items-center rounded-btn bg-pen px-4 text-[13px] font-semibold text-on-pen"
                >
                  去复习
                </Link>
              ) : (
                <Button
                  size="sm"
                  disabled={addToReview.isPending}
                  onClick={() => addToReview.mutate({})}
                  icon={<Icon icon={Star} size="sm" />}
                >
                  加入复习卡
                </Button>
              )}
            </div>
          </>
        ) : null}
        {question && editing ? (
          <QuestionForm
            courses={[]}
            question={question}
            defaultType={question.question_type === "good" ? "good" : "wrong"}
            onCancel={() => setEditing(false)}
            onSaved={() => {
              setEditing(false);
              void detail.refetch();
            }}
          />
        ) : null}
      </div>
    </dialog>
  );
}

/** 图片上传、受保护预览与 OCR 候选确认。 */
function QuestionMedia({
  questionId,
  media,
  onOcrApplied,
}: {
  questionId: string;
  media: Schemas["QuestionMediaOut"][];
  onOcrApplied: (text: string) => string;
}) {
  const uploadMedia = useUploadQuestionMedia(questionId);
  const ocr = useOcrQuestionMedia(questionId);
  const fileRef = useRef<HTMLInputElement>(null);
  const [ocrText, setOcrText] = useState<string | null>(null);

  /** 选择图片后先校验，再上传到当前题目。 */
  function handleFile(file: File | undefined) {
    if (!file) return;
    const error = validateQuestionImage(file);
    if (error) return toast.error(error);
    uploadMedia.mutate(file, {
      onSuccess: () => {
        if (fileRef.current) fileRef.current.value = "";
      },
    });
  }

  return (
    <section className="flex flex-col gap-3 border-t border-line-soft pt-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="text-[12px] font-semibold text-pencil">题目图片</h3>
        <Button
          size="sm"
          variant="secondary"
          disabled={uploadMedia.isPending}
          onClick={() => fileRef.current?.click()}
          icon={<Icon icon={ImagePlus} size="sm" />}
        >
          {uploadMedia.isPending ? "上传中…" : "上传图片"}
        </Button>
        <input
          ref={fileRef}
          type="file"
          accept=".jpg,.jpeg,.png,.webp"
          className="sr-only"
          aria-label="选择题目图片"
          onChange={(event) => handleFile(event.target.files?.[0])}
        />
      </div>
      {media.length === 0 ? (
        <p className="text-[12px] text-pencil">
          支持 JPG、PNG、WebP，单张不超过 10MB；图片仅自己可见。
        </p>
      ) : null}
      <div className="grid gap-3 sm:grid-cols-2">
        {media.map((item) => (
          <MediaPreview
            key={item.id}
            questionId={questionId}
            media={item}
            onOcr={() =>
              ocr.mutate(item.id, { onSuccess: (result) => setOcrText(onOcrApplied(result.text)) })
            }
            ocrPending={ocr.isPending && ocr.variables === item.id}
          />
        ))}
      </div>
      {ocrText !== null ? (
        <label className="text-[12px] text-pencil">
          OCR 候选（尚未覆盖题干，请核对后复制到编辑表单）
          <textarea
            value={ocrText}
            onChange={(event) => setOcrText(event.target.value)}
            rows={5}
            className="mt-1.5 w-full rounded-btn border border-line-strong bg-surface px-3 py-2 text-[13px] leading-relaxed text-ink"
          />
        </label>
      ) : null}
    </section>
  );
}

/** 单张受保护图片；通过 Blob 鉴权下载，不暴露令牌 URL。 */
function MediaPreview({
  questionId,
  media,
  onOcr,
  ocrPending,
}: {
  questionId: string;
  media: Schemas["QuestionMediaOut"];
  onOcr: () => void;
  ocrPending: boolean;
}) {
  const [url, setUrl] = useState<string | null>(null);
  const [error, setError] = useState(false);
  useEffect(() => {
    let objectUrl: string | null = null;
    const controller = new AbortController();
    /** 带访问令牌读取图片并创建本地对象 URL。 */
    async function load() {
      try {
        const tokens = tokenStore.get();
        const response = await fetch(`/api/v1/questions/${questionId}/media/${media.id}/download`, {
          headers: tokens ? { Authorization: `Bearer ${tokens.accessToken}` } : undefined,
          signal: controller.signal,
        });
        if (!response.ok) throw new Error("图片读取失败");
        objectUrl = URL.createObjectURL(await response.blob());
        setUrl(objectUrl);
      } catch (caught) {
        if ((caught as Error).name !== "AbortError") setError(true);
      }
    }
    void load();
    return () => {
      controller.abort();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [media.id, questionId]);

  return (
    <figure className="overflow-hidden rounded-btn border border-line">
      {url ? (
        <img src={url} alt="题目图片" className="max-h-72 w-full object-contain bg-paper" />
      ) : (
        <div className="flex h-28 items-center justify-center text-[12px] text-pencil">
          {error ? "图片读取失败" : "图片加载中…"}
        </div>
      )}
      <figcaption className="flex items-center justify-between gap-2 px-2 py-2">
        <span className="text-[11px] text-pencil">{Math.round(media.size_bytes / 1024)} KB</span>
        <button
          type="button"
          onClick={onOcr}
          disabled={ocrPending}
          className="inline-flex items-center gap-1 text-[11px] font-medium text-pen disabled:opacity-45"
        >
          <Icon icon={ScanText} size="sm" />
          {ocrPending ? "识别中…" : "识别文字"}
        </button>
      </figcaption>
    </figure>
  );
}

/** 新建/编辑题目；课程只在新建时选择，避免编辑弹层重复拉课程。 */
function QuestionForm({
  question,
  courses,
  defaultType,
  onCancel,
  onSaved,
}: {
  question?: Schemas["QuestionOut"];
  courses: Schemas["CourseOut"][];
  defaultType: "wrong" | "good";
  onCancel: () => void;
  onSaved: (question: Schemas["QuestionOut"]) => void;
}) {
  const create = useCreateQuestion();
  const update = useUpdateQuestion(question?.id ?? "");
  const [type, setType] = useState<"wrong" | "good">(
    question?.question_type === "good" ? "good" : defaultType,
  );
  const [courseId, setCourseId] = useState(question?.course_id ?? "");
  const [stem, setStem] = useState(question?.stem ?? "");
  const [answer, setAnswer] = useState(question?.answer ?? "");
  const [analysis, setAnalysis] = useState(question?.analysis ?? "");
  const [sourceExam, setSourceExam] = useState(question?.source_exam ?? "");
  const [points, setPoints] = useState(question?.knowledge_points.join("，") ?? "");
  const [tags, setTags] = useState(question?.tags.join("，") ?? "");
  const [favorite, setFavorite] = useState(question?.is_favorite ?? false);
  const [error, setError] = useState<string | null>(null);

  /** 校验并保存文本题目。 */
  function submit(event: FormEvent) {
    event.preventDefault();
    const validation = validateQuestion(stem, answer, analysis);
    if (validation) return setError(validation);
    setError(null);
    const payload = {
      question_type: type,
      stem: stem.trim(),
      answer: answer.trim() || null,
      analysis: analysis.trim() || null,
      source_exam: sourceExam.trim() || null,
      knowledge_points: parseListInput(points),
      tags: parseListInput(tags),
      is_favorite: favorite,
    };
    if (question) {
      update.mutate(payload, { onSuccess: onSaved });
    } else {
      create.mutate({ ...payload, course_id: courseId || null }, { onSuccess: onSaved });
    }
  }

  return (
    <form onSubmit={submit} className="flex flex-col gap-3 rounded-btn border border-pen/25 p-3">
      <div className="flex flex-wrap gap-3">
        <label className="text-[12px] text-pencil">
          类型
          <select
            value={type}
            onChange={(e) => setType(e.target.value as "wrong" | "good")}
            className="mt-1.5 h-10 rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink"
          >
            <option value="wrong">错题</option>
            <option value="good">好题</option>
          </select>
        </label>
        {!question ? (
          <label className="min-w-40 flex-1 text-[12px] text-pencil">
            课程（可选）
            <select
              value={courseId}
              onChange={(e) => setCourseId(e.target.value)}
              className="mt-1.5 h-10 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink"
            >
              <option value="">不关联课程</option>
              {courses.map((course) => (
                <option key={course.id} value={course.id}>
                  {course.name}
                </option>
              ))}
            </select>
          </label>
        ) : null}
        <label htmlFor="question-source-exam" className="min-w-40 flex-1 text-[12px] text-pencil">
          来源考试/试卷（可选）
          <Input
            id="question-source-exam"
            className="mt-1.5"
            value={sourceExam}
            onChange={(e) => setSourceExam(e.target.value)}
            maxLength={200}
          />
        </label>
      </div>
      <label htmlFor="question-stem" className="text-[12px] text-pencil">
        题干
        <textarea
          id="question-stem"
          value={stem}
          onChange={(e) => setStem(e.target.value)}
          rows={4}
          maxLength={20000}
          className="mt-1.5 w-full resize-y rounded-btn border border-line-strong bg-surface px-3 py-2 text-[13px] leading-relaxed text-ink"
          placeholder="粘贴题干；图片题也可先保存后上传图片"
        />
      </label>
      <label htmlFor="question-answer" className="text-[12px] text-pencil">
        答案
        <textarea
          id="question-answer"
          value={answer}
          onChange={(e) => setAnswer(e.target.value)}
          rows={3}
          maxLength={20000}
          className="mt-1.5 w-full resize-y rounded-btn border border-line-strong bg-surface px-3 py-2 text-[13px] leading-relaxed text-ink"
        />
      </label>
      <label htmlFor="question-analysis" className="text-[12px] text-pencil">
        解析（可选）
        <textarea
          id="question-analysis"
          value={analysis}
          onChange={(e) => setAnalysis(e.target.value)}
          rows={3}
          maxLength={20000}
          className="mt-1.5 w-full resize-y rounded-btn border border-line-strong bg-surface px-3 py-2 text-[13px] leading-relaxed text-ink"
        />
      </label>
      <div className="grid gap-3 sm:grid-cols-2">
        <label htmlFor="question-points" className="text-[12px] text-pencil">
          知识点（逗号分隔）
          <Input
            id="question-points"
            className="mt-1.5"
            value={points}
            onChange={(e) => setPoints(e.target.value)}
          />
        </label>
        <label htmlFor="question-tags" className="text-[12px] text-pencil">
          标签（逗号分隔）
          <Input
            id="question-tags"
            className="mt-1.5"
            value={tags}
            onChange={(e) => setTags(e.target.value)}
          />
        </label>
      </div>
      <label className="flex items-center gap-2 text-[12px] text-pencil">
        <input
          type="checkbox"
          checked={favorite}
          onChange={(e) => setFavorite(e.target.checked)}
          className="h-4 w-4 accent-[#2F5BEA]"
        />
        重点收藏
      </label>
      {error ? (
        <p role="alert" className="text-[12px] text-redpen">
          {error}
        </p>
      ) : null}
      <div className="flex justify-end gap-2">
        <Button type="button" size="sm" variant="ghost" onClick={onCancel}>
          取消
        </Button>
        <Button type="submit" size="sm" disabled={create.isPending || update.isPending}>
          {create.isPending || update.isPending ? "保存中…" : "保存题目"}
        </Button>
      </div>
    </form>
  );
}
