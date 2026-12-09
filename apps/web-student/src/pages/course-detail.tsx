import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useParams, useSearch } from "@tanstack/react-router";
import { request, type Schemas, tokenStore, upload } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardBody,
  CardHeader,
  EmptyState,
  Icon,
  SkeletonList,
  Tag,
} from "@xuewei/ui";
import {
  ArrowLeft,
  ArrowRight,
  Download,
  FileText,
  LoaderCircle,
  MessageSquareText,
  Paperclip,
  RotateCcw,
  SendHorizontal,
  Trash2,
  Upload,
} from "lucide-react";
import { type ChangeEvent, type FormEvent, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { ExamsPanel, GradesPanel } from "../components/academic-panels";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import { COURSE_TABS, type CourseTab, parseCourseTab } from "../lib/course-tabs";
import { formatDateTime } from "../lib/format";
import { formatBytes } from "../lib/format-bytes";

/** 资料大小上限 50MB，与后端 max_material_upload_mb 默认值一致 */
const MAX_MATERIAL_BYTES = 50 * 1024 * 1024;
/** 允许的扩展名，与后端白名单保持一致 */
const ALLOWED_EXTENSION = /\.(pdf|doc|docx|ppt|pptx|xls|xlsx|txt|md|png|jpe?g|webp)$/i;

/** 课程页签的中文文案；未知 tab 已在路由层回退为资料。 */
const COURSE_TAB_LABELS: Record<CourseTab, string> = {
  materials: "资料",
  qa: "问答",
  minutes: "纪要",
  todos: "待办",
  exams: "考试",
  grades: "成绩",
};

/** 资料解析状态对应的中文说明与标签色调；失败不等于文件不能下载。 */
const MATERIAL_STATUS: Record<
  Schemas["MaterialOut"]["parse_status"],
  { label: string; tone: "muted" | "info" | "danger" }
> = {
  uploaded: { label: "待解析", tone: "muted" },
  parsing: { label: "解析中", tone: "info" },
  ready: { label: "可检索", tone: "info" },
  failed: { label: "未建立索引", tone: "danger" },
};

/** 把后端解析错误码转换为可操作提示，未知错误保留后端原文便于反馈排查。 */
function materialErrorText(material: Schemas["MaterialOut"]): string {
  const raw = material.parse_error ?? "";
  if (raw.startsWith("OCR_NOT_IMPLEMENTED")) {
    return "当前环境暂未启用图片 OCR，可上传带文字层的 PDF / TXT，或稍后重试。";
  }
  if (raw.startsWith("OCR_REQUIRED")) {
    return "扫描版 PDF 没有文字层，可点“重试解析”尝试 OCR，或上传更清晰的版本。";
  }
  if (raw.startsWith("LEGACY_OFFICE_NOT_SUPPORTED")) {
    return "旧版 Office 文件转换失败，可重试，或另存为 DOCX / PPTX / XLSX 后上传。";
  }
  return raw.split(": ").slice(1).join(": ") || "正文提取或索引失败，可重试；原文件仍可下载。";
}

/**
 * 课程详情：资料、问答、纪要、待办、考试和成绩通过 URL 页签切换。
 * material/exam/grade 查询参数用于从全局搜索定位具体记录。
 */
export function CourseDetailPage() {
  const { courseId } = useParams({ from: "/app/courses/$courseId" });
  const search = useSearch({ strict: false });
  const navigate = useNavigate();
  const activeTab = parseCourseTab(search.tab);
  const [visitedState, setVisitedState] = useState<{
    courseId: string;
    tabs: ReadonlySet<CourseTab>;
  }>(() => ({ courseId, tabs: new Set([activeTab]) }));
  const visitedTabs = visitedState.courseId === courseId ? visitedState.tabs : new Set([activeTab]);
  const tabListRef = useRef<HTMLDivElement>(null);

  // 切换课程后重置页签访问记录；同一课程内则保留已访问页签的内部状态。
  useEffect(() => {
    setVisitedState((previous) => {
      if (previous.courseId !== courseId) return { courseId, tabs: new Set([activeTab]) };
      if (previous.tabs.has(activeTab)) return previous;
      return { courseId, tabs: new Set(previous.tabs).add(activeTab) };
    });
  }, [activeTab, courseId]);

  /** 切换页签时只保留当前定位参数，避免把旧资料或考试 ID 带到其他页签。 */
  function selectTab(tab: CourseTab) {
    setVisitedState((previous) => {
      const current = previous.courseId === courseId ? previous.tabs : new Set([activeTab]);
      return { courseId, tabs: new Set(current).add(tab) };
    });
    void navigate({
      to: "/courses/$courseId",
      params: { courseId },
      search: {
        tab,
        material: tab === "materials" ? search.material : undefined,
        exam: tab === "exams" ? search.exam : undefined,
        grade: tab === "grades" ? search.grade : undefined,
      },
      replace: true,
    });
  }

  /** 左右方向键在页签间移动，Home/End 跳到首尾，符合基础 Tabs 键盘操作。 */
  function handleTabKeyDown(event: React.KeyboardEvent<HTMLButtonElement>, index: number) {
    let nextIndex: number | null = null;
    if (event.key === "ArrowRight") nextIndex = (index + 1) % COURSE_TABS.length;
    if (event.key === "ArrowLeft") {
      nextIndex = (index - 1 + COURSE_TABS.length) % COURSE_TABS.length;
    }
    if (event.key === "Home") nextIndex = 0;
    if (event.key === "End") nextIndex = COURSE_TABS.length - 1;
    if (nextIndex === null) return;
    event.preventDefault();
    const nextTab = COURSE_TABS[nextIndex];
    tabListRef.current
      ?.querySelectorAll<HTMLButtonElement>('[role="tab"]')
      .item(nextIndex)
      ?.focus();
    selectTab(nextTab);
  }

  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });
  const course = courses.data?.find((item) => item.id === courseId);

  if (courses.isLoading) return <SkeletonList rows={5} />;

  if (courses.isError || !course) {
    return (
      <PageState
        kind={courses.isError ? "network" : "missing"}
        embedded
        title={courses.isError ? "课程暂时没有打开" : "找不到这门课程"}
        description={
          courses.isError
            ? friendlyErrorMessage(courses.error)
            : "课程链接可能不完整，或课程已被移除。请返回课程列表重新选择。"
        }
        backTo="/courses"
        backLabel="返回课程列表"
        onRetry={courses.isError ? () => void courses.refetch() : undefined}
        diagnostic={courses.error}
      />
    );
  }

  return (
    <div className="flex flex-col gap-6">
      <Link
        to="/courses"
        className="inline-flex items-center gap-1.5 self-start text-[13px] text-pencil hover:text-ink"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回课程列表
      </Link>

      <header>
        <p className="mb-1 text-[13px] text-pencil">
          {course
            ? `${course.teacher || "老师未填写"} · ${course.room || "教室未填写"}`
            : "课程资料与课堂记忆"}
        </p>
        <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">
          {course?.name ?? "课程详情"}
        </h1>
      </header>

      <Link
        to="/assistant"
        search={{
          q: `${course?.name ?? "这门课"}最近有哪些待办和通知？`,
          courseId,
        }}
        className="flex items-center justify-between gap-3 rounded-card border border-pen/30 bg-pen-soft px-4 py-3 text-[13px] font-medium text-pen"
      >
        <span className="inline-flex items-center gap-2">
          <Icon icon={MessageSquareText} size="sm" />
          问学委：结合课件、待办和通知回答
        </span>
        <Icon icon={ArrowRight} size="sm" />
      </Link>

      <div
        ref={tabListRef}
        role="tablist"
        aria-label="课程内容"
        className="flex gap-1 overflow-x-auto border-b border-line"
      >
        {COURSE_TABS.map((tab, index) => (
          <button
            key={tab}
            id={`course-tab-${tab}`}
            type="button"
            role="tab"
            aria-selected={activeTab === tab}
            aria-controls={`course-panel-${tab}`}
            tabIndex={activeTab === tab ? 0 : -1}
            onClick={() => selectTab(tab)}
            onKeyDown={(event) => handleTabKeyDown(event, index)}
            className={`relative min-h-11 shrink-0 px-3 text-[13px] transition-colors ${
              activeTab === tab ? "font-semibold text-ink" : "text-pencil hover:text-ink"
            }`}
          >
            {COURSE_TAB_LABELS[tab]}
            {activeTab === tab ? (
              <span className="absolute inset-x-3 -bottom-px h-0.5 rounded-full bg-pen" />
            ) : null}
          </button>
        ))}
      </div>

      <div>
        {visitedTabs.has("materials") ? (
          <div
            id="course-panel-materials"
            role="tabpanel"
            aria-labelledby="course-tab-materials"
            hidden={activeTab !== "materials"}
          >
            <MaterialsSection courseId={courseId} highlightMaterialId={search.material} />
          </div>
        ) : null}
        {visitedTabs.has("qa") ? (
          <div
            id="course-panel-qa"
            role="tabpanel"
            aria-labelledby="course-tab-qa"
            hidden={activeTab !== "qa"}
          >
            <CourseQaSection courseId={courseId} />
          </div>
        ) : null}
        {visitedTabs.has("minutes") ? (
          <div
            id="course-panel-minutes"
            role="tabpanel"
            aria-labelledby="course-tab-minutes"
            hidden={activeTab !== "minutes"}
          >
            <CourseMinutesSection courseId={courseId} />
          </div>
        ) : null}
        {visitedTabs.has("todos") ? (
          <div
            id="course-panel-todos"
            role="tabpanel"
            aria-labelledby="course-tab-todos"
            hidden={activeTab !== "todos"}
          >
            <CourseTodosSection courseId={courseId} />
          </div>
        ) : null}
        {visitedTabs.has("exams") ? (
          <div
            id="course-panel-exams"
            role="tabpanel"
            aria-labelledby="course-tab-exams"
            hidden={activeTab !== "exams"}
          >
            <ExamsPanel courseId={courseId} courses={[course]} highlightId={search.exam} />
          </div>
        ) : null}
        {visitedTabs.has("grades") ? (
          <div
            id="course-panel-grades"
            role="tabpanel"
            aria-labelledby="course-tab-grades"
            hidden={activeTab !== "grades"}
          >
            <GradesPanel courseId={courseId} courses={[course]} highlightId={search.grade} />
          </div>
        ) : null}
      </div>
    </div>
  );
}

