import { Link } from "@tanstack/react-router";
import type { Schemas } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardBody,
  Checkbox,
  Icon,
  Input,
  Progress,
  SkeletonList,
  Tag,
  Icon as UiIcon,
} from "@xuewei/ui";
import {
  ArrowLeft,
  ArrowRight,
  CalendarClock,
  Check,
  Circle,
  LoaderCircle,
  Play,
  Sparkles,
  Timer,
} from "lucide-react";
import { useMemo, useState } from "react";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import {
  formatActualSeconds,
  PLAN_ITEM_STATUS_LABELS,
  PLAN_STATUS_LABELS,
  selectedMinutes,
  tonightItemKey,
  validateAvailableMinutes,
} from "../lib/study-plan";
import {
  useConfirmPlan,
  useCreatePlan,
  useStudyPlan,
  useStudyPlans,
  useTonightSuggestions,
  useUpdatePlanItem,
} from "../lib/study-plan-hooks";

/**
 * 今晚计划页：先得到可解释的确定性建议，再由用户选择、创建草稿并确认。
 * 计划项完成只更新计划，不自动完成 DDL，也不伪造专注计时。
 */
export function TonightPage() {
  const [available, setAvailable] = useState("120");
  const [limit, setLimit] = useState("8");
  const [validationError, setValidationError] = useState<string | null>(null);
  const [selected, setSelected] = useState<ReadonlySet<string>>(new Set());
  const [activePlanId, setActivePlanId] = useState<string | null>(null);
  const [creatingNew, setCreatingNew] = useState(false);
  const plans = useStudyPlans();
  const suggestions = useTonightSuggestions();
  const createPlan = useCreatePlan();

  const visiblePlans = useMemo(() => plans.data ?? [], [plans.data]);
  const selectedPlanId = creatingNew ? null : (activePlanId ?? visiblePlans[0]?.id ?? null);
  const planDetail = useStudyPlan(selectedPlanId);
  const activePlan = creatingNew
    ? undefined
    : (planDetail.data ?? visiblePlans.find((plan) => plan.id === selectedPlanId));
  const items = suggestions.data?.items ?? [];
  const chosenMinutes = selectedMinutes(items, selected);

  /** 生成建议前校验可用时间和条数，不让非法参数进入接口。 */
  function generate() {
    const error = validateAvailableMinutes(available);
    const numericLimit = Number(limit);
    if (error) return setValidationError(error);
    if (!Number.isInteger(numericLimit) || numericLimit < 1 || numericLimit > 20) {
      return setValidationError("最多生成 1–20 项建议");
    }
    setValidationError(null);
    setSelected(new Set());
    setCreatingNew(true);
    suggestions.mutate(
      { available_minutes: Number(available), limit: numericLimit },
      {
        onSuccess: (result) => {
          setSelected(new Set(result.items.map(tonightItemKey)));
          setActivePlanId(null);
        },
      },
    );
  }

  /** 把勾选建议保存为草稿；不直接确认，给用户最后检查机会。 */
  function createDraft() {
    if (!suggestions.data || selected.size === 0) return;
    const chosen = suggestions.data.items.filter((item) => selected.has(tonightItemKey(item)));
    createPlan.mutate(
      {
        plan_date: suggestions.data.date,
        title: "今晚学习计划",
        available_minutes: suggestions.data.available_minutes,
        items: chosen.map((item) => ({
          ddl_id: item.ddl_id,
          subtask_id: item.subtask_id ?? null,
          title: item.title,
          estimated_minutes: item.estimated_minutes || 25,
        })),
      },
      {
        onSuccess: (plan) => {
          setActivePlanId(plan.id);
          setCreatingNew(false);
        },
      },
    );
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
      <header>
        <p className="mb-1 text-[13px] text-pencil">只安排今晚能完成的小事，不替你决定学习内容</p>
        <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">今晚计划</h1>
      </header>

      <Card>
        <CardBody className="flex flex-col gap-4">
          <div className="flex items-start gap-3">
            <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-btn bg-pen-soft text-pen">
              <Icon icon={Sparkles} size="sm" />
            </span>
            <div>
              <h2 className="text-[15px] font-semibold text-ink">生成今晚建议</h2>
              <p className="mt-1 text-[12px] leading-relaxed text-pencil">
                按截止时间、逾期、软硬截止和预计耗时排序。结果可解释，不经过
                AI，也不会自动创建计划。
              </p>
            </div>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <label htmlFor="tonight-minutes" className="text-[12px] text-pencil">
              可用时间（15–600 分钟）
              <Input
                id="tonight-minutes"
                className="mt-1.5"
                type="number"
                min={15}
                max={600}
                step={1}
                value={available}
                onChange={(event) => setAvailable(event.target.value)}
              />
            </label>
            <label htmlFor="tonight-limit" className="text-[12px] text-pencil">
              最多建议条数（1–20）
              <Input
                id="tonight-limit"
                className="mt-1.5"
                type="number"
                min={1}
                max={20}
                value={limit}
                onChange={(event) => setLimit(event.target.value)}
              />
            </label>
          </div>
          {validationError ? (
            <p role="alert" className="text-[12px] text-redpen">
              {validationError}
            </p>
          ) : null}
          <div className="flex justify-end">
            <Button
              size="sm"
              onClick={generate}
              disabled={suggestions.isPending}
              icon={
                <Icon
                  icon={suggestions.isPending ? LoaderCircle : CalendarClock}
                  size="sm"
                  className={suggestions.isPending ? "animate-spin" : undefined}
                />
              }
            >
              {suggestions.isPending ? "排序中…" : "生成建议"}
            </Button>
          </div>
        </CardBody>
      </Card>

      {suggestions.isError ? (
        <PageState
          kind="network"
          embedded
          title="今晚建议没有生成"
          description={friendlyErrorMessage(suggestions.error)}
          onRetry={generate}
        />
      ) : null}

      {items.length > 0 ? (
        <Card>
          <CardBody className="flex flex-col gap-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <h2 className="text-[15px] font-semibold text-ink">选择要纳入计划的任务</h2>
                <p className="mt-1 text-[11px] text-pencil">
                  已选 {selected.size} 项 · 预计 {chosenMinutes} 分钟
                  {suggestions.data?.deferred_count
                    ? ` · ${suggestions.data.deferred_count} 项顺延`
                    : ""}
                </p>
              </div>
              <button
                type="button"
                className="text-[12px] font-medium text-pen"
                onClick={() =>
                  setSelected(
                    selected.size === items.length ? new Set() : new Set(items.map(tonightItemKey)),
                  )
                }
              >
                {selected.size === items.length ? "全部取消" : "全部选择"}
              </button>
            </div>
            <ul className="flex flex-col divide-y divide-line-soft">
              {items.map((item) => {
                const key = tonightItemKey(item);
                return (
                  <li key={key} className="flex items-start gap-3 py-3 first:pt-0 last:pb-0">
                    <Checkbox
                      checked={selected.has(key)}
                      onChange={(checked) =>
                        setSelected((previous) => {
                          const next = new Set(previous);
                          if (checked) next.add(key);
                          else next.delete(key);
                          return next;
                        })
                      }
                      label={`选择：${item.title}`}
                    />
                    <div className="min-w-0 flex-1">
                      <Link
                        to="/todos/$ddlId"
                        params={{ ddlId: item.ddl_id }}
                        className="text-[14px] font-medium text-ink hover:text-pen"
                      >
                        {item.title}
                      </Link>
                      <p className="mt-1 text-[11px] leading-relaxed text-pencil">
                        预计 {item.estimated_minutes} 分钟
                        {(item.reasons ?? []).length ? ` · ${item.reasons?.join(" / ")}` : ""}
                      </p>
                    </div>
                  </li>
                );
              })}
            </ul>
            <div className="flex flex-wrap items-center justify-between gap-3 border-t border-line-soft pt-4">
              <p className="text-[11px] text-pencil">创建后仍是草稿，下一步需要你确认。</p>
              <Button
                size="sm"
                disabled={selected.size === 0 || createPlan.isPending}
                onClick={createDraft}
                icon={<Icon icon={ArrowRight} size="sm" />}
              >
                {createPlan.isPending ? "创建中…" : "创建计划草稿"}
              </Button>
            </div>
          </CardBody>
        </Card>
      ) : null}
      {suggestions.data && items.length === 0 ? (
        <Card>
          <CardBody className="py-10 text-center text-[13px] text-pencil">
            当前没有待完成任务，今晚可以好好休息。
          </CardBody>
        </Card>
      ) : null}

      {plans.isLoading ? <SkeletonList rows={2} /> : null}
      {plans.isError ? (
        <PageState
          kind="network"
          embedded
          title="已有计划暂时没有读取"
          description={friendlyErrorMessage(plans.error)}
          onRetry={() => void plans.refetch()}
        />
      ) : null}
      {activePlan ? <PlanDetail key={activePlan.id} plan={activePlan} /> : null}
      {creatingNew && visiblePlans[0] ? (
        <button
          type="button"
          className="mx-auto text-[12px] font-medium text-pen"
          onClick={() => setCreatingNew(false)}
        >
          返回最近一份计划
        </button>
      ) : null}
      {!plans.isLoading && !plans.isError && visiblePlans.length === 0 && !suggestions.data ? (
        <p className="py-2 text-center text-[12px] text-pencil">
          还没有学习计划；生成建议后可创建第一份。
        </p>
      ) : null}
      {!creatingNew && visiblePlans.length > 1 ? (
        <p className="text-center text-[11px] text-pencil">
          当前显示最近一份计划；更早的计划暂未提供独立历史列表。
        </p>
      ) : null}
    </div>
  );
}

