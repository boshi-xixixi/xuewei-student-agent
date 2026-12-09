import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate } from "@tanstack/react-router";
import { request, type Schemas, upload } from "@xuewei/api-client";
import { Button, Card, CardBody, CardHeader, Icon, Input, Tag } from "@xuewei/ui";
import {
  ArrowLeft,
  CalendarDays,
  ImagePlus,
  Info,
  LoaderCircle,
  Plus,
  ScanText,
  Trash2,
} from "lucide-react";
import { type ChangeEvent, type FormEvent, useRef, useState } from "react";
import { toast } from "sonner";

/** 课表图片大小上限：10MB，与识别接口约束一致 */
const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
/** 支持的课表图片类型；部分系统会给 JPG 空 MIME，因此同时检查扩展名 */
const ACCEPTED_IMAGE_TYPES = new Set(["image/jpeg", "image/jpg", "image/png", "image/webp"]);
const ACCEPTED_IMAGE_EXTENSIONS = /\.(jpe?g|png|webp)$/i;
/** 导入时统一使用钢笔蓝，不沿用识别结果里可能缺失的展示配置 */
const DEFAULT_COURSE_COLOR = "#2F5BEA";
const WEEKDAY_OPTIONS = [
  { value: 1, label: "周一" },
  { value: 2, label: "周二" },
  { value: 3, label: "周三" },
  { value: 4, label: "周四" },
  { value: 5, label: "周五" },
  { value: 6, label: "周六" },
  { value: 7, label: "周日" },
] as const;
const WEEK_TYPE_OPTIONS = [
  { value: "all", label: "每周" },
  { value: "odd", label: "单周" },
  { value: "even", label: "双周" },
] as const;
/** 与后端 SessionCreate 的节次范围保持一致 */
const MIN_PERIOD = 1;
const MAX_PERIOD = 20;
/** 原生 select 与输入框共用同一套视觉尺寸 */
const FIELD_CLASS =
  "h-9 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink focus:border-pen focus:outline-none disabled:opacity-55";

/** 本地编辑用课次：允许暂存空值，提交前统一校验并转回数字 */
interface SessionDraft
  extends Omit<Schemas["SessionCreate"], "weekday" | "period_start" | "period_end"> {
  client_id: string;
  weekday: number | "";
  period_start: number | "";
  period_end: number | "";
}

/** 本地编辑用课程：除课次数字可暂空外，其余字段沿用真实 BulkCourseInput */
interface CourseDraft extends Omit<Schemas["BulkCourseInput"], "sessions"> {
  client_id: string;
  sessions: SessionDraft[];
}

/** 仅用于 React 列表 key，不进入提交给后端的请求体 */
let draftSequence = 0;

/**
 * 生成稳定的本地草稿标识。
 */
function nextDraftId(prefix: string): string {
  draftSequence += 1;
  return `${prefix}-${Date.now()}-${draftSequence}`;
}

/**
 * 把接口中的数字字段安全地转成输入框草稿值。
 */
function toDraftNumber(value: unknown): number | "" {
  if (value === null || value === undefined || value === "") return "";
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : "";
}

/**
 * 创建一节空白课次；星期与节次留空，避免替用户臆造上课安排。
 */
function createEmptySession(): SessionDraft {
  return {
    client_id: nextDraftId("session"),
    weekday: "",
    period_start: "",
    period_end: "",
    start_time: null,
    end_time: null,
    week_type: "all",
    valid_from_week: 1,
    valid_to_week: null,
    room_override: null,
  };
}

/**
 * 创建一门空白课程。
 */
function createEmptyCourse(semesterId: string): CourseDraft {
  return {
    client_id: nextDraftId("course"),
    semester_id: semesterId,
    name: "",
    teacher: "",
    room: "",
    color: DEFAULT_COURSE_COLOR,
    recording_enabled: false,
    sessions: [],
  };
}

/**
 * 将识别候选转换为可编辑草稿，同时保留时间、周次、覆盖教室等其他字段。
 */
function toCourseDraft(course: Schemas["BulkCourseInput"]): CourseDraft {
  return {
    ...course,
    client_id: nextDraftId("course"),
    color: course.color || DEFAULT_COURSE_COLOR,
    recording_enabled: course.recording_enabled ?? false,
    sessions: (course.sessions ?? []).map((session) => ({
      ...session,
      client_id: nextDraftId("session"),
      weekday: toDraftNumber(session.weekday),
      period_start: toDraftNumber(session.period_start),
      period_end: toDraftNumber(session.period_end),
      week_type: session.week_type ?? "all",
      valid_from_week: session.valid_from_week ?? 1,
    })),
  };
}

