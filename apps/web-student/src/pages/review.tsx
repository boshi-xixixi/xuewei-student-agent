import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import { Button, Card, CardBody, Icon, Input, SkeletonList, Tag } from "@xuewei/ui";
import { ArrowLeft, Check, ChevronRight, Pencil, Plus, RotateCcw, Trash2 } from "lucide-react";
import { type FormEvent, useEffect, useRef, useState } from "react";
import { friendlyErrorMessage, PageState } from "../components/page-state";
import {
  formatNextReview,
  knowledgeAccuracy,
  newReviewClientId,
  parseListInput,
  REVIEW_RATINGS,
  REVIEW_STATUS_LABELS,
  validateReviewCard,
} from "../lib/review";
import {
  useArchiveReviewCard,
  useCreateReviewCard,
  useDeleteReviewCard,
  useKnowledgeStats,
  useReviewCards,
  useReviewQueue,
  useSubmitReview,
  useUpdateReviewCard,
} from "../lib/review-hooks";

/** 复习页：今日队列、全部卡片和知识点统计共用真实接口。 */
export function ReviewPage() {
  const [tab, setTab] = useState<"queue" | "cards" | "knowledge">("queue");
  const queue = useReviewQueue();
  const cards = useReviewCards();
  const knowledge = useKnowledgeStats();
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });
  const [editing, setEditing] = useState<Schemas["ReviewCardOut"] | "new" | null>(null);
  const [courseFilter, setCourseFilter] = useState("");

  return (
    <div className="mx-auto flex w-full max-w-3xl flex-col gap-6">
      <Link
        to="/me"
        className="inline-flex w-fit items-center gap-1.5 text-[13px] text-pencil hover:text-ink"
      >
        <Icon icon={ArrowLeft} size="sm" />
        返回我的
      </Link>
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="mb-1 text-[13px] text-pencil">先回想，再看答案；间隔由真实复习记录计算</p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">复习卡</h1>
        </div>
        <Button size="sm" onClick={() => setEditing("new")} icon={<Icon icon={Plus} size="sm" />}>
          新建卡片
        </Button>
      </header>

      <div
        role="tablist"
        aria-label="复习内容"
        className="flex gap-1 overflow-x-auto border-b border-line"
      >
        {[
          ["queue", `今日复习${queue.data?.total_due ? ` · ${queue.data.total_due}` : ""}`],
          ["cards", "全部卡片"],
          ["knowledge", "知识点"],
        ].map(([id, label]) => (
          <button
            key={id}
            type="button"
            role="tab"
            aria-selected={tab === id}
            onClick={() => setTab(id as typeof tab)}
            className={`relative min-h-11 shrink-0 px-3 text-[13px] ${tab === id ? "font-semibold text-ink" : "text-pencil hover:text-ink"}`}
          >
            {label}
            {tab === id ? (
              <span className="absolute inset-x-3 -bottom-px h-0.5 rounded-full bg-pen" />
            ) : null}
          </button>
        ))}
      </div>

      {editing ? (
        <CardForm
          card={editing === "new" ? undefined : editing}
          courses={courses.data ?? []}
          onCancel={() => setEditing(null)}
          onSaved={() => setEditing(null)}
        />
      ) : null}

      {tab === "queue" ? <QueuePanel onEdit={(card) => setEditing(card)} /> : null}

      {tab === "cards" ? (
        <CardList
          cards={cards.data ?? []}
          loading={cards.isLoading}
          error={cards.isError}
          onRetry={() => void cards.refetch()}
          onEdit={(card) => setEditing(card)}
          courses={courses.data ?? []}
          courseFilter={courseFilter}
          onCourseFilterChange={setCourseFilter}
        />
      ) : null}

      {tab === "knowledge" ? (
        <KnowledgePanel
          stats={knowledge.data ?? []}
          loading={knowledge.isLoading}
          error={knowledge.isError}
          onRetry={() => void knowledge.refetch()}
        />
      ) : null}
    </div>
  );
}