/**
 * 资料区：选择文件后立即上传；下载走带鉴权的 Blob，不把令牌放进 URL。
 */
function MaterialsSection({
  courseId,
  highlightMaterialId,
}: {
  courseId: string;
  highlightMaterialId?: string;
}) {
  const queryClient = useQueryClient();
  const fileRef = useRef<HTMLInputElement>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [locatedMaterialId, setLocatedMaterialId] = useState<string | null>(null);
  const lastLocatedRef = useRef<string | null>(null);
  // 手动解析或新上传的资料即使创建时间较早，也要持续跟到 ready/failed。
  const [parseRequestedIds, setParseRequestedIds] = useState<ReadonlySet<string>>(new Set());
  const materials = useQuery({
    queryKey: ["courses", courseId, "materials"],
    queryFn: () =>
      request("get", "/api/v1/courses/{course_id}/materials", {
        path: { course_id: courseId },
      }),
    // 新上传资料在两分钟内可能处于排队状态；进入 parsing 后持续轮询，完成或失败即停止。
    refetchInterval: (query) =>
      query.state.data?.some((material) => {
        if (material.parse_status === "parsing") return true;
        const manuallyRequested = parseRequestedIds.has(material.id);
        if (material.parse_status === "ready" || material.parse_status === "failed") {
          return manuallyRequested;
        }
        if (material.parse_status !== "uploaded") return false;
        if (manuallyRequested) return true;
        const createdAt = Date.parse(material.created_at);
        return Number.isFinite(createdAt) && Date.now() - createdAt < 2 * 60 * 1000;
      })
        ? 4000
        : false,
  });

  // 资料加载完成后定位问答命中的文件；同一条链接只自动滚动一次。
  useEffect(() => {
    if (!highlightMaterialId || !materials.data || lastLocatedRef.current === highlightMaterialId) {
      return;
    }
    if (!materials.data.some((material) => material.id === highlightMaterialId)) return;
    lastLocatedRef.current = highlightMaterialId;
    setLocatedMaterialId(highlightMaterialId);
    const frame = window.requestAnimationFrame(() => {
      document
        .getElementById(`material-${highlightMaterialId}`)
        ?.scrollIntoView({ block: "center", behavior: "smooth" });
    });
    return () => window.cancelAnimationFrame(frame);
  }, [highlightMaterialId, materials.data]);

  // 清除高亮的计时器独立于资料轮询，避免列表刷新把计时器清理后留下永久高亮。
  useEffect(() => {
    if (!locatedMaterialId) return;
    const timer = window.setTimeout(() => setLocatedMaterialId(null), 2400);
    return () => window.clearTimeout(timer);
  }, [locatedMaterialId]);

  const parse = useMutation({
    mutationFn: (materialId: string) =>
      request("post", "/api/v1/materials/{material_id}/parse", {
        path: { material_id: materialId },
      }),
    onSuccess: async (material) => {
      setParseRequestedIds((previous) => new Set(previous).add(material.id));
      await queryClient.invalidateQueries({ queryKey: ["courses", courseId, "materials"] });
      toast.success(
        material.parse_status === "ready" ? "课件解析完成" : "已重新提交解析，完成后会显示“可检索”",
      );
    },
    onError: (caught) => {
      setError(friendlyErrorMessage(caught, "解析任务提交失败，请稍后重试"));
    },
  });

  // 手动跟踪的资料到达终态后移除标记，停止轮询；失败原因仍保留在列表中。
  useEffect(() => {
    const terminalIds = materials.data
      ?.filter(
        (material) =>
          (material.parse_status === "ready" || material.parse_status === "failed") &&
          parseRequestedIds.has(material.id),
      )
      .map((material) => material.id);
    if (!terminalIds?.length) return;
    setParseRequestedIds((previous) => {
      const next = new Set(previous);
      for (const id of terminalIds) next.delete(id);
      return next;
    });
  }, [materials.data, parseRequestedIds]);

  const remove = useMutation({
    mutationFn: (materialId: string) =>
      request("delete", "/api/v1/materials/{material_id}", {
        path: { material_id: materialId },
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["courses", courseId, "materials"] });
      toast.success("资料已删除");
    },
    onError: (caught) => toast.error(caught instanceof Error ? caught.message : "删除失败"),
  });

  /** 校验扩展名和大小后上传；成功后刷新列表 */
  async function handleFile(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    if (!ALLOWED_EXTENSION.test(file.name)) {
      setError("仅支持 PDF、Word、PPT、Excel、TXT、Markdown 和图片");
      return;
    }
    if (file.size > MAX_MATERIAL_BYTES) {
      setError("资料不能超过 50MB");
      return;
    }
    setError(null);
    setBusyId("upload");
    try {
      const form = new FormData();
      form.append("file", file);
      await upload(`/api/v1/courses/${courseId}/materials`, form);
      await queryClient.invalidateQueries({ queryKey: ["courses", courseId, "materials"] });
      toast.success("课件已上传，解析完成后就能用于问答");
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "上传失败");
    } finally {
      setBusyId(null);
    }
  }

  /** 下载受保护文件并保留后端返回的原始文件名 */
  async function handleDownload(materialId: string, filename: string) {
    setBusyId(materialId);
    setError(null);
    try {
      const tokens = tokenStore.get();
      const response = await fetch(`/api/v1/materials/${materialId}/download`, {
        headers: tokens ? { Authorization: `Bearer ${tokens.accessToken}` } : undefined,
      });
      if (!response.ok) throw new Error("下载失败，请稍后重试");
      const blob = await response.blob();
      const url = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = url;
      link.download = filename;
      link.click();
      URL.revokeObjectURL(url);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "下载失败");
    } finally {
      setBusyId(null);
    }
  }

  return (
    <Card>
      <CardHeader
        icon={<Icon icon={Paperclip} size="sm" />}
        extra={
          <Button
            size="sm"
            variant="secondary"
            disabled={busyId === "upload"}
            onClick={() => fileRef.current?.click()}
          >
            <Icon
              icon={busyId === "upload" ? LoaderCircle : Upload}
              size="sm"
              className={busyId === "upload" ? "animate-spin" : undefined}
            />
            {busyId === "upload" ? "上传中…" : "上传资料"}
          </Button>
        }
      >
        课程资料
      </CardHeader>
      <CardBody className="flex flex-col gap-3">
        <input
          ref={fileRef}
          type="file"
          className="sr-only"
          onChange={handleFile}
          aria-label="选择课程资料"
          accept=".pdf,.doc,.docx,.ppt,.pptx,.xls,.xlsx,.txt,.md,.png,.jpg,.jpeg,.webp"
        />
        <p className="text-[11px] leading-[1.7] text-pencil">
          请仅上传你有权使用或已取得必要授权的课件、教材和图片，避免上传他人隐私、商业秘密或明显侵权内容。
        </p>
        {materials.isLoading && !materials.data ? <SkeletonList rows={2} /> : null}
        {materials.data && materials.data.length === 0 ? (
          <EmptyState
            icon={<Icon icon={Upload} size="lg" />}
            title="还没有课件"
            description="上传 PDF、Word、PPT、Excel、Markdown 或图片，方便按课程集中查找。资料仅自己可见。"
          />
        ) : null}
        {materials.data?.map((material) => {
          const status = MATERIAL_STATUS[material.parse_status];
          const parsing = material.parse_status === "parsing";
          const reparsing = parse.isPending && parse.variables === material.id;
          return (
            <div
              key={material.id}
              id={`material-${material.id}`}
              className={`flex scroll-mt-24 flex-wrap items-center gap-3 rounded-btn border px-3 py-2.5 transition-colors ${
                locatedMaterialId === material.id ? "border-pen bg-pen-soft" : "border-line"
              }`}
            >
              <span className="flex h-10 w-11 shrink-0 items-center justify-center rounded-btn bg-pen-soft text-[10px] font-bold text-pen">
                {material.original_name.split(".").pop()?.toUpperCase().slice(0, 5) || "FILE"}
              </span>
              <div className="min-w-0 flex-1">
                <p
                  className="truncate text-[14px] font-medium text-ink"
                  title={material.original_name}
                >
                  {material.original_name}
                </p>
                <p className="mt-0.5 text-[12px] text-pencil">
                  {formatBytes(material.size_bytes)} · {formatDateTime(material.created_at)}
                  {material.parse_status === "ready" ? ` · ${material.chunk_count} 个文本块` : ""}
                </p>
              </div>
              <Tag tone={status.tone}>{status.label}</Tag>
              {material.parse_status === "failed" || material.parse_status === "uploaded" ? (
                <button
                  type="button"
                  onClick={() => parse.mutate(material.id)}
                  disabled={parse.isPending || parsing}
                  className="pressable inline-flex h-8 items-center gap-1 rounded-btn px-2 text-[12px] font-medium text-pen hover:bg-pen-soft disabled:opacity-45"
                >
                  <Icon
                    icon={reparsing ? LoaderCircle : RotateCcw}
                    size="sm"
                    className={reparsing ? "animate-spin" : undefined}
                  />
                  {material.parse_status === "failed" ? "重试解析" : "解析"}
                </button>
              ) : null}
              <button
                type="button"
                onClick={() => void handleDownload(material.id, material.original_name)}
                disabled={busyId !== null}
                className="pressable flex h-9 w-9 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-pen disabled:opacity-45"
                aria-label={`下载 ${material.original_name}`}
              >
                <Icon
                  icon={busyId === material.id ? LoaderCircle : Download}
                  size="sm"
                  className={busyId === material.id ? "animate-spin" : undefined}
                />
              </button>
              <button
                type="button"
                onClick={() => {
                  if (
                    window.confirm(`确定删除「${material.original_name}」？文件和记录都会删除。`)
                  ) {
                    remove.mutate(material.id);
                  }
                }}
                disabled={remove.isPending}
                className="pressable flex h-9 w-9 items-center justify-center rounded-btn text-pencil hover:bg-redpen-soft hover:text-redpen disabled:opacity-45"
                aria-label={`删除 ${material.original_name}`}
              >
                <Icon icon={Trash2} size="sm" />
              </button>
              {material.parse_status === "failed" ? (
                <p role="alert" className="w-full text-[12px] leading-[1.6] text-redpen">
                  {materialErrorText(material)}
                </p>
              ) : null}
            </div>
          );
        })}
        {error || materials.isError ? (
          <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
            {error ?? (materials.error instanceof Error ? materials.error.message : "资料加载失败")}
          </p>
        ) : null}
        <p className="text-[11px] leading-[1.6] text-pencil">
          上传成功只代表文件已保存。显示“可检索”后才能用于课件问答；扫描件、图片和旧版 Office
          的解析效果取决于文件清晰度与格式，原文件始终可以下载。
        </p>
      </CardBody>
    </Card>
  );
}