/**
 * 生成当地时区的 YYYY-MM-DD，避免 UTC 转换导致周一日期偏移。
 */
function toLocalIsoDate(date: Date): string {
  const year = date.getFullYear();
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

/**
 * 以本周一作为创建学期的开始日期初始值，用户仍可修改。
 */
function currentMondayIso(): string {
  const date = new Date();
  const daysSinceMonday = (date.getDay() + 6) % 7;
  date.setDate(date.getDate() - daysSinceMonday);
  return toLocalIsoDate(date);
}

/**
 * 判断日期字符串是否为真实的周一。
 */
function isMondayDate(value: string): boolean {
  if (!value) return false;
  const date = new Date(`${value}T00:00:00`);
  return !Number.isNaN(date.getTime()) && date.getDay() === 1;
}

/**
 * 将未知异常转换为可展示的真实错误信息。
 */
function errorMessage(error: unknown, fallback: string): string {
  return error instanceof Error ? error.message : fallback;
}

/**
 * 简单展示图片体积，帮助用户确认所选文件。
 */
function formatFileSize(bytes: number): string {
  if (bytes < 1024 * 1024) return `${Math.max(1, Math.round(bytes / 1024))} KB`;
  return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
}

/**
 * 校验全部课程与课次；返回第一条用户可定位的错误。
 */
function validateCourses(courses: CourseDraft[]): string | null {
  if (courses.length === 0) return "请至少添加一门课程，或先识别课表截图";

  for (const [courseIndex, course] of courses.entries()) {
    const courseNumber = courseIndex + 1;
    if (!course.name.trim()) return `第 ${courseNumber} 门课请填写课程名`;

    for (const [sessionIndex, session] of course.sessions.entries()) {
      const sessionLabel = `《${course.name.trim()}》第 ${sessionIndex + 1} 节课`;
      const { weekday, period_start: start, period_end: end } = session;

      if (typeof weekday !== "number" || !Number.isInteger(weekday) || weekday < 1 || weekday > 7) {
        return `${sessionLabel}的星期需为 1–7`;
      }
      if (
        typeof start !== "number" ||
        !Number.isInteger(start) ||
        start < MIN_PERIOD ||
        start > MAX_PERIOD
      ) {
        return `${sessionLabel}的开始节次需为 ${MIN_PERIOD}–${MAX_PERIOD} 的整数`;
      }
      if (
        typeof end !== "number" ||
        !Number.isInteger(end) ||
        end < MIN_PERIOD ||
        end > MAX_PERIOD
      ) {
        return `${sessionLabel}的结束节次需为 ${MIN_PERIOD}–${MAX_PERIOD} 的整数`;
      }
      if (end < start) return `${sessionLabel}的结束节次不能小于开始节次`;
    }
  }

  return null;
}

/**
 * 去掉本地 key 并构造后端导入结构；空文本字段转为 null。
 */
function buildImportCourses(
  courses: CourseDraft[],
  semesterId: string,
): Schemas["BulkCourseInput"][] {
  return courses.map((course) => {
    const { client_id: courseClientId, sessions, ...courseFields } = course;
    void courseClientId;

    return {
      ...courseFields,
      semester_id: semesterId,
      name: course.name.trim(),
      teacher: course.teacher?.trim() || null,
      room: course.room?.trim() || null,
      color: course.color || DEFAULT_COURSE_COLOR,
      recording_enabled: course.recording_enabled ?? false,
      sessions: sessions.map((session) => {
        const {
          client_id: sessionClientId,
          weekday,
          period_start: periodStart,
          period_end: periodEnd,
          ...sessionFields
        } = session;
        void sessionClientId;

        return {
          ...sessionFields,
          weekday: Number(weekday),
          period_start: Number(periodStart),
          period_end: Number(periodEnd),
          week_type: session.week_type ?? "all",
          valid_from_week: session.valid_from_week ?? 1,
          valid_to_week: session.valid_to_week ?? null,
          start_time: session.start_time || null,
          end_time: session.end_time || null,
          room_override: session.room_override?.trim() || null,
        };
      }),
    };
  });
}

/**
 * 导入课表页：先选择真实学期，再通过截图识别或手动方式编辑候选课程，
 * 只有用户点击确认导入后才调用写库接口。
 */
export function TimetableImportPage() {
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const semestersQuery = useQuery({
    queryKey: ["semesters"],
    queryFn: () => request("get", "/api/v1/semesters"),
  });
  const currentSemesterQuery = useQuery({
    queryKey: ["semesters", "current"],
    queryFn: () => request("get", "/api/v1/semesters/current"),
  });

  const [selectedSemesterId, setSelectedSemesterId] = useState("");
  const [courses, setCourses] = useState<CourseDraft[]>([]);
  const [warnings, setWarnings] = useState<string[]>([]);
  const [warningKeys, setWarningKeys] = useState<string[]>([]);
  const [submitError, setSubmitError] = useState<string | null>(null);

  const semesters = semestersQuery.data ?? [];
  const sortedSemesters = [...semesters].sort((a, b) => b.start_date.localeCompare(a.start_date));
  // 用户手动选择优先；否则使用 current 接口结果，再退回到列表中的当前学期或第一项。
  const preferredSemesterId =
    selectedSemesterId ||
    currentSemesterQuery.data?.id ||
    semesters.find((semester) => semester.is_current)?.id ||
    sortedSemesters[0]?.id ||
    "";
  const selectedSemester =
    semesters.find((semester) => semester.id === preferredSemesterId) ?? null;

  const recognize = useMutation({
    mutationFn: ({ semesterId, file }: { semesterId: string; file: File }) => {
      const form = new FormData();
      form.append("semester_id", semesterId);
      form.append("file", file);
      return upload<Schemas["TimetableRecognizeResult"]>("/api/v1/timetable/recognize", form);
    },
    onSuccess: (result) => {
      setCourses((result.candidates ?? []).map(toCourseDraft));
      const nextWarnings = result.warnings ?? [];
      setWarnings(nextWarnings);
      // 同一条警告可能重复出现，用稳定序号区分，避免数组下标直接作为 React key。
      setWarningKeys(nextWarnings.map(() => nextDraftId("warning")));
      setSubmitError(null);
    },
  });

  const importCourses = useMutation({
    mutationFn: (body: Schemas["TimetableImportRequest"]) =>
      request("post", "/api/v1/timetable/import", { body }),
    onSuccess: async (result) => {
      toast.success(`已导入 ${result.course_count} 门课程、${result.session_count} 个课次`);
      // 课表页按周缓存；导入后让所有周数据重新从后端读取。
      await queryClient.invalidateQueries({ queryKey: ["schedule"] });
      await navigate({ to: "/timetable" });
    },
  });

  /**
   * 新增一门空白课程，并清空上一次提交错误。
   */
  function handleAddCourse() {
    if (!selectedSemester) return;
    setCourses((previous) => [...previous, createEmptyCourse(selectedSemester.id)]);
    setSubmitError(null);
  }

  /**
   * 更新指定课程的基础字段，其他课程与原始字段保持不变。
   */
  function updateCourse(courseId: string, patch: Partial<CourseDraft>) {
    setCourses((previous) =>
      previous.map((course) => (course.client_id === courseId ? { ...course, ...patch } : course)),
    );
    setSubmitError(null);
  }

  /**
   * 删除整门课程及其全部课次。
   */
  function removeCourse(courseId: string) {
    setCourses((previous) => previous.filter((course) => course.client_id !== courseId));
    setSubmitError(null);
  }

  /**
   * 为指定课程新增一节空白课次。
   */
  function addSession(courseId: string) {
    setCourses((previous) =>
      previous.map((course) =>
        course.client_id === courseId
          ? { ...course, sessions: [...course.sessions, createEmptySession()] }
          : course,
      ),
    );
    setSubmitError(null);
  }

  /**
   * 更新某节课的星期、节次或单双周类型。
   */
  function updateSession(courseId: string, sessionId: string, patch: Partial<SessionDraft>) {
    setCourses((previous) =>
      previous.map((course) =>
        course.client_id === courseId
          ? {
              ...course,
              sessions: course.sessions.map((session) =>
                session.client_id === sessionId ? { ...session, ...patch } : session,
              ),
            }
          : course,
      ),
    );
    setSubmitError(null);
  }

  /**
   * 删除指定课程中的一节课，不影响其他课次。
   */
  function removeSession(courseId: string, sessionId: string) {
    setCourses((previous) =>
      previous.map((course) =>
        course.client_id === courseId
          ? {
              ...course,
              sessions: course.sessions.filter((session) => session.client_id !== sessionId),
            }
          : course,
      ),
    );
    setSubmitError(null);
  }

  /**
   * 提交前再次校验学期、课程与课次；通过后才构造导入请求。
   */
  function handleImportSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!selectedSemester) {
      setSubmitError("请先选择或创建学期");
      return;
    }
    const validationError = validateCourses(courses);
    if (validationError) {
      setSubmitError(validationError);
      return;
    }

    setSubmitError(null);
    importCourses.mutate({
      semester_id: selectedSemester.id,
      courses: buildImportCourses(courses, selectedSemester.id),
    });
  }

  const busy = recognize.isPending || importCourses.isPending;
  const importError =
    submitError ??
    (importCourses.isError ? errorMessage(importCourses.error, "导入失败，请重试") : null);

  return (
    <div className="flex flex-col gap-6">
      <header className="flex flex-col gap-3">
        <Link
          to="/timetable"
          className="inline-flex w-fit items-center gap-1 text-[12px] font-medium text-pencil transition-colors hover:text-pen"
        >
          <Icon icon={ArrowLeft} size="sm" />
          返回课表
        </Link>
        <div>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">导入课表</h1>
          <p className="mt-1.5 text-[13px] leading-[1.7] text-pencil">
            识别后可校正，确认前不会写入。
          </p>
        </div>
      </header>

      {semestersQuery.isLoading ? (
        <Card>
          <CardBody className="flex items-center gap-2 text-[13px] text-pencil" role="status">
            <Icon icon={LoaderCircle} size="sm" className="animate-spin" />
            正在加载学期…
          </CardBody>
        </Card>
      ) : semestersQuery.isError ? (
        <Card>
          <CardBody className="flex flex-wrap items-center justify-between gap-3">
            <p role="alert" className="text-[13px] text-redpen">
              {errorMessage(semestersQuery.error, "学期加载失败，请重试")}
            </p>
            <Button size="sm" variant="secondary" onClick={() => void semestersQuery.refetch()}>
              重新加载
            </Button>
          </CardBody>
        </Card>
      ) : semesters.length === 0 ? (
        <SemesterCreateForm onCreated={setSelectedSemesterId} />
      ) : (
        <Card>
          <CardBody className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
            <label htmlFor="timetable-semester" className="flex min-w-0 flex-1 flex-col gap-1.5">
              <span className="text-[12px] font-medium text-ink">导入到学期</span>
              <select
                id="timetable-semester"
                className={FIELD_CLASS}
                value={selectedSemester?.id ?? preferredSemesterId}
                disabled={importCourses.isPending}
                onChange={(event) => {
                  setSelectedSemesterId(event.target.value);
                  setSubmitError(null);
                }}
              >
                {sortedSemesters.map((semester) => (
                  <option key={semester.id} value={semester.id}>
                    {semester.name}（{semester.start_date} 至 {semester.end_date}）
                  </option>
                ))}
              </select>
            </label>
            {selectedSemester?.is_current ? <Tag tone="info">当前学期</Tag> : null}
          </CardBody>
        </Card>
      )}

      {selectedSemester ? (
        <>
          <Card>
            <CardHeader icon={<Icon icon={Plus} size="sm" />}>添加课程</CardHeader>
            <CardBody className="grid gap-6 md:grid-cols-2 md:divide-x md:divide-line md:px-0">
              <RecognizePanel
                semesterId={selectedSemester.id}
                pending={recognize.isPending}
                disabled={importCourses.isPending}
                error={recognize.isError ? errorMessage(recognize.error, "识别失败，请重试") : null}
                onRecognize={(file) => recognize.mutate({ semesterId: selectedSemester.id, file })}
              />
              <div className="flex flex-col gap-3 md:px-6">
                <div className="flex items-center gap-2 text-[14px] font-semibold text-ink">
                  <Icon icon={ScanText} size="sm" />
                  手动添加
                </div>
                <p className="text-[12px] leading-[1.7] text-pencil">
                  没有清晰截图，或只需补几节课时，可逐门填写课程、老师、教室和每周课次。
                </p>
                <div>
                  <Button
                    type="button"
                    size="sm"
                    variant="secondary"
                    onClick={handleAddCourse}
                    disabled={busy}
                    icon={<Icon icon={Plus} size="sm" />}
                  >
                    添加空白课程
                  </Button>
                </div>
              </div>
            </CardBody>
          </Card>

          {warnings.length > 0 ? (
            <Card className="border-amber">
              <CardBody className="flex flex-col gap-2">
                <div className="flex items-center gap-2 text-[13px] font-semibold text-ink">
                  <Icon icon={Info} size="sm" />
                  识别提醒
                </div>
                <ul className="flex list-disc flex-col gap-1 pl-5 text-[12px] leading-[1.7] text-pencil">
                  {warnings.map((warning, index) => (
                    <li key={warningKeys[index] ?? warning}>{warning}</li>
                  ))}
                </ul>
              </CardBody>
            </Card>
          ) : null}

          <form onSubmit={handleImportSubmit} noValidate className="flex flex-col gap-4">
            {courses.length > 0 ? (
              <Card>
                <CardHeader
                  icon={<Icon icon={CalendarDays} size="sm" />}
                  extra={
                    <Button
                      type="button"
                      size="sm"
                      variant="ghost"
                      onClick={handleAddCourse}
                      disabled={busy}
                      icon={<Icon icon={Plus} size="sm" />}
                    >
                      新增课程
                    </Button>
                  }
                >
                  核对课程
                  <Tag tone="muted">{courses.length} 门</Tag>
                </CardHeader>
                <CardBody className="flex flex-col gap-6">
                  {courses.map((course, courseIndex) => (
                    <CourseEditor
                      key={course.client_id}
                      course={course}
                      courseIndex={courseIndex}
                      disabled={busy}
                      onUpdate={(patch) => updateCourse(course.client_id, patch)}
                      onRemove={() => removeCourse(course.client_id)}
                      onAddSession={() => addSession(course.client_id)}
                      onUpdateSession={(sessionId, patch) =>
                        updateSession(course.client_id, sessionId, patch)
                      }
                      onRemoveSession={(sessionId) => removeSession(course.client_id, sessionId)}
                    />
                  ))}
                </CardBody>
              </Card>
            ) : (
              <Card>
                <CardBody className="text-[13px] leading-[1.7] text-pencil">
                  还没有待确认课程。识别截图或手动添加后，会在这里显示可校正的课程与课次。
                </CardBody>
              </Card>
            )}

            <div className="flex flex-col gap-3 rounded-card border border-line bg-surface px-4 py-4 sm:px-6">
              <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
                <p className="text-[12px] leading-[1.6] text-pencil">
                  将导入到「{selectedSemester.name}」，提交后由后端一次性校验并写入。
                </p>
                <Button
                  type="submit"
                  className="shrink-0"
                  disabled={busy}
                  icon={
                    <Icon
                      icon={importCourses.isPending ? LoaderCircle : CalendarDays}
                      size="sm"
                      className={importCourses.isPending ? "animate-spin" : undefined}
                    />
                  }
                >
                  {importCourses.isPending ? "正在导入…" : "确认导入"}
                </Button>
              </div>
              {importError ? (
                <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
                  {importError}
                </p>
              ) : null}
            </div>
          </form>
        </>
      ) : null}
    </div>
  );
}