/** 今日队列：每次只展示一张，评分后显示间隔反馈再前进。 */
function QueuePanel({ onEdit }: { onEdit: (card: Schemas["ReviewCardOut"]) => void }) {
  const queue = useReviewQueue();
  const [reviewedCard, setReviewedCard] = useState<Schemas["ReviewCardOut"] | null>(null);
  const [revealed, setRevealed] = useState(false);
  const [feedback, setFeedback] = useState<{ title: string; interval: number } | null>(null);
  const clientReviewId = useRef<string>("");
  const startedAt = useRef<number>(Date.now());
  const currentCard = queue.data?.items[0] ?? null;
  const submit = useSubmitReview(currentCard?.id ?? reviewedCard?.id ?? "");
  const items = queue.data?.items ?? [];
  // 评分后队列刷新会移除当前卡；反馈期间保留快照，避免跳题或提前显示完成态。
  const card = feedback && reviewedCard ? reviewedCard : currentCard;

  const cardId = card?.id;
  const feedbackCardId = feedback ? reviewedCard?.id : null;
  // 只有真正进入下一张卡才重置；评分后的队列刷新会暂时改变 currentCard，不能清除反馈。
  useEffect(() => {
    if (!cardId || feedbackCardId === cardId) return;
    setRevealed(false);
    setFeedback(null);
    startedAt.current = Date.now();
    clientReviewId.current = newReviewClientId(cardId);
    setReviewedCard(null);
  }, [cardId, feedbackCardId]);

  if (queue.isLoading) return <SkeletonList rows={3} />;
  if (queue.isError) {
    return (
      <PageState
        kind="network"
        embedded
        title="今日队列暂时没有加载"
        description={friendlyErrorMessage(queue.error)}
        onRetry={() => void queue.refetch()}
      />
    );
  }
  if (!card) {
    return (
      <Card>
        <CardBody className="py-12 text-center">
          <Icon icon={Check} size="lg" className="mx-auto mb-3 text-pen" />
          <p className="text-[15px] font-semibold text-ink">今天的到期卡片都复习完了</p>
          <p className="mt-1 text-[12px] text-pencil">
            新卡片默认立即到期；以后可在“全部卡片”中查看下次复习时间。
          </p>
        </CardBody>
      </Card>
    );
  }

  /** 提交当前评分；成功后保留反馈，用户点击下一张再继续。 */
  function rate(rating: number) {
    if (!card || feedback) return;
    const seconds = Math.max(1, Math.round((Date.now() - startedAt.current) / 1000));
    submit.mutate(
      { rating, clientReviewId: clientReviewId.current, timeSpentSec: seconds },
      {
        onSuccess: (log) => {
          setReviewedCard(card);
          setFeedback({
            title: rating >= 3 ? "已记住" : "已安排再次复习",
            interval: log.interval_after,
          });
        },
      },
    );
  }

  /** 评分后重新读取队列，从第一张剩余到期卡继续，避免旧下标跳题。 */
  async function next() {
    setFeedback(null);
    setRevealed(false);
    setReviewedCard(null);
    await queue.refetch();
  }

  return (
    <div className="flex flex-col gap-4">
      <div className="flex items-center justify-between text-[12px] text-pencil">
        <span>
          当前列表 {items.length} 张
          {queue.data && queue.data.total_due > items.length
            ? ` · 共 ${queue.data.total_due} 张到期`
            : ""}
        </span>
        <button
          type="button"
          onClick={() => onEdit(card)}
          className="inline-flex items-center gap-1 text-pen"
        >
          <Icon icon={Pencil} size="sm" />
          编辑卡片
        </button>
      </div>
      <Card>
        <CardBody className="flex min-h-[300px] flex-col gap-5 py-7">
          <div className="flex flex-wrap gap-2">
            {card.knowledge_points.map((point) => (
              <Tag key={point} tone="info">
                {point}
              </Tag>
            ))}
            {card.source_type !== "manual" ? <Tag tone="muted">有原文来源</Tag> : null}
          </div>
          <h2 className="whitespace-pre-wrap text-[20px] font-semibold leading-relaxed text-ink">
            {card.question}
          </h2>
          {!revealed && !feedback ? (
            <div className="mt-auto flex justify-center border-t border-line-soft pt-5">
              <Button variant="secondary" onClick={() => setRevealed(true)}>
                先回想，再显示答案
              </Button>
            </div>
          ) : null}
          {revealed || feedback ? (
            <div className="mt-auto flex flex-col gap-3 border-t border-line-soft pt-5">
              <p className="whitespace-pre-wrap text-[14px] leading-[1.85] text-ink-soft">
                {card.answer}
              </p>
              {card.evidence ? (
                <details className="text-[12px] text-pencil">
                  <summary>查看原文依据</summary>
                  <p className="mt-2 whitespace-pre-wrap leading-relaxed">{card.evidence}</p>
                </details>
              ) : null}
            </div>
          ) : null}
          {feedback ? (
            <div className="rounded-btn bg-pen-soft px-4 py-3 text-center">
              <p className="text-[14px] font-semibold text-pen">{feedback.title}</p>
              <p className="mt-1 text-[12px] text-pencil">
                下次复习安排在 {feedback.interval} 天后
              </p>
              <Button
                size="sm"
                className="mt-3"
                onClick={next}
                icon={<Icon icon={ChevronRight} size="sm" />}
              >
                下一张
              </Button>
            </div>
          ) : null}
        </CardBody>
      </Card>
      {revealed && !feedback ? (
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-5">
          {REVIEW_RATINGS.map((rating) => (
            <button
              key={rating.value}
              type="button"
              disabled={submit.isPending}
              onClick={() => rate(rating.value)}
              className="rounded-btn border border-line-strong bg-surface px-2 py-3 text-center hover:border-pen hover:bg-pen-soft disabled:opacity-45"
            >
              <span className="block text-[13px] font-semibold text-ink">
                {submit.isPending ? "提交中…" : rating.label}
              </span>
              <span className="mt-1 block text-[10px] text-pencil">{rating.hint}</span>
            </button>
          ))}
        </div>
      ) : null}
    </div>
  );
}

