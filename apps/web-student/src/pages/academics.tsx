import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request } from "@xuewei/api-client";
import { Icon, SkeletonList } from "@xuewei/ui";
import { ArrowLeft, CalendarDays, ChartNoAxesColumnIncreasing } from "lucide-react";
import { useState } from "react";
import { ExamsPanel, GradesPanel } from "../components/academic-panels";
import { PageState } from "../components/page-state";
import { useGradeSummary } from "../lib/academic-hooks";

/**
 * 学业总览：绩点、加权均分、学分、考试与成绩记录。
 * 所有计算由后端按固定规则完成，前端只负责展示和切换 4.0/5.0。
 */
export function AcademicsPage() {
  const [scale, setScale] = useState<4 | 5>(4);
  const [tab, setTab] = useState<"exams" | "grades">("grades");
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });
  const summary = useGradeSummary(scale);

  return (
    <div className="flex flex-col gap-7">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <Link
            to="/me"
            className="mb-2 inline-flex items-center gap-1 text-[12px] text-pencil hover:text-ink"
          >
            <Icon icon={ArrowLeft} size="sm" />
            我的
          </Link>
          <p className="mb-1 text-[13px] text-pencil">考试、成绩与学分记录</p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">学业</h1>
        </div>
        <fieldset className="inline-flex rounded-btn border border-line bg-surface p-1">
          <legend className="sr-only">绩点满分</legend>
          {[4, 5].map((value) => (
            <button
              key={value}
              type="button"
              aria-pressed={scale === value}
              onClick={() => setScale(value as 4 | 5)}
              className={`h-8 rounded-btn px-3 text-[12px] ${scale === value ? "bg-row-hover font-semibold text-ink" : "text-pencil hover:text-ink"}`}
            >
              {value}.0 制
            </button>
          ))}
        </fieldset>
      </header>

      {summary.isLoading ? <SkeletonList rows={2} /> : null}
      {summary.isError ? (
        <PageState
          kind="network"
          embedded
          title="学业汇总暂时没有加载"
          description="请稍后重试；已有成绩记录不会受影响。"
          onRetry={() => void summary.refetch()}
        />
      ) : null}
      {summary.data ? (
        <>
          <section aria-label="学业指标" className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <SummaryMetric
              label="当前绩点"
              value={summary.data.has_data ? summary.data.gpa.toFixed(2) : "—"}
              hint={`${scale}.0 制 · ${summary.data.rule_name}`}
              highlight
            />
            <SummaryMetric
              label="加权均分"
              value={summary.data.has_data ? summary.data.weighted_average.toFixed(1) : "—"}
              hint="按学分加权"
            />
            <SummaryMetric
              label="已获学分"
              value={summary.data.has_data ? summary.data.earned_credits.toFixed(1) : "—"}
              hint={`共修 ${summary.data.attempted_credits.toFixed(1)} 学分`}
            />
            <SummaryMetric
              label="通过率"
              value={
                summary.data.pass_rate === null
                  ? "—"
                  : `${(summary.data.pass_rate * 100).toFixed(0)}%`
              }
              hint={`${summary.data.passed_records} 条通过 · ${summary.data.failed_records} 条未通过`}
            />
          </section>
          <div className="rounded-btn border border-line bg-surface px-4 py-3 text-[11px] leading-relaxed text-pencil">
            {summary.data.rule_warning || "当前换算规则仅作参考，请以学校官方教务口径为准。"}
            <span className="mt-1 block">{summary.data.record_policy_description}</span>
          </div>
        </>
      ) : null}

      <div role="tablist" aria-label="学业内容" className="flex gap-1 border-b border-line">
        {[
          { id: "grades", label: "成绩", icon: ChartNoAxesColumnIncreasing },
          { id: "exams", label: "考试", icon: CalendarDays },
        ].map((item) => (
          <button
            key={item.id}
            type="button"
            role="tab"
            aria-selected={tab === item.id}
            onClick={() => setTab(item.id as "grades" | "exams")}
            className={`relative flex min-h-10 items-center gap-1.5 px-3 text-[13px] ${tab === item.id ? "font-semibold text-ink" : "text-pencil hover:text-ink"}`}
          >
            <Icon icon={item.icon} size="sm" />
            {item.label}
            {tab === item.id ? (
              <span className="absolute inset-x-3 -bottom-px h-0.5 rounded-full bg-pen" />
            ) : null}
          </button>
        ))}
      </div>

      {courses.isError ? (
        <PageState
          kind="network"
          embedded
          title="课程列表暂时没有加载"
          description={friendlyCourseError(courses.error)}
          onRetry={() => void courses.refetch()}
        />
      ) : null}
      {courses.data ? (
        <div role="tabpanel">
          {tab === "grades" ? (
            <GradesPanel courses={courses.data} />
          ) : (
            <ExamsPanel courses={courses.data} />
          )}
        </div>
      ) : null}
    </div>
  );
}

/** 单个学业指标；绩点使用钢笔蓝强调，其余保持纸墨色。 */
function SummaryMetric({
  label,
  value,
  hint,
  highlight = false,
}: {
  label: string;
  value: string;
  hint: string;
  highlight?: boolean;
}) {
  return (
    <article className="rounded-card border border-line bg-surface px-4 py-4">
      <p className="text-[12px] text-pencil">{label}</p>
      <p
        className={`mt-3 font-display text-[30px] font-semibold tabular-nums leading-none tracking-[-.04em] ${highlight ? "text-pen" : "text-ink"}`}
      >
        {value}
      </p>
      <p className="mt-2 truncate text-[11px] text-pencil" title={hint}>
        {hint}
      </p>
    </article>
  );
}

/** 课程加载错误的最小中文兜底，避免把英文异常直接展示。 */
function friendlyCourseError(error: unknown): string {
  return error instanceof Error && /[\u4e00-\u9fff]/.test(error.message)
    ? error.message
    : "请检查网络后重试。";
}
