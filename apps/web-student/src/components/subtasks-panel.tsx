import { Link } from "@tanstack/react-router";
import type { Schemas } from "@xuewei/api-client";
import { Button, Card, CardBody, Checkbox, Icon, Input, SkeletonList, Tag } from "@xuewei/ui";
import { ArrowDown, ArrowUp, Check, Pencil, Play, Plus, Sparkles, Trash2 } from "lucide-react";
import { type FormEvent, useState } from "react";
import { moveSubtaskId, validateSubtask } from "../lib/subtask";
import {
  useAiCandidates,
  useConfirmCandidates,
  useCreateSubtask,
  useDeleteSubtask,
  useReorderSubtasks,
  useSubtasks,
  useUpdateSubtask,
} from "../lib/subtask-hooks";
import { friendlyErrorMessage, PageState } from "./page-state";

/** DDL 详情中的子任务、排序与 AI 候选确认面板。 */
export function SubtasksPanel({ ddlId }: { ddlId: string }) {
  const subtasks = useSubtasks(ddlId);
  const ai = useAiCandidates(ddlId);
  const [showAi, setShowAi] = useState(false);
  const rows = subtasks.data ?? [];

  if (subtasks.isLoading) return <SkeletonList rows={3} />;
  if (subtasks.isError) {
    return (
      <PageState
        kind="network"
        embedded
        title="子任务暂时没有加载"
        description={friendlyErrorMessage(subtasks.error)}
        onRetry={() => void subtasks.refetch()}
      />
    );
  }

  const completed = rows.filter((row) => row.status === "completed").length;
  const estimated = rows.reduce((sum, row) => sum + (row.estimated_minutes ?? 0), 0);

  return (
    <Card>
      <CardBody className="flex flex-col gap-4">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h2 className="text-[15px] font-semibold text-ink">拆分任务</h2>
            <p className="mt-1 text-[11px] text-pencil">
              {rows.length
                ? `${completed}/${rows.length} 项完成`
                : "把下一步拆成能立即开始的小动作"}
              {estimated > 0 ? ` · 已估 ${estimated} 分钟` : ""}
            </p>
          </div>
          <Button
            size="sm"
            variant="secondary"
            onClick={() => {
              setShowAi((open) => !open);
              if (!showAi && !ai.data && !ai.isPending) {
                ai.mutate({ max_items: 5, use_course_context: true });
              }
            }}
            disabled={ai.isPending}
            icon={<Icon icon={Sparkles} size="sm" />}
          >
            {ai.isPending ? "生成候选中…" : showAi ? "收起 AI 拆解" : "AI 拆解"}
          </Button>
        </div>

        {showAi ? (
          <AiCandidates
            ai={ai}
            ddlId={ddlId}
            onConfirmed={() => {
              ai.reset();
              setShowAi(false);
            }}
          />
        ) : null}
        <NewSubtaskForm ddlId={ddlId} position={rows.length} />

        {rows.length === 0 ? (
          <p className="rounded-btn bg-paper px-3 py-4 text-center text-[12px] leading-relaxed text-pencil">
            还没有子任务。可以手动添加，或生成 AI 候选；候选只有经你勾选确认后才会保存。
          </p>
        ) : (
          <ul className="flex flex-col divide-y divide-line-soft">
            {rows.map((row, index) => (
              <SubtaskRow
                key={row.id}
                row={row}
                ddlId={ddlId}
                orderedIds={rows.map((item) => item.id)}
                isFirst={index === 0}
                isLast={index === rows.length - 1}
              />
            ))}
          </ul>
        )}
      </CardBody>
    </Card>
  );
}

/** 手动新增子任务；预计时间可留空，不伪造精确耗时。 */
function NewSubtaskForm({ ddlId, position }: { ddlId: string; position: number }) {
  const create = useCreateSubtask(ddlId);
  const [title, setTitle] = useState("");
  const [minutes, setMinutes] = useState("25");
  const [error, setError] = useState<string | null>(null);

  /** 校验后提交，成功清空标题并保留下次默认 25 分钟。 */
  function submit(event: FormEvent) {
    event.preventDefault();
    const validation = validateSubtask(title, minutes);
    if (validation) return setError(validation);
    setError(null);
    create.mutate(
      {
        title: title.trim(),
        position,
        estimated_minutes: minutes.trim() ? Number(minutes) : null,
      },
      {
        onSuccess: () => setTitle(""),
      },
    );
  }

  return (
    <form onSubmit={submit} className="flex flex-col gap-2 rounded-btn border border-line-soft p-3">
      <div className="flex flex-col gap-2 sm:flex-row">
        <label htmlFor={`new-subtask-${ddlId}`} className="sr-only">
          新子任务标题
        </label>
        <Input
          id={`new-subtask-${ddlId}`}
          value={title}
          onChange={(event) => setTitle(event.target.value)}
          maxLength={300}
          placeholder="下一步要做什么？例如：读完第三章并整理 5 个问题"
          className="flex-1"
        />
        <label htmlFor={`new-subtask-minutes-${ddlId}`} className="sr-only">
          预计分钟
        </label>
        <Input
          id={`new-subtask-minutes-${ddlId}`}
          type="number"
          min={1}
          max={600}
          step={1}
          value={minutes}
          onChange={(event) => setMinutes(event.target.value)}
          className="sm:w-24"
          aria-label="预计分钟"
        />
        <Button
          type="submit"
          size="sm"
          disabled={create.isPending}
          icon={<Icon icon={Plus} size="sm" />}
        >
          添加
        </Button>
      </div>
      {error ? (
        <p role="alert" className="text-[11px] text-redpen">
          {error}
        </p>
      ) : null}
    </form>
  );
}