/** 一轮课件问答；来源保留后端返回的资料名、页码与原文，供逐条核对。 */
interface CourseQaExchange {
  id: number;
  question: string;
  answer: string;
  sources: Schemas["CourseQASource"][];
}

/**
 * 课件问答。只在本课程已完成解析的资料中检索，不把通用问答的答案混进来。
 * 每次请求携带本页最近 6 条问答历史；刷新页面后清空，后端不持久化会话。
 */
function CourseQaSection({ courseId }: { courseId: string }) {
  const [question, setQuestion] = useState("");
  const [exchanges, setExchanges] = useState<CourseQaExchange[]>([]);
  const [error, setError] = useState<string | null>(null);
  const nextId = useRef(1);
  const materials = useQuery({
    queryKey: ["courses", courseId, "materials"],
    queryFn: () =>
      request("get", "/api/v1/courses/{course_id}/materials", {
        path: { course_id: courseId },
      }),
  });
  const readyCount = materials.data?.filter((item) => item.parse_status === "ready").length ?? 0;

  const ask = useMutation({
    mutationFn: (payload: { question: string; history: Schemas["AssistantHistoryMessage"][] }) =>
      request("post", "/api/v1/courses/{course_id}/qa", {
        path: { course_id: courseId },
        body: { question: payload.question, history: payload.history },
      }),
    onSuccess: (response, variables) => {
      setExchanges((previous) => [
        ...previous,
        {
          id: nextId.current++,
          question: variables.question,
          answer: response.answer,
          sources: response.sources ?? [],
        },
      ]);
      setQuestion("");
      setError(null);
    },
    onError: (caught) =>
      setError(caught instanceof Error ? caught.message : "课件问答失败，请稍后重试"),
  });

  /** 校验问题长度后提交；历史只包含已经完成的问答，失败请求不进入上下文。 */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const trimmed = question.trim();
    if (trimmed.length < 2 || trimmed.length > 500 || ask.isPending || readyCount === 0) return;
    const history = exchanges
      .flatMap((exchange) => [
        { role: "user" as const, content: exchange.question },
        { role: "assistant" as const, content: exchange.answer },
      ])
      .slice(-6);
    ask.mutate({ question: trimmed, history });
  }

  return (
    <Card>
      <CardHeader icon={<Icon icon={MessageSquareText} size="sm" />}>课件问答</CardHeader>
      <CardBody className="flex flex-col gap-4">
        <p className="text-[12px] leading-[1.65] text-pencil">
          只依据本课程已建立索引的课件回答，并给出资料名、页码和原文。课件里没有依据时会明确说明，不会用通用知识补答。
        </p>

        {exchanges.map((exchange) => (
          <div
            key={exchange.id}
            className="flex flex-col gap-2 border-b border-line-soft pb-4 last:border-b-0 last:pb-0"
          >
            <p className="self-end max-w-[85%] rounded-btn bg-pen px-3.5 py-2 text-[13px] leading-[1.6] text-on-pen">
              {exchange.question}
            </p>
            <div className="rounded-btn bg-paper px-3.5 py-3">
              <p className="whitespace-pre-wrap text-[14px] leading-[1.7] text-ink">
                {exchange.answer}
              </p>
            </div>
            {exchange.sources.length > 0 ? (
              <div className="flex flex-col gap-2">
                <p className="text-[11px] font-semibold text-pencil">
                  原文依据 · {exchange.sources.length}
                </p>
                {exchange.sources.map((source) => (
                  <blockquote
                    key={source.chunk_id}
                    className="rounded-btn border border-line border-l-[3px] border-l-amber bg-surface px-3 py-2"
                  >
                    <footer className="text-[12px] font-medium text-ink">
                      {source.material_name} · 第 {source.page_start}
                      {source.page_end > source.page_start ? `–${source.page_end}` : ""} 页
                    </footer>
                    <p className="mt-1 line-clamp-3 text-[12px] leading-[1.6] text-pencil">
                      {source.quote}
                    </p>
                  </blockquote>
                ))}
              </div>
            ) : null}
          </div>
        ))}

        {materials.isLoading ? <SkeletonList rows={1} /> : null}
        {!materials.isLoading && readyCount === 0 ? (
          <p className="rounded-btn bg-paper px-3 py-2.5 text-[12px] leading-[1.6] text-pencil">
            暂无“可检索”的课件。请先上传带文字层的资料并等待解析完成。
          </p>
        ) : null}

        <form onSubmit={handleSubmit} className="flex items-end gap-2">
          <label htmlFor="course-question" className="sr-only">
            针对本课程课件提问
          </label>
          <textarea
            id="course-question"
            value={question}
            onChange={(event) => setQuestion(event.target.value)}
            maxLength={500}
            rows={2}
            disabled={readyCount === 0 || ask.isPending}
            placeholder={readyCount > 0 ? "例如：第三章的重点是什么？" : "等待课件解析完成后可提问"}
            className="min-h-[52px] flex-1 resize-y rounded-btn border border-line-strong bg-surface px-3 py-2 text-[13px] leading-[1.6] text-ink placeholder:text-pencil focus:border-pen focus:outline-none disabled:opacity-55"
          />
          <Button
            type="submit"
            size="sm"
            disabled={question.trim().length < 2 || ask.isPending || readyCount === 0}
            icon={<Icon icon={ask.isPending ? LoaderCircle : SendHorizontal} size="sm" />}
          >
            {ask.isPending ? "检索中…" : "提问"}
          </Button>
        </form>
        {error ? (
          <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
            {error}
          </p>
        ) : null}
      </CardBody>
    </Card>
  );
}

