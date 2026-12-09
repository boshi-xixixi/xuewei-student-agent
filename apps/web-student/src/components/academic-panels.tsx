import type { Schemas } from "@xuewei/api-client";
import { Button, Card, CardBody, Icon, Input, SkeletonList, Tag } from "@xuewei/ui";
import { CalendarDays, Clock3, MapPin, Pencil, Plus, Trash2 } from "lucide-react";
import { type FormEvent, useEffect, useRef, useState } from "react";
import {
  EXAM_STATUS_LABELS,
  examCountdown,
  formatExamTime,
  fromChinaDateTimeLocal,
  GRADE_TYPE_LABELS,
  resolveDefaultCourseId,
  toChinaDateTimeLocal,
  validateGrade,
} from "../lib/academic";
import {
  useDeleteExam,
  useDeleteGrade,
  useExams,
  useGrades,
  useSaveExam,
  useSaveGrade,
  useSemesters,
} from "../lib/academic-hooks";
import { friendlyErrorMessage, PageState } from "./page-state";

/** 课程内使用时传 courseId；全部学业视图不传，此时可按课程筛选。 */
interface PanelProps {
  courseId?: string;
  courses: Schemas["CourseOut"][];
  /** 全局搜索定位的考试/成绩 ID；命中后滚动并短暂高亮。 */
  highlightId?: string;
}

/** 将后端字符串收窄为考试状态，避免 select 的任意字符串直接进入请求体。 */
const EXAM_STATUSES = ["scheduled", "completed", "cancelled"] as const;
type ExamStatus = (typeof EXAM_STATUSES)[number];

/** 判断未知字符串是否为合法考试状态，异常旧数据回退为待考试。 */
function asExamStatus(value: string): ExamStatus {
  return EXAM_STATUSES.includes(value as ExamStatus) ? (value as ExamStatus) : "scheduled";
}

const FIELD_CLASS =
  "h-10 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink focus:border-pen focus:outline-none";

/**
 * 全局搜索进入课程页后定位目标记录。
 * 同一 ID 只自动滚动一次；高亮两秒后消失，列表后续轮询不会提前清除它。
 */
function useSearchHighlight<T extends { id: string }>(
  highlightId: string | undefined,
  rows: T[] | undefined,
  idPrefix: "exam" | "grade",
): string | null {
  const [locatedId, setLocatedId] = useState<string | null>(null);
  const lastLocatedRef = useRef<string | null>(null);

  useEffect(() => {
    if (!highlightId || lastLocatedRef.current === highlightId) return;
    if (!rows?.some((row) => row.id === highlightId)) return;
    lastLocatedRef.current = highlightId;
    setLocatedId(highlightId);
    const frame = window.requestAnimationFrame(() => {
      document.getElementById(`${idPrefix}-${highlightId}`)?.scrollIntoView({
        block: "center",
        behavior: "smooth",
      });
    });
    return () => window.cancelAnimationFrame(frame);
  }, [highlightId, idPrefix, rows]);

  useEffect(() => {
    if (!locatedId) return;
    const timer = window.setTimeout(() => setLocatedId(null), 2400);
    return () => window.clearTimeout(timer);
  }, [locatedId]);

  return locatedId;
}

