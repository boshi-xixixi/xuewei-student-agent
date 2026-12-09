import { Link } from "@tanstack/react-router";
import { Card, Icon } from "@xuewei/ui";
import {
  Bell,
  BookOpen,
  CheckCircle2,
  ChevronRight,
  Clock3,
  ListChecks,
  Timer,
} from "lucide-react";
import type { ReactNode } from "react";
import type { DashboardData } from "./today-dashboard";
import { MetricsWidget, TonightPlanWidget } from "./today-dashboard";

/** B 版首页属性：全部复用今日页已查询的真实数据与业务渲染函数。 */
interface BentoHomeProps extends DashboardData {
  renderCourses: () => ReactNode;
  renderTodos: () => ReactNode;
}

/**
 * B 版首页：先展示下一步与关键指标，再以两列模块呈现课程、待办和工具入口。
 * 不改变课程、待办和计划的数据口径，也不隐藏用户已有的真实内容。
 */
export function BentoHome(props: BentoHomeProps) {
  const pending = props.allTodos?.filter((todo) => todo.status === "pending") ?? [];
  const nextTodo = [...pending].sort((left, right) => {
    if (left.is_overdue !== right.is_overdue) return left.is_overdue ? -1 : 1;
    const leftTime = left.due_at ? Date.parse(left.due_at) : Number.POSITIVE_INFINITY;
    const rightTime = right.due_at ? Date.parse(right.due_at) : Number.POSITIVE_INFINITY;
    return leftTime - rightTime;
  })[0];

  return (
    <div className="flex flex-col gap-5" data-home-variant="b">
      <Card className="border-pen/35 px-5 py-5">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div className="min-w-0">
            <p className="text-[11px] font-medium text-pen">下一步</p>
            <h2 className="mt-2 text-[19px] font-semibold leading-relaxed text-ink">
              {nextTodo?.title ?? "今天没有待完成事项"}
            </h2>
            <p className="mt-2 text-[12px] leading-relaxed text-pencil">
              {nextTodo
                ? `${nextTodo.is_overdue ? "已逾期，建议先处理" : "从这一件开始"} · 不会自动替你完成`
                : "可以安排今晚计划，或从课程资料中复习。"}
            </p>
          </div>
          <div className="flex flex-wrap gap-2">
            {nextTodo ? (
              <Link
                to="/todos/$ddlId"
                params={{ ddlId: nextTodo.id }}
                className="inline-flex h-9 items-center gap-1 rounded-btn bg-pen px-3 text-[12px] font-semibold text-on-pen"
              >
                查看待办
                <Icon icon={ChevronRight} size="sm" />
              </Link>
            ) : null}
            <Link
              to="/focus"
              search={{ ddl: undefined, subtask: undefined, planItem: undefined }}
              className="inline-flex h-9 items-center gap-1.5 rounded-btn border border-line-strong px-3 text-[12px] text-ink"
            >
              <Icon icon={Timer} size="sm" />
              开始专注
            </Link>
          </div>
        </div>
      </Card>

      <MetricsWidget {...props} />

      <div className="grid gap-5 lg:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-3">{props.renderCourses()}</div>
        <div className="flex min-w-0 flex-col gap-3">{props.renderTodos()}</div>
      </div>

      <div className="grid gap-5 md:grid-cols-2">
        <TonightPlanWidget plan={props.today.tonight_plan} />
        <Card className="px-5 py-5">
          <h2 className="text-[14px] font-semibold text-ink">学习入口</h2>
          <div className="mt-4 grid grid-cols-2 gap-2">
            <BentoLink to="/review" icon={CheckCircle2} label="复习卡" hint="今日到期" />
            <BentoLink to="/questions" icon={BookOpen} label="错题好题" hint="整理与回顾" />
            <BentoLink to="/tonight" icon={ListChecks} label="今晚计划" hint="安排顺序" />
            <BentoLink to="/notices" icon={Bell} label="通知" hint="待确认记录" />
          </div>
        </Card>
      </div>

      {props.recordings?.length ? (
        <Card className="px-5 py-5">
          <div className="flex items-center justify-between gap-3">
            <h2 className="flex items-center gap-2 text-[14px] font-semibold text-ink">
              <Icon icon={Clock3} size="sm" className="text-pencil" />
              最近纪要
            </h2>
            <Link to="/minutes" className="text-[12px] font-medium text-pen">
              全部纪要
            </Link>
          </div>
          <ul className="mt-3 divide-y divide-line-soft">
            {props.recordings.slice(0, 3).map((recording) => (
              <li
                key={recording.id}
                className="flex flex-wrap items-center justify-between gap-2 py-2.5 text-[13px] text-ink-soft"
              >
                <span>录音 {new Date(recording.started_at).toLocaleString("zh-CN")}</span>
                <span className="text-[11px] text-pencil">
                  {Math.max(1, Math.round(recording.duration_sec / 60))} 分钟 · {recording.status}
                </span>
              </li>
            ))}
          </ul>
        </Card>
      ) : null}
    </div>
  );
}

/** B 版工具入口；使用真实路由，不构造未实现功能。 */
function BentoLink({
  to,
  icon,
  label,
  hint,
}: {
  to: "/review" | "/questions" | "/tonight" | "/notices";
  icon: typeof BookOpen;
  label: string;
  hint: string;
}) {
  return (
    <Link
      to={to}
      className="rounded-btn border border-line-soft bg-paper px-3 py-3 hover:border-pen/40"
    >
      <Icon icon={icon} size="sm" className="text-pen" />
      <span className="mt-2 block text-[13px] font-medium text-ink">{label}</span>
      <span className="mt-0.5 block text-[11px] text-pencil">{hint}</span>
    </Link>
  );
}
