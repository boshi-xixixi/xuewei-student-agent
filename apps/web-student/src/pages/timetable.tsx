import { useQuery } from "@tanstack/react-query";
import { request, type Schemas } from "@xuewei/api-client";
import { Card, cn, Icon, SkeletonList, Stagger, StaggerItem, Tag } from "@xuewei/ui";
import { ChevronLeft, ChevronRight, MapPin } from "lucide-react";
import { useState } from "react";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import { shortTime, todayDate, weekdayName } from "../lib/format";

/** 课表网格列数：一周七天 */
const WEEKDAYS = [1, 2, 3, 4, 5, 6, 7];

/**
 * 课表页。整周网格 + 本周课程列表。
 * 教学周、单双周、节假日与调课全部由服务端计算，客户端只负责展示。
 */
export function TimetablePage() {
  const [week, setWeek] = useState<number | undefined>(undefined);
  const todayIso = todayDate();

  const { data, isLoading, isError, error, refetch } = useQuery({
    queryKey: ["schedule", "week", week ?? "current"],
    queryFn: () => request("get", "/api/v1/schedule/week", week ? { query: { week } } : undefined),
    // 翻周时保留上一周内容并显示轻量加载条，避免整页骨架闪烁。
    placeholderData: (previous) => previous,
  });

  if (isLoading && !data) return <SkeletonList rows={6} />;

  if (isError || !data) {
    return (
      <PageState
        kind="network"
        embedded
        title="课表暂时没有展开"
        description={friendlyErrorMessage(error)}
        onRetry={() => void refetch()}
        diagnostic={error}
      />
    );
  }

  // 找出本周最大节次，用于网格行数
  const maxPeriod = data.days.reduce(
    (max, day) => day.courses.reduce((m, c) => Math.max(m, c.period_end), max),
    0,
  );
  const periods = Array.from({ length: Math.max(maxPeriod, 1) }, (_, i) => i + 1);

  return (
    <div className="flex flex-col gap-8">
      <header className="flex items-end justify-between">
        <div>
          <p
            className={cn(
              "mb-1 text-[13px] text-pencil transition-opacity",
              isLoading && "opacity-55",
            )}
            aria-live="polite"
          >
            第 {data.week} 教学周 · {data.start_date} 至 {data.end_date}
            {isLoading ? " · 更新中…" : ""}
          </p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">课表</h1>
        </div>
        <div className="flex items-center gap-1">
          <button
            type="button"
            onClick={() => setWeek(Math.max(1, data.week - 1))}
            disabled={data.week <= 1}
            className="pressable flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:text-ink disabled:opacity-35"
            aria-label="上一周"
          >
            <Icon icon={ChevronLeft} size="sm" />
          </button>
          <button
            type="button"
            onClick={() => setWeek(data.week + 1)}
            className="pressable flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:text-ink disabled:opacity-35"
            aria-label="下一周"
          >
            <Icon icon={ChevronRight} size="sm" />
          </button>
        </div>
      </header>

      {/* 七列周网格：手机上保留可读的最小列宽，在卡片内横向滚动而不是压碎课程名 */}
      <Card className="overflow-x-auto p-4">
        <div className="min-w-[720px]">
          <div className="mb-2 grid grid-cols-[40px_repeat(7,minmax(0,1fr))] gap-1.5">
            <span />
            {WEEKDAYS.map((day) => {
              const dayData = data.days.find((d) => d.weekday === day);
              const isToday = dayData?.date === todayIso;
              return (
                <span
                  key={day}
                  className={`py-1.5 text-center text-[12px] ${
                    isToday ? "font-bold text-pen" : "text-pencil"
                  }`}
                >
                  {weekdayName(day)}
                </span>
              );
            })}
          </div>

          <div className="flex flex-col gap-1.5">
            {periods.map((period) => (
              <div key={period} className="grid grid-cols-[40px_repeat(7,minmax(0,1fr))] gap-1.5">
                <span className="flex items-center justify-center text-[11px] text-pencil tabular-nums">
                  {period}
                </span>
                {WEEKDAYS.map((day) => {
                  const dayData = data.days.find((d) => d.weekday === day);
                  const course = dayData?.courses.find(
                    (c) => c.period_start <= period && c.period_end >= period,
                  );
                  const isToday = dayData?.date === todayIso;
                  const isStart = course?.period_start === period;
                  const removed = course?.status === "cancelled" || course?.status === "moved";
                  const cellLabel = removed
                    ? course.status === "cancelled"
                      ? "已停课"
                      : "已调走"
                    : course?.course_name;

                  return (
                    <div
                      key={day}
                      title={course?.change_note ?? undefined}
                      className={cn(
                        "flex h-11 items-center justify-center rounded-btn border px-1 text-center text-[11px] font-semibold",
                        !course && "border-line bg-surface",
                        course &&
                          !removed &&
                          (isToday
                            ? "on-amber border-amber bg-amber"
                            : "border-pen bg-pen text-on-pen"),
                        removed && "border-line bg-paper text-pencil line-through opacity-70",
                      )}
                    >
                      {course && isStart ? <span className="truncate">{cellLabel}</span> : null}
                    </div>
                  );
                })}
              </div>
            ))}
          </div>
        </div>
      </Card>

      <section>
        <h2 className="mb-3 text-[13px] font-semibold text-pencil">
          {data.start_date <= todayIso && todayIso <= data.end_date
            ? "本周课程"
            : `第 ${data.week} 周课程`}
        </h2>
        <Stagger className="flex flex-col gap-3">
          {data.days.flatMap((day) =>
            day.courses.map((course) => (
              <StaggerItem key={course.occurrence_key}>
                <WeekCourseItem course={course} weekday={day.weekday} />
              </StaggerItem>
            )),
          )}
        </Stagger>
      </section>
    </div>
  );
}