/** 单条子任务：完成、编辑、上下移动和删除。 */
function SubtaskRow({
  row,
  ddlId,
  orderedIds,
  isFirst,
  isLast,
}: {
  row: Schemas["SubtaskOut"];
  ddlId: string;
  orderedIds: string[];
  isFirst: boolean;
  isLast: boolean;
}) {
  const update = useUpdateSubtask(ddlId);
  const remove = useDeleteSubtask(ddlId);
  const reorder = useReorderSubtasks(ddlId);
  const [editing, setEditing] = useState(false);
  const [title, setTitle] = useState(row.title);
  const [minutes, setMinutes] = useState(
    row.estimated_minutes ? String(row.estimated_minutes) : "",
  );
  const [error, setError] = useState<string | null>(null);
  const done = row.status === "completed";

  /** 保存编辑后的标题与预计时间。 */
  function saveEdit(event: FormEvent) {
    event.preventDefault();
    const validation = validateSubtask(title, minutes);
    if (validation) return setError(validation);
    update.mutate(
      {
        subtaskId: row.id,
        body: { title: title.trim(), estimated_minutes: minutes.trim() ? Number(minutes) : null },
      },
      { onSuccess: () => setEditing(false) },
    );
  }

  /** 与相邻项交换位置，然后提交完整有序 ID。 */
  function move(offset: -1 | 1) {
    const ids = moveSubtaskId(orderedIds, row.id, offset);
    if (ids.join("|") !== orderedIds.join("|")) reorder.mutate(ids);
  }

  if (editing) {
    return (
      <li className="py-3">
        <form onSubmit={saveEdit} className="flex flex-col gap-2">
          <div className="flex flex-col gap-2 sm:flex-row">
            <Input
              value={title}
              onChange={(event) => setTitle(event.target.value)}
              maxLength={300}
              aria-label="子任务标题"
              className="flex-1"
            />
            <Input
              type="number"
              min={1}
              max={600}
              value={minutes}
              onChange={(event) => setMinutes(event.target.value)}
              aria-label="预计分钟"
              className="sm:w-24"
            />
          </div>
          {error ? (
            <p role="alert" className="text-[11px] text-redpen">
              {error}
            </p>
          ) : null}
          <div className="flex justify-end gap-2">
            <Button
              type="button"
              size="sm"
              variant="ghost"
              onClick={() => {
                setEditing(false);
                setError(null);
              }}
            >
              取消
            </Button>
            <Button type="submit" size="sm" disabled={update.isPending}>
              保存
            </Button>
          </div>
        </form>
      </li>
    );
  }

  return (
    <li
      data-subtask-id={row.id}
      className="flex flex-wrap items-center gap-2 py-3 first:pt-0 last:pb-0"
    >
      <Checkbox
        checked={done}
        label={done ? `恢复子任务：${row.title}` : `完成子任务：${row.title}`}
        disabled={update.isPending || row.status === "dismissed"}
        onChange={(checked) =>
          update.mutate({ subtaskId: row.id, body: { status: checked ? "completed" : "pending" } })
        }
      />
      <div className="min-w-0 flex-1">
        <p
          className={`text-[13px] leading-relaxed ${done ? "text-pencil line-through" : "text-ink"}`}
        >
          {row.title}
        </p>
        <p className="mt-0.5 text-[11px] text-pencil">
          {row.estimated_minutes ? `预计 ${row.estimated_minutes} 分钟` : "未估时"}
          {row.actual_seconds > 0
            ? ` · 实际专注约 ${Math.round(row.actual_seconds / 60)} 分钟`
            : ""}
          {row.source === "ai_confirmed" ? " · 已确认的 AI 拆分" : ""}
        </p>
      </div>
      {row.status === "dismissed" ? <Tag tone="muted">已放弃</Tag> : null}
      <div className="flex items-center gap-0.5">
        <Link
          to="/focus"
          search={{ ddl: ddlId, subtask: row.id, planItem: undefined }}
          aria-label={`专注：${row.title}`}
          className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-pen-soft hover:text-pen"
        >
          <Icon icon={Play} size="sm" />
        </Link>
        <button
          type="button"
          aria-label={`上移：${row.title}`}
          disabled={isFirst || reorder.isPending}
          onClick={() => move(-1)}
          className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover disabled:opacity-30"
        >
          <Icon icon={ArrowUp} size="sm" />
        </button>
        <button
          type="button"
          aria-label={`下移：${row.title}`}
          disabled={isLast || reorder.isPending}
          onClick={() => move(1)}
          className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover disabled:opacity-30"
        >
          <Icon icon={ArrowDown} size="sm" />
        </button>
        <button
          type="button"
          aria-label={`编辑：${row.title}`}
          onClick={() => setEditing(true)}
          className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink"
        >
          <Icon icon={Pencil} size="sm" />
        </button>
        <button
          type="button"
          aria-label={`删除：${row.title}`}
          disabled={remove.isPending}
          onClick={() => {
            if (window.confirm("删除这个子任务？历史计划中的标题快照会保留。"))
              remove.mutate(row.id);
          }}
          className="flex h-8 w-8 items-center justify-center rounded-btn text-pencil hover:bg-redpen-soft hover:text-redpen disabled:opacity-45"
        >
          <Icon icon={Trash2} size="sm" />
        </button>
      </div>
    </li>
  );
}