/** 单份计划的确认与条目状态操作。 */
function PlanDetail({ plan }: { plan: Schemas["PlanOut"] }) {
  const confirm = useConfirmPlan(plan.id);
  const updateItem = useUpdatePlanItem(plan.id);
  const items = plan.items ?? [];
  const completed = items.filter((item) => item.status === "completed").length;
  const progress = items.length ? completed / items.length : 0;
  const draft = plan.status === "draft";
  // 完成后仍允许恢复已完成/跳过的条目；恢复任一项会由后端把计划重新打开。
  const editable =
    plan.status === "confirmed" || plan.status === "in_progress" || plan.status === "completed";

  return (
    <Card>
      <CardBody className="flex flex-col gap-4">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h2 className="text-[15px] font-semibold text-ink">{plan.title}</h2>
            <p className="mt-1 text-[11px] text-pencil">
              {plan.plan_date} · 可用 {plan.available_minutes} 分钟 · {completed}/{items.length}{" "}
              项完成
            </p>
          </div>
          <Tag tone={draft ? "warn" : plan.status === "completed" ? "muted" : "info"}>
            {PLAN_STATUS_LABELS[plan.status] ?? plan.status}
          </Tag>
        </div>
        <Progress value={progress} hint={`${Math.round(progress * 100)}%`} />
        {draft ? (
          <div className="flex flex-wrap items-center justify-between gap-3 rounded-btn bg-paper px-3 py-3">
            <p className="text-[12px] leading-relaxed text-pencil">
              确认后才会显示在今日计划摘要中；重复确认是幂等的。
            </p>
            <Button
              size="sm"
              disabled={confirm.isPending}
              onClick={() => confirm.mutate()}
              icon={<Icon icon={Check} size="sm" />}
            >
              {confirm.isPending ? "确认中…" : "确认计划"}
            </Button>
          </div>
        ) : null}
        <ul className="flex flex-col divide-y divide-line-soft">
          {items.map((item) => (
            <li
              key={item.id}
              className="flex flex-wrap items-center gap-3 py-3 first:pt-0 last:pb-0"
            >
              <span
                className={`flex h-7 w-7 shrink-0 items-center justify-center rounded-full ${item.status === "completed" ? "bg-pen-soft text-pen" : "text-pencil"}`}
              >
                <Icon
                  icon={
                    item.status === "completed"
                      ? Check
                      : item.status === "in_progress"
                        ? Play
                        : Circle
                  }
                  size="sm"
                />
              </span>
              <div className="min-w-0 flex-1">
                <p
                  className={`text-[14px] font-medium ${item.status === "completed" || item.status === "skipped" ? "text-pencil line-through" : "text-ink"}`}
                >
                  {item.title}
                </p>
                <p className="mt-0.5 text-[11px] text-pencil">
                  {PLAN_ITEM_STATUS_LABELS[item.status] ?? item.status} · 预计{" "}
                  {item.estimated_minutes} 分钟
                  {item.actual_seconds > 0
                    ? ` · 已专注 ${formatActualSeconds(item.actual_seconds)}`
                    : ""}
                </p>
              </div>
              {editable && item.status !== "completed" && item.status !== "skipped" ? (
                <div className="flex items-center gap-1">
                  <Link
                    to="/focus"
                    search={{
                      ddl: item.ddl_id ?? undefined,
                      subtask: item.subtask_id ?? undefined,
                      planItem: item.id,
                    }}
                    aria-label={`专注：${item.title}`}
                    className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-pen-soft hover:text-pen"
                  >
                    <UiIcon icon={Timer} size="sm" />
                  </Link>
                  {item.status === "pending" ? (
                    <Button
                      size="sm"
                      variant="ghost"
                      disabled={updateItem.isPending}
                      onClick={() =>
                        updateItem.mutate({ itemId: item.id, body: { status: "in_progress" } })
                      }
                    >
                      开始
                    </Button>
                  ) : null}
                  <Button
                    size="sm"
                    variant="secondary"
                    disabled={updateItem.isPending}
                    onClick={() =>
                      updateItem.mutate({ itemId: item.id, body: { status: "completed" } })
                    }
                  >
                    完成
                  </Button>
                  <Button
                    size="sm"
                    variant="ghost"
                    disabled={updateItem.isPending}
                    onClick={() =>
                      updateItem.mutate({ itemId: item.id, body: { status: "skipped" } })
                    }
                  >
                    跳过
                  </Button>
                </div>
              ) : null}
              {editable && (item.status === "completed" || item.status === "skipped") ? (
                <Button
                  size="sm"
                  variant="ghost"
                  disabled={updateItem.isPending}
                  onClick={() =>
                    updateItem.mutate({ itemId: item.id, body: { status: "pending" } })
                  }
                >
                  恢复
                </Button>
              ) : null}
            </li>
          ))}
        </ul>
        {items.length === 0 ? (
          <p className="py-3 text-center text-[12px] text-pencil">这份计划还没有条目。</p>
        ) : null}
        <p className="text-[11px] leading-relaxed text-pencil">
          “完成”只更新计划项，不会自动完成对应 DDL；需要时请回到待办详情确认。
        </p>
      </CardBody>
    </Card>
  );
}