/**
 * 本周课程列表项。调课与停课由服务端标记，客户端只展示 change_note。
 */
function WeekCourseItem({
  course,
  weekday,
}: {
  course: Schemas["CourseOccurrence"];
  weekday: number;
}) {
  const removed = course.status === "cancelled" || course.status === "moved";
  const statusLabel =
    course.status === "cancelled"
      ? "已停课"
      : course.status === "moved"
        ? "已调走"
        : course.changed
          ? "调课"
          : null;

  return (
    <Card
      lift={!removed}
      className={cn("flex items-center gap-3 px-4 py-3.5", removed && "opacity-70")}
    >
      <span
        className={cn("h-9 w-[3px] shrink-0 rounded-[2px]", removed ? "bg-line-strong" : "bg-pen")}
        aria-hidden="true"
      />
      <div className="min-w-0 flex-1">
        <div className="mb-0.5 flex items-center gap-2">
          <span
            className={cn(
              "truncate text-[15px] font-semibold",
              removed ? "text-pencil line-through" : "text-ink",
            )}
          >
            {course.course_name}
          </span>
          {statusLabel ? <Tag tone={removed ? "muted" : "warn"}>{statusLabel}</Tag> : null}
        </div>
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[13px] text-pencil">
          <span>
            {weekdayName(weekday)} {shortTime(course.start_time)} - {shortTime(course.end_time)}
          </span>
          {course.room ? (
            <span className="inline-flex items-center gap-1">
              <Icon icon={MapPin} size="sm" />
              {course.room}
            </span>
          ) : null}
          {course.teacher ? <span>{course.teacher}</span> : null}
        </div>
        {course.change_note && course.change_note !== statusLabel ? (
          <p className={cn("mt-1.5 text-[12px]", removed ? "text-pencil" : "font-medium text-pen")}>
            {course.change_note}
          </p>
        ) : null}
      </div>
    </Card>
  );
}