/** AI 候选列表；默认全选，只有确认按钮会写入正式任务。 */
function AiCandidates({
  ai,
  ddlId,
  onConfirmed,
}: {
  ai: ReturnType<typeof useAiCandidates>;
  ddlId: string;
  onConfirmed: () => void;
}) {
  const confirm = useConfirmCandidates(ddlId);
  const candidates = ai.data?.candidates ?? [];
  const [selected, setSelected] = useState<ReadonlySet<number>>(new Set());
  const [initializedFor, setInitializedFor] = useState<unknown>(null);

  // 新候选返回后默认全选；同一响应不重复重置用户的勾选。
  if (ai.data && initializedFor !== ai.data) {
    setInitializedFor(ai.data);
    setSelected(new Set(candidates.map((_, index) => index)));
  }

  if (ai.isPending)
    return (
      <p className="rounded-btn bg-paper px-3 py-4 text-center text-[12px] text-pencil">
        正在依据任务描述和已授权课程纪要生成候选…
      </p>
    );
  if (ai.isError)
    return (
      <p role="alert" className="text-[12px] text-redpen">
        {friendlyErrorMessage(ai.error, "AI 拆解失败，可稍后重试或手动添加")}
      </p>
    );
  if (candidates.length === 0)
    return <p className="text-[12px] text-pencil">没有生成候选，可以手动拆分。</p>;

  return (
    <div className="flex flex-col gap-3 rounded-btn border border-pen/25 bg-pen-soft/40 p-3">
      <p className="text-[11px] leading-relaxed text-pencil">
        以下只是候选，尚未保存。勾选后点击“确认添加”，不会自动创建任务或修改 DDL。
      </p>
      <ul className="flex flex-col gap-2">
        {candidates.map((candidate, index) => (
          <li
            key={candidate.evidence ? `${candidate.title}-${candidate.evidence}` : candidate.title}
            className="flex items-start gap-2.5"
          >
            <Checkbox
              checked={selected.has(index)}
              label={`选择候选：${candidate.title}`}
              onChange={(checked) =>
                setSelected((previous) => {
                  const next = new Set(previous);
                  if (checked) next.add(index);
                  else next.delete(index);
                  return next;
                })
              }
            />
            <div className="min-w-0 flex-1">
              <p className="text-[13px] font-medium text-ink">{candidate.title}</p>
              <p className="mt-0.5 text-[11px] leading-relaxed text-pencil">
                约 {candidate.estimated_minutes} 分钟 · 依据：{candidate.evidence}
              </p>
            </div>
          </li>
        ))}
      </ul>
      <div className="flex justify-end">
        <Button
          size="sm"
          disabled={selected.size === 0 || confirm.isPending}
          onClick={() =>
            confirm.mutate(
              candidates.filter((_, index) => selected.has(index)),
              {
                onSuccess: onConfirmed,
              },
            )
          }
          icon={<Icon icon={Check} size="sm" />}
        >
          {confirm.isPending ? "保存中…" : `确认添加 ${selected.size} 项`}
        </Button>
      </div>
    </div>
  );
}