/** 全部卡片列表与课程筛选、归档和删除。 */
function CardList({
  cards,
  loading,
  error,
  onRetry,
  onEdit,
  courses,
  courseFilter,
  onCourseFilterChange,
}: {
  cards: Schemas["ReviewCardOut"][];
  loading: boolean;
  error: boolean;
  onRetry: () => void;
  onEdit: (card: Schemas["ReviewCardOut"]) => void;
  courses: Schemas["CourseOut"][];
  courseFilter: string;
  onCourseFilterChange: (id: string) => void;
}) {
  const filtered = cards.filter((card) => !courseFilter || card.course_id === courseFilter);
  if (loading) return <SkeletonList rows={4} />;
  if (error)
    return <PageState kind="network" embedded title="卡片暂时没有加载" onRetry={onRetry} />;
  return (
    <div className="flex flex-col gap-3">
      <select
        aria-label="按课程筛选复习卡"
        value={courseFilter}
        onChange={(event) => onCourseFilterChange(event.target.value)}
        className="h-9 w-fit rounded-btn border border-line-strong bg-surface px-3 text-[12px] text-ink"
      >
        <option value="">全部课程</option>
        {courses.map((course) => (
          <option key={course.id} value={course.id}>
            {course.name}
          </option>
        ))}
      </select>
      {filtered.length === 0 ? (
        <p className="py-8 text-center text-[13px] text-pencil">还没有符合条件的卡片。</p>
      ) : null}
      {filtered.map((card) => (
        <CardRow key={card.id} card={card} onEdit={() => onEdit(card)} />
      ))}
    </div>
  );
}

