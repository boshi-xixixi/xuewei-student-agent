import { useQuery } from "@tanstack/react-query";
import { Link, useSearch } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import { Button, Card, CardBody, Icon, Input, SkeletonList, Tag } from "@xuewei/ui";
import { ArrowLeft, Clock3, Pause, Play, RotateCcw, Square } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { friendlyErrorMessage } from "../components/page-state";
import {
  activeFocusSeconds,
  FOCUS_PRESETS,
  FOCUS_STATUS_LABELS,
  formatFocusClock,
  formatFocusDuration,
  newClientSessionId,
  validatePlannedMinutes,
} from "../lib/focus";
import {
  useActiveFocusSession,
  useEndFocus,
  useFocusSessions,
  useFocusStats,
  usePauseFocus,
  useResumeFocus,
  useStartFocus,
} from "../lib/focus-hooks";

/** 专注页：服务器保存会话状态，浏览器只负责展示与发送明确操作。 */
export function FocusPage() {
  const search = useSearch({ strict: false }) as {
    ddl?: string;
    subtask?: string;
    planItem?: string;
  };
  const [ddlId, setDdlId] = useState<string | undefined>(search.ddl);
  const [subtaskId] = useState<string | undefined>(search.subtask);
  const [planItemId] = useState<string | undefined>(search.planItem);
  const [plannedMinutes, setPlannedMinutes] = useState("25");
  const [error, setError] = useState<string | null>(null);
  const [now, setNow] = useState(() => new Date());
  const clientSessionId = useRef(newClientSessionId());
  const [period, setPeriod] = useState<"today" | "week">("today");
  const active = useActiveFocusSession();
  const stats = useFocusStats(period);
  const history = useFocusSessions();
  const start = useStartFocus();
  const pause = usePauseFocus();
  const resume = useResumeFocus();
  const end = useEndFocus();
  const ddls = useQuery({
    queryKey: ["ddls", "focus-context"],
    queryFn: () => request("get", "/api/v1/ddls", { query: { status: "pending", limit: 200 } }),
  });

  const session = active.data ?? null;
  const elapsed = session ? activeFocusSeconds(session, now) : 0;
  const plannedSeconds = session ? session.planned_minutes * 60 : Number(plannedMinutes) * 60;
  const remaining = plannedSeconds - elapsed;
  const linkedDdl = ddls.data?.find((item) => item.id === (session?.ddl_id ?? ddlId));

  // 进行中每秒刷新展示；暂停后停止计时器，不额外累加未确认的片段。
  useEffect(() => {
    if (session?.status !== "active") return;
    const timer = window.setInterval(() => setNow(new Date()), 1000);
    return () => window.clearInterval(timer);
  }, [session?.status]);

  // 会话结束或切换后重置本地幂等 ID，下一次开始使用新 ID。
  useEffect(() => {
    if (!session) clientSessionId.current = newClientSessionId();
  }, [session]);

  /** 校验时长后开始；网络失败保留同一个 client_session_id 供重试。 */
  function handleStart() {
    const validation = validatePlannedMinutes(plannedMinutes);
    if (validation) return setError(validation);
    setError(null);
    start.mutate({
      client_session_id: clientSessionId.current,
      planned_minutes: Number(plannedMinutes),
      ddl_id: ddlId ?? null,
      subtask_id: subtaskId ?? null,
      plan_item_id: planItemId ?? null,
      course_id: linkedDdl?.course_id ?? null,
      started_at: new Date().toISOString(),
    });
  }

  return (
    <div className="mx-auto flex w-full max-w-3xl flex-col gap-6">
      <Link
        to="/today"
        className="inline-flex w-fit items-center gap-1.5 text-[13px] text-pencil hover:text-ink"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回今日
      </Link>
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="mb-1 text-[13px] text-pencil">一次只做一件事，计时记录实际用时</p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">专注</h1>
        </div>
        <fieldset className="inline-flex rounded-btn border border-line bg-surface p-1">
          <legend className="sr-only">统计周期</legend>
          {(["today", "week"] as const).map((value) => (
            <button
              key={value}
              type="button"
              aria-pressed={period === value}
              onClick={() => setPeriod(value)}
              className={`h-8 rounded-btn px-3 text-[12px] ${period === value ? "bg-row-hover font-semibold text-ink" : "text-pencil hover:text-ink"}`}
            >
              {value === "today" ? "今日" : "本周"}
            </button>
          ))}
        </fieldset>
      </header>

      <Card>
        <CardBody className="flex flex-col items-center gap-5 py-8">
          <div className="text-center">
            <p className="text-[12px] text-pencil">
              {session
                ? (FOCUS_STATUS_LABELS[session.status] ?? session.status)
                : "传统节奏：25 分钟专注 + 5 分钟休息"}
            </p>
            <p className="mt-4 font-display text-[64px] font-semibold leading-none tabular-nums tracking-[-.06em] text-ink">
              {session
                ? remaining >= 0
                  ? formatFocusClock(remaining)
                  : `+${formatFocusClock(-remaining)}`
                : formatFocusClock(Number(plannedMinutes) > 0 ? Number(plannedMinutes) * 60 : 0)}
            </p>
            <p className="mt-3 text-[12px] text-pencil">
              {session
                ? `已专注 ${formatFocusDuration(elapsed)} · 计划 ${session.planned_minutes} 分钟`
                : "结束后才会计入专注统计；暂停期间不累计"}
            </p>
          </div>

          {session ? (
            <div className="flex flex-wrap items-center justify-center gap-2">
              {session.status === "active" ? (
                <Button
                  size="md"
                  variant="secondary"
                  disabled={pause.isPending}
                  onClick={() => pause.mutate(session.id)}
                  icon={<Icon icon={Pause} size="sm" />}
                >
                  暂停
                </Button>
              ) : null}
              {session.status === "paused" ? (
                <Button
                  size="md"
                  disabled={resume.isPending}
                  onClick={() => resume.mutate(session.id)}
                  icon={<Icon icon={Play} size="sm" />}
                >
                  继续
                </Button>
              ) : null}
              <Button
                size="md"
                disabled={end.isPending}
                onClick={() => end.mutate({ sessionId: session.id, abandoned: false })}
                icon={<Icon icon={Square} size="sm" />}
              >
                完成并保存
              </Button>
              <Button
                size="md"
                variant="ghost"
                disabled={end.isPending}
                onClick={() => {
                  if (window.confirm("结束并标记为未完成？已专注的时间仍会保留。")) {
                    end.mutate({ sessionId: session.id, abandoned: true });
                  }
                }}
              >
                放弃本次
              </Button>
            </div>
          ) : (
            <div className="flex w-full max-w-sm flex-col gap-3">
              <fieldset className="flex justify-center gap-2">
                <legend className="sr-only">专注时长预设</legend>
                {FOCUS_PRESETS.map((minutes) => (
                  <button
                    key={minutes}
                    type="button"
                    aria-pressed={Number(plannedMinutes) === minutes}
                    onClick={() => {
                      setPlannedMinutes(String(minutes));
                      setError(null);
                    }}
                    className={`h-8 rounded-btn border px-3 text-[12px] ${Number(plannedMinutes) === minutes ? "border-pen bg-pen-soft font-semibold text-pen" : "border-line text-pencil hover:text-ink"}`}
                  >
                    {minutes} 分钟
                  </button>
                ))}
              </fieldset>
              <label htmlFor="focus-minutes" className="text-center text-[12px] text-pencil">
                或自定义 1–180 分钟
              </label>
              <Input
                id="focus-minutes"
                type="number"
                min={1}
                max={180}
                step={1}
                value={plannedMinutes}
                onChange={(event) => setPlannedMinutes(event.target.value)}
                className="text-center"
              />
              {ddlId ? (
                <label htmlFor="focus-ddl" className="text-[12px] text-pencil">
                  关联待办
                  <select
                    id="focus-ddl"
                    className="mt-1.5 h-10 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink"
                    value={ddlId}
                    onChange={(event) => setDdlId(event.target.value || undefined)}
                  >
                    <option value="">不关联待办</option>
                    {ddls.data?.map((ddl) => (
                      <option key={ddl.id} value={ddl.id}>
                        {ddl.title}
                      </option>
                    ))}
                  </select>
                </label>
              ) : (
                <label htmlFor="focus-ddl" className="text-[12px] text-pencil">
                  关联待办（可选）
                  <select
                    id="focus-ddl"
                    className="mt-1.5 h-10 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink"
                    value={ddlId ?? ""}
                    onChange={(event) => setDdlId(event.target.value || undefined)}
                  >
                    <option value="">不关联待办</option>
                    {ddls.data?.map((ddl) => (
                      <option key={ddl.id} value={ddl.id}>
                        {ddl.title}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              {subtaskId ? (
                <p className="text-center text-[11px] text-pencil">已关联一个子任务</p>
              ) : null}
              {planItemId ? (
                <p className="text-center text-[11px] text-pencil">已关联今晚计划项</p>
              ) : null}
              {error ? (
                <p role="alert" className="text-center text-[12px] text-redpen">
                  {error}
                </p>
              ) : null}
              {active.isError ? (
                <p role="alert" className="text-center text-[12px] text-redpen">
                  未结束会话状态读取失败，为避免重复计时暂不能开始。
                  <button
                    type="button"
                    className="ml-1 font-medium text-pen"
                    onClick={() => void active.refetch()}
                  >
                    重新读取
                  </button>
                </p>
              ) : null}
              <Button
                size="lg"
                block
                disabled={start.isPending || active.isLoading || active.isError}
                onClick={handleStart}
                icon={
                  <Icon
                    icon={start.isPending ? RotateCcw : Play}
                    size="sm"
                    className={start.isPending ? "animate-spin" : undefined}
                  />
                }
              >
                {start.isPending ? "开始同步中…" : "开始专注"}
              </Button>
            </div>
          )}

          {ddlId ? (
            <Link
              to="/todos/$ddlId"
              params={{ ddlId }}
              className="text-[12px] font-medium text-pen"
            >
              返回关联待办
            </Link>
          ) : null}
        </CardBody>
      </Card>

      <section aria-label="专注统计" className="grid grid-cols-3 gap-3">
        <Stat
          label="专注时长"
          value={stats.data ? formatFocusDuration(stats.data.focus_seconds) : "—"}
        />
        <Stat
          label="结束次数"
          value={stats.data ? `${stats.data.session_count}` : "—"}
          hint={stats.data ? `${stats.data.completed_count} 次完成` : undefined}
        />
        <Stat label="中断次数" value={stats.data ? `${stats.data.interruptions}` : "—"} />
      </section>
      {stats.isError ? (
        <p role="alert" className="text-[12px] text-redpen">
          {friendlyErrorMessage(stats.error, "统计暂时没有加载")}
        </p>
      ) : null}

      <Card>
        <CardBody className="flex flex-col gap-3">
          <div className="flex items-center gap-2">
            <Icon icon={Clock3} size="sm" className="text-pencil" />
            <h2 className="text-[15px] font-semibold text-ink">最近专注</h2>
          </div>
          {history.isLoading ? <SkeletonList rows={3} /> : null}
          {history.isError ? (
            <p className="text-[12px] text-redpen">
              {friendlyErrorMessage(history.error, "记录暂时没有加载")}
            </p>
          ) : null}
          {history.data?.items.length === 0 ? (
            <p className="py-4 text-center text-[12px] text-pencil">
              还没有专注记录。开始一次后，实际用时会出现在这里。
            </p>
          ) : null}
          <ul className="flex flex-col divide-y divide-line-soft">
            {history.data?.items.map((item) => (
              <FocusHistoryRow key={item.id} session={item} />
            ))}
          </ul>
        </CardBody>
      </Card>
      <p className="text-center text-[11px] leading-relaxed text-pencil">
        专注记录只反映计时和中断次数，不用于评价学习效果。刷新页面会从服务器恢复未结束会话。
      </p>
    </div>
  );
}

/** 单个统计数字。 */
function Stat({ label, value, hint }: { label: string; value: string; hint?: string }) {
  return (
    <article className="rounded-card border border-line bg-surface px-3 py-4 text-center">
      <p className="text-[11px] text-pencil">{label}</p>
      <p className="mt-2 text-[20px] font-semibold tabular-nums text-ink">{value}</p>
      {hint ? <p className="mt-1 text-[10px] text-pencil">{hint}</p> : null}
    </article>
  );
}

/** 历史记录行；关联任务存在时提供返回入口，不显示无法核对的任务标题。 */
function FocusHistoryRow({ session }: { session: Schemas["FocusOut"] }) {
  return (
    <li className="flex flex-wrap items-center gap-3 py-3 first:pt-0 last:pb-0">
      <div className="min-w-0 flex-1">
        <p className="text-[13px] font-medium text-ink">
          {formatFocusDuration(session.focus_seconds)}
        </p>
        <p className="mt-0.5 text-[11px] text-pencil">
          {new Date(session.started_at).toLocaleString("zh-CN", { timeZone: "Asia/Shanghai" })}
          {session.interruptions > 0 ? ` · 中断 ${session.interruptions} 次` : ""}
        </p>
      </div>
      <Tag tone={session.status === "completed" ? "info" : "muted"}>
        {FOCUS_STATUS_LABELS[session.status] ?? session.status}
      </Tag>
      {session.ddl_id ? (
        <Link
          to="/todos/$ddlId"
          params={{ ddlId: session.ddl_id }}
          className="text-[11px] font-medium text-pen"
        >
          查看待办
        </Link>
      ) : null}
    </li>
  );
}
