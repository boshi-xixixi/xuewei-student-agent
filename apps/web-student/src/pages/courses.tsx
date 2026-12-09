import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import { Card, EmptyState, Icon, SkeletonList, Tag } from "@xuewei/ui";
import { ArrowRight, CalendarDays, CalendarPlus, FileText, MapPin } from "lucide-react";
import { friendlyErrorMessage, PageState } from "../components/page-state";

/**
 * 课程中心：按课程归集资料、纪要和待办。
 * 周课表仍在 /timetable，本页解决“按课程找内容”的需求。
 */
export function CoursesPage() {
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });

  return (
    <div className="flex flex-col gap-7">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="mb-1 text-[13px] text-pencil">课件、纪要与待办按课程归档</p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">课程</h1>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <Link
            to="/timetable"
            className="pressable inline-flex h-9 items-center gap-1.5 rounded-btn border border-line-strong px-3 text-[13px] font-medium text-ink"
          >
            <Icon icon={CalendarDays} size="sm" />
            周课表
          </Link>
          <Link
            to="/minutes"
            className="pressable inline-flex h-9 items-center gap-1.5 rounded-btn border border-line-strong px-3 text-[13px] font-medium text-ink"
          >
            <Icon icon={FileText} size="sm" />
            全部纪要
          </Link>
          <Link
            to="/timetable/import"
            className="pressable inline-flex h-9 items-center gap-1.5 rounded-btn bg-pen px-4 text-[13px] font-semibold text-on-pen"
          >
            <Icon icon={CalendarPlus} size="sm" />
            导入课表
          </Link>
        </div>
      </header>

      {courses.isLoading ? <SkeletonList rows={5} /> : null}
      {courses.isError ? (
        <PageState
          kind="network"
          embedded
          title="课程还没有加载出来"
          description={friendlyErrorMessage(courses.error)}
          onRetry={() => void courses.refetch()}
          diagnostic={courses.error}
        />
      ) : null}
      {courses.data && courses.data.length === 0 ? (
        <Card>
          <EmptyState
            icon={<Icon icon={CalendarPlus} size="lg" />}
            title="还没有课程"
            description="先导入课表，之后可以按课程上传资料、查看纪要和待办。"
            action={
              <Link to="/timetable/import" className="text-[13px] font-semibold text-pen">
                去导入课表
              </Link>
            }
          />
        </Card>
      ) : null}

      <div className="flex flex-col gap-3">
        {courses.data?.map((course) => (
          <CourseCard key={course.id} course={course} />
        ))}
      </div>
    </div>
  );
}

/**
 * 单门课程卡。资料数和纪要数分别懒加载，接口失败时显示“—”，不伪造为 0。
 */
function CourseCard({ course }: { course: Schemas["CourseOut"] }) {
  const materials = useQuery({
    queryKey: ["courses", course.id, "materials"],
    queryFn: () =>
      request("get", "/api/v1/courses/{course_id}/materials", {
        path: { course_id: course.id },
      }),
  });
  const recordings = useQuery({
    queryKey: ["recordings", "course", course.id],
    queryFn: () =>
      request("get", "/api/v1/recordings", {
        query: { course_id: course.id, limit: 50 },
      }),
  });

  return (
    <Card lift>
      <Link
        to="/courses/$courseId"
        params={{ courseId: course.id }}
        className="flex items-center gap-3 px-4 py-4"
      >
        <span className="h-12 w-[4px] shrink-0 rounded-[2px] bg-pen" aria-hidden="true" />
        <div className="min-w-0 flex-1">
          <h2 className="truncate text-[16px] font-semibold text-ink">{course.name}</h2>
          <p className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-[13px] text-pencil">
            <span>{course.teacher || "老师未填写"}</span>
            <span className="inline-flex items-center gap-1">
              <Icon icon={MapPin} size="sm" />
              {course.room || "教室未填写"}
            </span>
          </p>
          <div className="mt-2 flex flex-wrap gap-2">
            <Tag tone="muted">{materials.data ? `${materials.data.length} 份资料` : "资料 —"}</Tag>
            <Tag tone="info">{recordings.data ? `${recordings.data.length} 次录音` : "录音 —"}</Tag>
          </div>
        </div>
        <Icon icon={ArrowRight} size="sm" className="shrink-0 text-pencil" />
      </Link>
    </Card>
  );
}