/** 单张卡片管理行。 */
function CardRow({ card, onEdit }: { card: Schemas["ReviewCardOut"]; onEdit: () => void }) {
  const archive = useArchiveReviewCard();
  const remove = useDeleteReviewCard();
  return (
    <Card className="px-4 py-4">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1">
          <div className="mb-2 flex flex-wrap gap-2">
            <Tag tone={card.status === "confirmed" ? "info" : "muted"}>
              {REVIEW_STATUS_LABELS[card.status] ?? card.status}
            </Tag>
            {card.knowledge_points.map((point) => (
              <Tag key={point} tone="muted">
                {point}
              </Tag>
            ))}
          </div>
          <h3 className="text-[14px] font-semibold leading-relaxed text-ink">{card.question}</h3>
          <p className="mt-1 line-clamp-2 text-[12px] leading-relaxed text-pencil">{card.answer}</p>
          <p className="mt-2 text-[11px] text-pencil">
            下次复习 {formatNextReview(card.next_review_at)} · 间隔 {card.interval_days} 天 ·
            连续记住 {card.correct_streak} 次
          </p>
        </div>
        <div className="flex items-center gap-1">
          <button
            type="button"
            aria-label={`编辑卡片：${card.question}`}
            onClick={onEdit}
            className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink"
          >
            <Icon icon={Pencil} size="sm" />
          </button>
          {card.status !== "archived" ? (
            <button
              type="button"
              aria-label={`归档卡片：${card.question}`}
              disabled={archive.isPending}
              onClick={() => archive.mutate(card.id)}
              className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink"
            >
              <Icon icon={RotateCcw} size="sm" />
            </button>
          ) : null}
          <button
            type="button"
            aria-label={`删除卡片：${card.question}`}
            disabled={remove.isPending}
            onClick={() => {
              if (window.confirm("删除这张卡片及其全部复习记录？如需保留历史，请取消并改用归档。"))
                remove.mutate(card.id);
            }}
            className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-redpen-soft hover:text-redpen"
          >
            <Icon icon={Trash2} size="sm" />
          </button>
        </div>
      </div>
    </Card>
  );
}

/** 知识点统计；正确率只来自真实评分日志。 */
function KnowledgePanel({
  stats,
  loading,
  error,
  onRetry,
}: {
  stats: Schemas["KnowledgeStatOut"][];
  loading: boolean;
  error: boolean;
  onRetry: () => void;
}) {
  if (loading) return <SkeletonList rows={3} />;
  if (error)
    return <PageState kind="network" embedded title="知识点统计暂时没有加载" onRetry={onRetry} />;
  if (stats.length === 0)
    return <p className="py-8 text-center text-[13px] text-pencil">暂无已确认卡片或知识点。</p>;
  return (
    <Card>
      <div className="divide-y divide-line-soft">
        {stats.map((stat) => (
          <div key={stat.key} className="flex flex-wrap items-center gap-3 px-4 py-3.5">
            <div className="min-w-0 flex-1">
              <p className="text-[14px] font-medium text-ink">{stat.key}</p>
              <p className="mt-1 text-[11px] text-pencil">
                {stat.card_count} 张卡 · {stat.review_count} 次评分 · {stat.due_count} 张到期
              </p>
            </div>
            <Tag tone={stat.due_count > 0 ? "warn" : "muted"}>{knowledgeAccuracy(stat)}</Tag>
          </div>
        ))}
      </div>
    </Card>
  );
}