/** 学期创建表单的属性；创建成功后把真实学期 ID 交给页面选中 */
interface SemesterCreateFormProps {
  onCreated: (semesterId: string) => void;
}

/**
 * 没有任何学期时显示的最小创建表单。
 * 不提供虚构学期或默认教学周数，日期与是否当前学期均由用户确认。
 */
function SemesterCreateForm({ onCreated }: SemesterCreateFormProps) {
  const queryClient = useQueryClient();
  const [name, setName] = useState("");
  const [startDate, setStartDate] = useState(currentMondayIso);
  const [endDate, setEndDate] = useState("");
  const [isCurrent, setIsCurrent] = useState(true);
  const [formError, setFormError] = useState<string | null>(null);

  const createSemester = useMutation({
    mutationFn: (body: Schemas["SemesterCreate"]) => request("post", "/api/v1/semesters", { body }),
    onSuccess: async (created) => {
      // 先写入缓存，保证列表刷新期间也能立即选中新学期。
      queryClient.setQueryData<Schemas["SemesterOut"][]>(["semesters"], (previous) =>
        previous ? [created, ...previous] : [created],
      );
      if (created.is_current) {
        queryClient.setQueryData<Schemas["SemesterOut"] | null>(["semesters", "current"], created);
      }
      await queryClient.invalidateQueries({ queryKey: ["semesters"] });
      onCreated(created.id);
      toast.success("学期已创建");
    },
  });

  /**
   * 校验最小学期字段及周一锚点后提交创建。
   */
  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const trimmedName = name.trim();
    if (!trimmedName) {
      setFormError("请填写学期名称");
      return;
    }
    if (!startDate || !endDate) {
      setFormError("请选择第一周周一和结束日期");
      return;
    }
    if (!isMondayDate(startDate)) {
      setFormError("开始日期必须是第一周的周一");
      return;
    }
    if (endDate < startDate) {
      setFormError("结束日期不能早于开始日期");
      return;
    }

    setFormError(null);
    createSemester.mutate({
      name: trimmedName,
      start_date: startDate,
      end_date: endDate,
      is_current: isCurrent,
    });
  }

  const shownError =
    formError ??
    (createSemester.isError ? errorMessage(createSemester.error, "学期创建失败，请重试") : null);

  return (
    <Card>
      <CardHeader icon={<Icon icon={CalendarDays} size="sm" />}>先创建学期</CardHeader>
      <CardBody>
        <form onSubmit={handleSubmit} className="flex flex-col gap-4">
          <p className="text-[12px] leading-[1.7] text-pencil">
            还没有学期。开始日期必须是第一周周一，系统会据此计算教学周和单双周。
          </p>
          <div className="grid gap-3 sm:grid-cols-3">
            <label htmlFor="semester-name" className="flex flex-col gap-1.5">
              <span className="text-[12px] font-medium text-ink">学期名称</span>
              <Input
                id="semester-name"
                value={name}
                onChange={(event) => {
                  setName(event.target.value);
                  setFormError(null);
                }}
                maxLength={120}
                placeholder="例如：2026 秋季学期"
                disabled={createSemester.isPending}
                required
              />
            </label>
            <label htmlFor="semester-start" className="flex flex-col gap-1.5">
              <span className="text-[12px] font-medium text-ink">第一周周一</span>
              <Input
                id="semester-start"
                type="date"
                value={startDate}
                onChange={(event) => {
                  setStartDate(event.target.value);
                  setFormError(null);
                }}
                disabled={createSemester.isPending}
                required
              />
            </label>
            <label htmlFor="semester-end" className="flex flex-col gap-1.5">
              <span className="text-[12px] font-medium text-ink">结束日期</span>
              <Input
                id="semester-end"
                type="date"
                value={endDate}
                min={startDate || undefined}
                onChange={(event) => {
                  setEndDate(event.target.value);
                  setFormError(null);
                }}
                disabled={createSemester.isPending}
                required
              />
            </label>
          </div>
          <label className="flex w-fit cursor-pointer items-center gap-2 text-[12px] text-ink">
            <input
              type="checkbox"
              className="h-4 w-4 accent-pen"
              checked={isCurrent}
              onChange={(event) => setIsCurrent(event.target.checked)}
              disabled={createSemester.isPending}
            />
            设为当前学期
          </label>
          {shownError ? (
            <p role="alert" className="text-[12px] text-redpen">
              {shownError}
            </p>
          ) : null}
          <div className="flex justify-end">
            <Button
              type="submit"
              size="sm"
              disabled={createSemester.isPending}
              icon={
                <Icon
                  icon={createSemester.isPending ? LoaderCircle : CalendarDays}
                  size="sm"
                  className={createSemester.isPending ? "animate-spin" : undefined}
                />
              }
            >
              {createSemester.isPending ? "创建中…" : "创建并继续"}
            </Button>
          </div>
        </form>
      </CardBody>
    </Card>
  );
}