/**
 * 该课程的录音/纪要。录音列表按 course_id 过滤，点击进入现有纪要详情。
 */
function CourseMinutesSection({ courseId }: { courseId: string }) {
  const recordings = useQuery({
    queryKey: ["recordings", "course", courseId],
    queryFn: () =>
      request("get", "/api/v1/recordings", { query: { course_id: courseId, limit: 50 } }),
  });

  return (
    <Card>
      <CardHeader icon={<Icon icon={FileText} size="sm" />}>课堂纪要</CardHeader>
      <CardBody className="flex flex-col gap-2">
        {recordings.data && recordings.data.length === 0 ? (
          <p className="py-3 text-[13px] text-pencil">这门课还没有录音或纪要。</p>
        ) : null}
        {recordings.data?.map((recording) => (
          <Link
            key={recording.id}
            to="/minutes/$recordingId"
            params={{ recordingId: recording.id }}
            className="flex items-center justify-between gap-3 rounded-btn border border-line px-3 py-2.5 hover:bg-row-hover"
          >
            <span className="min-w-0">
              <span className="block truncate text-[14px] font-medium text-ink">
                {formatDateTime(recording.started_at)} 的录音
              </span>
              <span className="mt-0.5 block text-[12px] text-pencil">状态：{recording.status}</span>
            </span>
            <Icon icon={ArrowRight} size="sm" className="text-pencil" />
          </Link>
        ))}
      </CardBody>
    </Card>
  );
}