/** 考试列表面板，包含真实新增、编辑和删除。 */
export function ExamsPanel({ courseId, courses, highlightId }: PanelProps) {
  const exams = useExams(courseId);
  const [editing, setEditing] = useState<Schemas["ExamOut"] | "new" | null>(null);
  const [courseFilter, setCourseFilter] = useState(courseId ?? "");
  const filtered = (exams.data ?? []).filter(
    (exam) => !courseFilter || exam.course_id === courseFilter,
  );
  const locatedId = useSearchHighlight(highlightId, exams.data, "exam");

  if (exams.isLoading) return <SkeletonList rows={4} />;
  if (exams.isError) {
    return (
      <PageState
        kind="network"
        embedded
        title="考试安排暂时没有加载"
        description={friendlyErrorMessage(exams.error)}
        onRetry={() => void exams.refetch()}
      />
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="text-[12px] text-pencil">
          共 {filtered.length} 场，按考试时间排列；待核对安排不会进入默认提醒。
        </p>
        <div className="flex items-center gap-2">
          {!courseId ? (
            <select
              aria-label="按课程筛选考试"
              value={courseFilter}
              onChange={(event) => setCourseFilter(event.target.value)}
              className={`${FIELD_CLASS} w-auto`}
            >
              <option value="">全部课程</option>
              {courses.map((course) => (
                <option key={course.id} value={course.id}>
                  {course.name}
                </option>
              ))}
            </select>
          ) : null}
          <Button size="sm" onClick={() => setEditing("new")} icon={<Icon icon={Plus} size="sm" />}>
            添加考试
          </Button>
        </div>
      </div>

      {editing ? (
        <ExamForm
          exam={editing === "new" ? undefined : editing}
          defaultCourseId={courseId ?? courseFilter}
          courses={courses}
          onCancel={() => setEditing(null)}
          onSaved={() => setEditing(null)}
        />
      ) : null}

      {filtered.length === 0 ? (
        <Card>
          <CardBody className="py-12 text-center">
            <Icon icon={CalendarDays} size="lg" className="mx-auto mb-3 text-pencil" />
            <p className="text-[14px] font-medium text-ink">还没有考试安排</p>
            <p className="mt-1 text-[12px] text-pencil">
              手动录入时间、地点和座位，临近考试时会显示倒计时。
            </p>
          </CardBody>
        </Card>
      ) : (
        <div className="flex flex-col gap-3">
          {filtered.map((exam) => (
            <ExamRow
              key={exam.id}
              exam={exam}
              located={locatedId === exam.id}
              onEdit={() => setEditing(exam)}
            />
          ))}
        </div>
      )}
    </div>
  );
}

/** 单场考试展示与删除；删除不影响关联成绩。 */
function ExamRow({
  exam,
  onEdit,
  located = false,
}: {
  exam: Schemas["ExamOut"];
  onEdit: () => void;
  located?: boolean;
}) {
  const remove = useDeleteExam();
  const confirm = useSaveExam(exam.id);
  const countdown = exam.status === "scheduled" ? examCountdown(exam.start_at) : "";
  return (
    <Card
      id={`exam-${exam.id}`}
      className={`scroll-mt-24 px-4 py-4 transition-colors ${located ? "border-pen bg-pen-soft" : undefined}`}
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1">
          <div className="mb-1.5 flex flex-wrap items-center gap-2">
            <h3 className="text-[15px] font-semibold text-ink">{exam.title}</h3>
            <Tag tone={exam.status === "cancelled" ? "muted" : "info"}>
              {EXAM_STATUS_LABELS[exam.status] ?? exam.status}
            </Tag>
            {exam.confirmation_status === "pending" ? <Tag tone="warn">待核对</Tag> : null}
            {countdown ? (
              <span className="text-[11px] font-medium text-pen">{countdown}</span>
            ) : null}
          </div>
          {exam.course_name ? <p className="text-[12px] text-pencil">{exam.course_name}</p> : null}
          <div className="mt-2 flex flex-wrap gap-x-4 gap-y-1.5 text-[12px] text-pencil">
            <span className="inline-flex items-center gap-1.5">
              <Icon icon={Clock3} size="sm" />
              {formatExamTime(exam.start_at, exam.end_at)}
            </span>
            {exam.location ? (
              <span className="inline-flex items-center gap-1.5">
                <Icon icon={MapPin} size="sm" />
                {exam.location}
              </span>
            ) : null}
            {exam.seat ? <span>座位 {exam.seat}</span> : null}
          </div>
          {exam.scope_text ? (
            <p className="mt-2 text-[12px] leading-relaxed text-ink-soft">
              范围：{exam.scope_text}
            </p>
          ) : null}
        </div>
        <div className="flex shrink-0 items-center gap-1">
          {exam.confirmation_status === "pending" ? (
            <Button
              type="button"
              size="sm"
              variant="secondary"
              disabled={confirm.isPending}
              onClick={() => confirm.mutate({ confirmation_status: "confirmed" })}
            >
              {confirm.isPending ? "确认中…" : "确认安排"}
            </Button>
          ) : null}
          <button
            type="button"
            onClick={onEdit}
            aria-label={`编辑考试：${exam.title}`}
            className="flex h-9 w-9 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink"
          >
            <Icon icon={Pencil} size="sm" />
          </button>
          <button
            type="button"
            aria-label={`删除考试：${exam.title}`}
            disabled={remove.isPending}
            onClick={() => {
              if (window.confirm("删除这场考试安排？关联成绩会保留。")) remove.mutate(exam.id);
            }}
            className="flex h-9 w-9 items-center justify-center rounded-btn text-pencil hover:bg-redpen-soft hover:text-redpen disabled:opacity-50"
          >
            <Icon icon={Trash2} size="sm" />
          </button>
        </div>
      </div>
    </Card>
  );
}

/** 考试新增/编辑表单；时间统一按中国时区提交。 */
function ExamForm({
  exam,
  defaultCourseId,
  courses,
  onCancel,
  onSaved,
}: {
  exam?: Schemas["ExamOut"];
  defaultCourseId?: string;
  courses: Schemas["CourseOut"][];
  onCancel: () => void;
  onSaved: () => void;
}) {
  const semesters = useSemesters();
  const save = useSaveExam(exam?.id);
  const [title, setTitle] = useState(exam?.title ?? "");
  const [courseId, setCourseId] = useState(
    resolveDefaultCourseId(exam?.course_id, defaultCourseId, courses),
  );
  const [startAt, setStartAt] = useState(toChinaDateTimeLocal(exam?.start_at));
  const [endAt, setEndAt] = useState(toChinaDateTimeLocal(exam?.end_at));
  const [location, setLocation] = useState(exam?.location ?? "");
  const [seat, setSeat] = useState(exam?.seat ?? "");
  const [scope, setScope] = useState(exam?.scope_text ?? "");
  const [status, setStatus] = useState<ExamStatus>(asExamStatus(exam?.status ?? "scheduled"));
  const [error, setError] = useState<string | null>(null);

  /** 校验并提交考试，不让空标题或非法时间进入接口。 */
  function submit(event: FormEvent) {
    event.preventDefault();
    const start = fromChinaDateTimeLocal(startAt);
    const end = fromChinaDateTimeLocal(endAt);
    if (!title.trim()) return setError("请填写考试名称");
    const selectedCourseId = resolveDefaultCourseId(courseId, defaultCourseId, courses);
    if (!selectedCourseId) return setError("请选择课程");
    if (!start) return setError("请选择开始时间");
    if (end && new Date(end) <= new Date(start)) return setError("结束时间必须晚于开始时间");
    const course = courses.find((item) => item.id === selectedCourseId);
    setError(null);
    save.mutate(
      {
        course_id: selectedCourseId,
        semester_id:
          exam?.semester_id ??
          course?.semester_id ??
          semesters.data?.find((item) => item.is_current)?.id,
        title: title.trim(),
        start_at: start,
        end_at: end,
        location: location.trim() || null,
        seat: seat.trim() || null,
        scope_text: scope.trim() || null,
        status,
        confirmation_status: exam?.confirmation_status === "pending" ? "pending" : "confirmed",
      },
      { onSuccess: onSaved },
    );
  }

  return (
    <Card className="border-pen/30 px-4 py-4">
      <form onSubmit={submit} className="flex flex-col gap-3">
        <h3 className="text-[14px] font-semibold text-ink">{exam ? "编辑考试" : "添加考试"}</h3>
        <div className="grid gap-3 sm:grid-cols-2">
          <label htmlFor="exam-title" className="text-[12px] text-pencil">
            考试名称
            <Input
              id="exam-title"
              className="mt-1.5"
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              maxLength={300}
              placeholder="例如：高等数学期末考试"
            />
          </label>
          <label className="text-[12px] text-pencil">
            课程
            <select
              className={`${FIELD_CLASS} mt-1.5`}
              value={courseId}
              onChange={(e) => setCourseId(e.target.value)}
            >
              <option value="">选择课程</option>
              {courses.map((course) => (
                <option key={course.id} value={course.id}>
                  {course.name}
                </option>
              ))}
            </select>
          </label>
          <label className="text-[12px] text-pencil">
            开始时间（中国时间）
            <input
              type="datetime-local"
              className={`${FIELD_CLASS} mt-1.5`}
              value={startAt}
              onChange={(e) => setStartAt(e.target.value)}
            />
          </label>
          <label className="text-[12px] text-pencil">
            结束时间（可选）
            <input
              type="datetime-local"
              className={`${FIELD_CLASS} mt-1.5`}
              value={endAt}
              onChange={(e) => setEndAt(e.target.value)}
            />
          </label>
          <label htmlFor="exam-location" className="text-[12px] text-pencil">
            地点
            <Input
              id="exam-location"
              className="mt-1.5"
              value={location}
              onChange={(e) => setLocation(e.target.value)}
              maxLength={200}
              placeholder="例如：教学楼 A101"
            />
          </label>
          <label htmlFor="exam-seat" className="text-[12px] text-pencil">
            座位
            <Input
              id="exam-seat"
              className="mt-1.5"
              value={seat}
              onChange={(e) => setSeat(e.target.value)}
              maxLength={80}
              placeholder="例如：12 排 08 号"
            />
          </label>
          <label htmlFor="exam-scope" className="text-[12px] text-pencil sm:col-span-2">
            考试范围
            <Input
              id="exam-scope"
              className="mt-1.5"
              value={scope}
              onChange={(e) => setScope(e.target.value)}
              placeholder="例如：第 1–8 章"
            />
          </label>
          {exam ? (
            <label className="text-[12px] text-pencil">
              状态
              <select
                className={`${FIELD_CLASS} mt-1.5`}
                value={status}
                onChange={(e) => setStatus(asExamStatus(e.target.value))}
              >
                {EXAM_STATUSES.map((value) => (
                  <option key={value} value={value}>
                    {EXAM_STATUS_LABELS[value]}
                  </option>
                ))}
              </select>
            </label>
          ) : null}
        </div>
        {error ? (
          <p role="alert" className="text-[12px] text-redpen">
            {error}
          </p>
        ) : null}
        <div className="flex justify-end gap-2">
          <Button type="button" size="sm" variant="ghost" onClick={onCancel}>
            取消
          </Button>
          <Button type="submit" size="sm" disabled={save.isPending}>
            {save.isPending ? "保存中…" : "保存"}
          </Button>
        </div>
      </form>
    </Card>
  );
}

/** 成绩列表与录入；汇总卡片由 AcademicSummary 单独展示。 */
export function GradesPanel({ courseId, courses, highlightId }: PanelProps) {
  const grades = useGrades(courseId);
  const [editing, setEditing] = useState<Schemas["GradeOut"] | "new" | null>(null);
  const [courseFilter, setCourseFilter] = useState(courseId ?? "");
  const filtered = (grades.data ?? []).filter(
    (grade) => !courseFilter || grade.course_id === courseFilter,
  );
  const locatedId = useSearchHighlight(highlightId, grades.data, "grade");

  if (grades.isLoading) return <SkeletonList rows={4} />;
  if (grades.isError) {
    return (
      <PageState
        kind="network"
        embedded
        title="成绩暂时没有加载"
        description={friendlyErrorMessage(grades.error)}
        onRetry={() => void grades.refetch()}
      />
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="max-w-xl text-[12px] leading-relaxed text-pencil">
          每条成绩都参与汇总，包括重修；系统不会自动去重或取最高分。
        </p>
        <div className="flex items-center gap-2">
          {!courseId ? (
            <select
              aria-label="按课程筛选成绩"
              value={courseFilter}
              onChange={(e) => setCourseFilter(e.target.value)}
              className={`${FIELD_CLASS} w-auto`}
            >
              <option value="">全部课程</option>
              {courses.map((course) => (
                <option key={course.id} value={course.id}>
                  {course.name}
                </option>
              ))}
            </select>
          ) : null}
          <Button size="sm" onClick={() => setEditing("new")} icon={<Icon icon={Plus} size="sm" />}>
            录入成绩
          </Button>
        </div>
      </div>
      {editing ? (
        <GradeForm
          grade={editing === "new" ? undefined : editing}
          defaultCourseId={courseId ?? courseFilter}
          courses={courses}
          onCancel={() => setEditing(null)}
          onSaved={() => setEditing(null)}
        />
      ) : null}
      {filtered.length === 0 ? (
        <Card>
          <CardBody className="py-12 text-center">
            <p className="text-[14px] font-medium text-ink">还没有成绩记录</p>
            <p className="mt-1 text-[12px] text-pencil">
              录入分数和学分后，这里会显示加权均分与绩点。
            </p>
          </CardBody>
        </Card>
      ) : (
        <Card>
          <div className="divide-y divide-line-soft">
            {filtered.map((grade) => (
              <GradeRow
                key={grade.id}
                grade={grade}
                located={locatedId === grade.id}
                onEdit={() => setEditing(grade)}
              />
            ))}
          </div>
        </Card>
      )}
    </div>
  );
}

/** 单条成绩行；删除只删除当前批次，不影响其他重修记录。 */
function GradeRow({
  grade,
  onEdit,
  located = false,
}: {
  grade: Schemas["GradeOut"];
  onEdit: () => void;
  located?: boolean;
}) {
  const remove = useDeleteGrade();
  return (
    <div
      id={`grade-${grade.id}`}
      className={`flex scroll-mt-24 flex-wrap items-center gap-3 px-4 py-3.5 transition-colors ${located ? "bg-pen-soft" : undefined}`}
    >
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-2">
          <p className="text-[14px] font-semibold text-ink">{grade.course_name ?? "课程已移除"}</p>
          <Tag tone={grade.is_passed ? "muted" : "danger"}>
            {GRADE_TYPE_LABELS[grade.grade_type] ?? grade.grade_type}
          </Tag>
          {!grade.is_passed ? <Tag tone="danger">未通过</Tag> : null}
        </div>
        <p className="mt-1 text-[11px] text-pencil">
          {grade.credits} 学分{grade.exam_batch ? ` · ${grade.exam_batch}` : ""} ·{" "}
          {new Date(grade.recorded_at).toLocaleDateString("zh-CN")}
        </p>
      </div>
      <span
        className={`font-display text-[24px] font-semibold tabular-nums ${grade.is_passed ? "text-ink" : "text-redpen"}`}
      >
        {grade.score}
      </span>
      <div className="flex items-center gap-1">
        <button
          type="button"
          onClick={onEdit}
          aria-label={`编辑${grade.course_name ?? "成绩"}`}
          className="flex h-9 w-9 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink"
        >
          <Icon icon={Pencil} size="sm" />
        </button>
        <button
          type="button"
          disabled={remove.isPending}
          aria-label={`删除${grade.course_name ?? "成绩"}记录`}
          onClick={() => {
            if (window.confirm("删除这条成绩记录？汇总数据会重新计算。")) remove.mutate(grade.id);
          }}
          className="flex h-9 w-9 items-center justify-center rounded-btn text-pencil hover:bg-redpen-soft hover:text-redpen disabled:opacity-50"
        >
          <Icon icon={Trash2} size="sm" />
        </button>
      </div>
    </div>
  );
}

/** 成绩录入/编辑表单，分数与学分均由前端先校验。 */
function GradeForm({
  grade,
  defaultCourseId,
  courses,
  onCancel,
  onSaved,
}: {
  grade?: Schemas["GradeOut"];
  defaultCourseId?: string;
  courses: Schemas["CourseOut"][];
  onCancel: () => void;
  onSaved: () => void;
}) {
  const semesters = useSemesters();
  const save = useSaveGrade(grade?.id);
  const [courseId, setCourseId] = useState(
    resolveDefaultCourseId(grade?.course_id, defaultCourseId, courses),
  );
  const [score, setScore] = useState(String(grade?.score ?? ""));
  const [credits, setCredits] = useState(String(grade?.credits ?? ""));
  const [gradeType, setGradeType] = useState(grade?.grade_type ?? "final");
  const [batch, setBatch] = useState(grade?.exam_batch ?? "");
  const [remark, setRemark] = useState(grade?.remark ?? "");
  const [error, setError] = useState<string | null>(null);

  /** 校验并提交当前成绩。 */
  function submit(event: FormEvent) {
    event.preventDefault();
    const validation = validateGrade(score, credits);
    if (validation) return setError(validation);
    const selectedCourseId = resolveDefaultCourseId(courseId, defaultCourseId, courses);
    if (!selectedCourseId) return setError("请选择课程");
    const course = courses.find((item) => item.id === selectedCourseId);
    setError(null);
    save.mutate(
      {
        course_id: selectedCourseId,
        semester_id:
          grade?.semester_id ??
          course?.semester_id ??
          semesters.data?.find((item) => item.is_current)?.id,
        score: Number(score),
        credits: Number(credits),
        grade_type: gradeType as Schemas["GradeCreate"]["grade_type"],
        exam_batch: batch.trim() || null,
        remark: remark.trim() || null,
      },
      { onSuccess: onSaved },
    );
  }

  return (
    <Card className="border-pen/30 px-4 py-4">
      <form onSubmit={submit} className="flex flex-col gap-3">
        <h3 className="text-[14px] font-semibold text-ink">{grade ? "编辑成绩" : "录入成绩"}</h3>
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          <label className="text-[12px] text-pencil">
            课程
            <select
              className={`${FIELD_CLASS} mt-1.5`}
              value={courseId}
              onChange={(e) => setCourseId(e.target.value)}
            >
              <option value="">选择课程</option>
              {courses.map((course) => (
                <option key={course.id} value={course.id}>
                  {course.name}
                </option>
              ))}
            </select>
          </label>
          <label htmlFor="grade-score" className="text-[12px] text-pencil">
            分数（0–100）
            <Input
              id="grade-score"
              className="mt-1.5"
              type="number"
              min={0}
              max={100}
              step="0.1"
              value={score}
              onChange={(e) => setScore(e.target.value)}
            />
          </label>
          <label htmlFor="grade-credits" className="text-[12px] text-pencil">
            学分
            <Input
              id="grade-credits"
              className="mt-1.5"
              type="number"
              min={0}
              max={30}
              step="0.5"
              value={credits}
              onChange={(e) => setCredits(e.target.value)}
            />
          </label>
          <label className="text-[12px] text-pencil">
            成绩类型
            <select
              className={`${FIELD_CLASS} mt-1.5`}
              value={gradeType}
              onChange={(e) => setGradeType(e.target.value)}
            >
              {Object.entries(GRADE_TYPE_LABELS).map(([value, label]) => (
                <option key={value} value={value}>
                  {label}
                </option>
              ))}
            </select>
          </label>
          <label htmlFor="grade-batch" className="text-[12px] text-pencil">
            考试批次（可选）
            <Input
              id="grade-batch"
              className="mt-1.5"
              value={batch}
              onChange={(e) => setBatch(e.target.value)}
              maxLength={120}
              placeholder="例如：2026 期末"
            />
          </label>
          <label
            htmlFor="grade-remark"
            className="text-[12px] text-pencil sm:col-span-2 lg:col-span-3"
          >
            备注（可选）
            <Input
              id="grade-remark"
              className="mt-1.5"
              value={remark}
              onChange={(e) => setRemark(e.target.value)}
              maxLength={500}
            />
          </label>
        </div>
        {error ? (
          <p role="alert" className="text-[12px] text-redpen">
            {error}
          </p>
        ) : null}
        <div className="flex justify-end gap-2">
          <Button type="button" size="sm" variant="ghost" onClick={onCancel}>
            取消
          </Button>
          <Button type="submit" size="sm" disabled={save.isPending}>
            {save.isPending ? "保存中…" : "保存"}
          </Button>
        </div>
      </form>
    </Card>
  );
}