/** 截图识别面板属性 */
interface RecognizePanelProps {
  semesterId: string;
  pending: boolean;
  disabled: boolean;
  error: string | null;
  onRecognize: (file: File) => void;
}

/**
 * 选择并校验 JPG/PNG/WebP 课表截图，再交给识别接口生成候选。
 */
function RecognizePanel({
  semesterId,
  pending,
  disabled,
  error,
  onRecognize,
}: RecognizePanelProps) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [file, setFile] = useState<File | null>(null);
  const [fileError, setFileError] = useState<string | null>(null);

  /**
   * 检查图片类型和大小；清空 input 的值，确保再次选择同一文件也能触发 change。
   */
  function handleFileChange(event: ChangeEvent<HTMLInputElement>) {
    const selected = event.target.files?.[0] ?? null;
    event.target.value = "";
    setFileError(null);
    if (!selected) return;

    const hasAcceptedType = ACCEPTED_IMAGE_TYPES.has(selected.type.toLowerCase());
    const hasAcceptedExtension = ACCEPTED_IMAGE_EXTENSIONS.test(selected.name);
    if (!hasAcceptedType && !hasAcceptedExtension) {
      setFile(null);
      setFileError("仅支持 JPG、PNG、WebP 图片");
      return;
    }
    if (selected.size > MAX_IMAGE_BYTES) {
      setFile(null);
      setFileError("图片不能超过 10MB");
      return;
    }
    if (selected.size === 0) {
      setFile(null);
      setFileError("图片内容为空，请重新选择");
      return;
    }
    setFile(selected);
  }

  return (
    <div className="flex flex-col gap-3 px-4 sm:px-6 md:pl-0 md:pr-6">
      <div className="flex items-center gap-2 text-[14px] font-semibold text-ink">
        <Icon icon={ImagePlus} size="sm" />
        上传截图 OCR
      </div>
      <p className="text-[12px] leading-[1.7] text-pencil">
        支持 JPG、PNG、WebP，单张不超过
        10MB。识别结果只作为候选，不会直接写入课表。请仅上传本人有权使用的截图，并注意遮挡无关同学的个人信息。
      </p>
      <input
        ref={inputRef}
        type="file"
        accept=".jpg,.jpeg,.png,.webp,image/jpeg,image/png,image/webp"
        onChange={handleFileChange}
        className="sr-only"
        aria-label="选择课表截图"
        disabled={pending || disabled}
      />
      <div className="flex flex-wrap items-center gap-2">
        <Button
          type="button"
          size="sm"
          variant="secondary"
          onClick={() => inputRef.current?.click()}
          disabled={pending || disabled}
        >
          {file ? "重新选择图片" : "选择图片"}
        </Button>
        <Button
          type="button"
          size="sm"
          onClick={() => file && onRecognize(file)}
          disabled={!file || pending || disabled || !semesterId}
          icon={
            <Icon
              icon={pending ? LoaderCircle : ScanText}
              size="sm"
              className={pending ? "animate-spin" : undefined}
            />
          }
        >
          {pending ? "识别中…" : "开始识别"}
        </Button>
      </div>
      {file ? (
        <p className="truncate text-[12px] text-pencil" title={file.name}>
          已选择：{file.name} · {formatFileSize(file.size)}
        </p>
      ) : null}
      {fileError || error ? (
        <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
          {fileError ?? error}
        </p>
      ) : null}
    </div>
  );
}