/**
 * 该课程相关待办，最多展示 20 条；完整状态在独立“待办”页查看。
 */
function CourseTodosSection({ courseId }: { courseId: string }) {
  const ddls = useQuery({
    queryKey: ["ddls", "course", courseId],
    queryFn: () =>
      request("get", "/api/v1/ddls", {
        query: { course_id: courseId, status: "all", limit: 20 },
      }),
  });

  return (
    <Card>
      <CardHeader
        icon={<Icon icon={FileText} size="sm" />}
        extra={
          <Link
            to="/todos"
            search={{ ddl: undefined, notification: undefined }}
            className="text-[12px] font-medium text-pen"
          >
            全部待办
          </Link>
        }
      >
        相关待办
      </CardHeader>
      <CardBody className="flex flex-col gap-2">
        {ddls.data && ddls.data.length === 0 ? (
          <p className="py-2 text-[13px] text-pencil">这门课暂无待办。</p>
        ) : null}
        {ddls.data?.map((todo) => (
          <div
            key={todo.id}
            className="flex flex-wrap items-center justify-between gap-2 border-b border-line-soft py-2.5 last:border-b-0"
          >
            <Link
              to="/todos/$ddlId"
              params={{ ddlId: todo.id }}
              className="text-[14px] text-ink hover:text-pen"
            >
              {todo.title}
            </Link>
            <Tag
              tone={
                todo.status === "completed"
                  ? "muted"
                  : todo.urgency === "overdue"
                    ? "danger"
                    : "info"
              }
            >
              {todo.remaining_text ?? todo.status}
            </Tag>
          </div>
        ))}
      </CardBody>
    </Card>
  );
}