/** 新建或编辑手动卡片；复习算法字段不允许直接编辑。 */
function CardForm({
  card,
  courses,
  onCancel,
  onSaved,
}: {
  card?: Schemas["ReviewCardOut"];
  courses: Schemas["CourseOut"][];
  onCancel: () => void;
  onSaved: () => void;
}) {
  const create = useCreateReviewCard();
  const update = useUpdateReviewCard();
  const [question, setQuestion] = useState(card?.question ?? "");
  const [answer, setAnswer] = useState(card?.answer ?? "");
  const [courseId, setCourseId] = useState(card?.course_id ?? "");
  const [points, setPoints] = useState(card?.knowledge_points.join("，") ?? "");
  const [tags, setTags] = useState(card?.tags.join("，") ?? "");
  const [status, setStatus] = useState(card?.status ?? "confirmed");
  const [error, setError] = useState<string | null>(null);

  /** 校验并提交内容；编辑时不重置 next_review_at、ease 等算法状态。 */
  function submit(event: FormEvent) {
    event.preventDefault();
    const validation = validateReviewCard(question, answer);
    if (validation) return setError(validation);
    setError(null);
    const knowledgePoints = parseListInput(points);
    const tagList = parseListInput(tags);
    if (card) {
      update.mutate(
        {
          cardId: card.id,
          body: {
            question: question.trim(),
            answer: answer.trim(),
            knowledge_points: knowledgePoints,
            tags: tagList,
            status: status as Schemas["ReviewCardUpdate"]["status"],
          },
        },
        { onSuccess: onSaved },
      );
      return;
    }
    create.mutate(
      {
        question: question.trim(),
        answer: answer.trim(),
        course_id: courseId || null,
        knowledge_points: knowledgePoints,
        tags: tagList,
        source_type: "manual",
        status: "confirmed",
      },
      { onSuccess: onSaved },
    );
  }

  return (
    <Card className="border-pen/30 px-4 py-4">
      <form onSubmit={submit} className="flex flex-col gap-3">
        <h2 className="text-[15px] font-semibold text-ink">{card ? "编辑复习卡" : "新建复习卡"}</h2>
        <label htmlFor="review-question" className="text-[12px] text-pencil">
          问题
          <textarea
            id="review-question"
            value={question}
            onChange={(e) => setQuestion(e.target.value)}
            maxLength={4000}
            rows={2}
            className="mt-1.5 w-full resize-y rounded-btn border border-line-strong bg-surface px-3 py-2 text-[13px] text-ink focus:border-pen focus:outline-none"
            placeholder="例如：什么是动态规划的最优子结构？"
          />
        </label>
        <label htmlFor="review-answer" className="text-[12px] text-pencil">
          答案
          <textarea
            id="review-answer"
            value={answer}
            onChange={(e) => setAnswer(e.target.value)}
            maxLength={8000}
            rows={3}
            className="mt-1.5 w-full resize-y rounded-btn border border-line-strong bg-surface px-3 py-2 text-[13px] leading-relaxed text-ink focus:border-pen focus:outline-none"
          />
        </label>
        <div className="grid gap-3 sm:grid-cols-2">
          {!card ? (
            <label htmlFor="review-course" className="text-[12px] text-pencil">
              课程（可选）
              <select
                id="review-course"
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
          <label htmlFor="review-points" className="text-[12px] text-pencil">
            知识点（逗号分隔）
            <Input
              id="review-points"
              className="mt-1.5"
              value={points}
              onChange={(e) => setPoints(e.target.value)}
              placeholder="例如：动态规划，最优子结构"
            />
          </label>
          <label htmlFor="review-tags" className="text-[12px] text-pencil">
            标签（逗号分隔）
            <Input
              id="review-tags"
              className="mt-1.5"
              value={tags}
              onChange={(e) => setTags(e.target.value)}
              placeholder="例如：算法，期末"
            />
          </label>
          {card ? (
            <label htmlFor="review-status" className="text-[12px] text-pencil">
              状态
              <select
                id="review-status"
                value={status}
                onChange={(e) => setStatus(e.target.value)}
                className="mt-1.5 h-10 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink"
              >
                <option value="confirmed">已确认</option>
                <option value="draft">草稿</option>
                <option value="archived">已归档</option>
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
          <Button type="submit" size="sm" disabled={create.isPending || update.isPending}>
            {create.isPending || update.isPending ? "保存中…" : "保存"}
          </Button>
        </div>
      </form>
    </Card>
  );
}