/** 单门课程编辑器属性 */
interface CourseEditorProps {
  course: CourseDraft;
  courseIndex: number;
  disabled: boolean;
  onUpdate: (patch: Partial<CourseDraft>) => void;
  onRemove: () => void;
  onAddSession: () => void;
  onUpdateSession: (sessionId: string, patch: Partial<SessionDraft>) => void;
  onRemoveSession: (sessionId: string) => void;
}

/**
 * 单门课程编辑器：维护课程基础信息及其全部课次。
 */
function CourseEditor({
  course,
  courseIndex,
  disabled,
  onUpdate,
  onRemove,
  onAddSession,
  onUpdateSession,
  onRemoveSession,
}: CourseEditorProps) {
  return (
    <section className="flex flex-col gap-4" aria-label={`第 ${courseIndex + 1} 门课程`}>
      <div className="flex items-start justify-between gap-3">
        <div className="flex min-w-0 items-center gap-2">
          <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-tag bg-pen-soft text-[11px] font-semibold text-pen">
            {courseIndex + 1}
          </span>
          <h3 className="truncate text-[14px] font-semibold text-ink">
            {course.name.trim() || "未命名课程"}
          </h3>
          <Tag tone="muted">{course.sessions.length} 节课</Tag>
        </div>
        <Button
          type="button"
          size="sm"
          variant="ghost"
          className="shrink-0 text-pencil hover:text-redpen"
          onClick={onRemove}
          disabled={disabled}
          aria-label={`移除第 ${courseIndex + 1} 门课程`}
          icon={<Icon icon={Trash2} size="sm" />}
        >
          <span className="hidden sm:inline">移除课程</span>
        </Button>
      </div>

      <div className="grid gap-3 sm:grid-cols-3">
        <label htmlFor={`${course.client_id}-name`} className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">课程名</span>
          <Input
            id={`${course.client_id}-name`}
            value={course.name}
            onChange={(event) => onUpdate({ name: event.target.value })}
            maxLength={160}
            placeholder="例如：高等数学"
            disabled={disabled}
            required
          />
        </label>
        <label htmlFor={`${course.client_id}-teacher`} className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">老师</span>
          <Input
            id={`${course.client_id}-teacher`}
            value={course.teacher ?? ""}
            onChange={(event) => onUpdate({ teacher: event.target.value })}
            maxLength={120}
            placeholder="可选"
            disabled={disabled}
          />
        </label>
        <label htmlFor={`${course.client_id}-room`} className="flex flex-col gap-1.5">
          <span className="text-[12px] font-medium text-ink">教室</span>
          <Input
            id={`${course.client_id}-room`}
            value={course.room ?? ""}
            onChange={(event) => onUpdate({ room: event.target.value })}
            maxLength={120}
            placeholder="可选"
            disabled={disabled}
          />
        </label>
      </div>

      <div className="flex flex-col gap-3 border-t border-line-soft pt-4">
        {course.sessions.length === 0 ? (
          <p className="text-[12px] text-pencil">尚未添加课次；也可以只保存课程信息。</p>
        ) : null}

        {course.sessions.map((session, sessionIndex) => (
          <div
            key={session.client_id}
            className="grid gap-3 rounded-btn bg-paper p-3 sm:grid-cols-[minmax(96px,1fr)_86px_86px_104px_auto] sm:items-end"
          >
            <label className="flex flex-col gap-1.5">
              <span className="text-[11px] font-medium text-pencil">星期</span>
              <select
                className={FIELD_CLASS}
                value={session.weekday}
                disabled={disabled}
                onChange={(event) =>
                  onUpdateSession(session.client_id, {
                    weekday: event.target.value === "" ? "" : Number(event.target.value),
                  })
                }
                aria-label={`${course.name || `第 ${courseIndex + 1} 门课程`}第 ${sessionIndex + 1} 节课星期`}
              >
                <option value="" disabled>
                  请选择
                </option>
                {WEEKDAY_OPTIONS.map((weekday) => (
                  <option key={weekday.value} value={weekday.value}>
                    {weekday.label}
                  </option>
                ))}
              </select>
            </label>
            <label htmlFor={`${session.client_id}-start`} className="flex flex-col gap-1.5">
              <span className="text-[11px] font-medium text-pencil">开始节次</span>
              <Input
                id={`${session.client_id}-start`}
                type="number"
                min={MIN_PERIOD}
                max={MAX_PERIOD}
                step={1}
                value={session.period_start}
                disabled={disabled}
                onChange={(event) =>
                  onUpdateSession(session.client_id, {
                    period_start: event.target.value === "" ? "" : Number(event.target.value),
                  })
                }
                aria-label={`第 ${sessionIndex + 1} 节课开始节次`}
                placeholder="如 1"
              />
            </label>
            <label htmlFor={`${session.client_id}-end`} className="flex flex-col gap-1.5">
              <span className="text-[11px] font-medium text-pencil">结束节次</span>
              <Input
                id={`${session.client_id}-end`}
                type="number"
                min={MIN_PERIOD}
                max={MAX_PERIOD}
                step={1}
                value={session.period_end}
                disabled={disabled}
                onChange={(event) =>
                  onUpdateSession(session.client_id, {
                    period_end: event.target.value === "" ? "" : Number(event.target.value),
                  })
                }
                aria-label={`第 ${sessionIndex + 1} 节课结束节次`}
                placeholder="如 2"
              />
            </label>
            <label className="flex flex-col gap-1.5">
              <span className="text-[11px] font-medium text-pencil">周次</span>
              <select
                className={FIELD_CLASS}
                value={session.week_type}
                disabled={disabled}
                onChange={(event) =>
                  onUpdateSession(session.client_id, {
                    week_type: event.target.value as Schemas["SessionCreate"]["week_type"],
                  })
                }
                aria-label={`第 ${sessionIndex + 1} 节课单双周`}
              >
                {WEEK_TYPE_OPTIONS.map((weekType) => (
                  <option key={weekType.value} value={weekType.value}>
                    {weekType.label}
                  </option>
                ))}
              </select>
            </label>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              className="w-fit px-2 text-pencil hover:text-redpen sm:w-9 sm:px-0"
              disabled={disabled}
              onClick={() => onRemoveSession(session.client_id)}
              aria-label={`删除${course.name || `第 ${courseIndex + 1} 门课程`}的第 ${sessionIndex + 1} 节课`}
              icon={<Icon icon={Trash2} size="sm" />}
            >
              <span className="sm:hidden">删除本节</span>
            </Button>
          </div>
        ))}

        <div>
          <Button
            type="button"
            size="sm"
            variant="ghost"
            disabled={disabled}
            onClick={onAddSession}
            icon={<Icon icon={Plus} size="sm" />}
          >
            添加课次
          </Button>
        </div>
      </div>
    </section>
  );
}
