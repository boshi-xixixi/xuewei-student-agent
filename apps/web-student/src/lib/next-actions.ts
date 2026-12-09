import type { Schemas } from "@xuewei/api-client";

/** 下一步建议只包含展示文案和将要发送的问题，不携带或修改业务记录。 */
export interface NextAction {
  /** 用于列表渲染和埋点区分的稳定标识 */
  id: string;
  /** 界面上的短标题 */
  label: string;
  /** 用户点击后发送给学委的完整问题 */
  question: string;
}

type Todo = Schemas["DdlOut"];
type Notice = Schemas["NoticeOut"];
type Recording = Schemas["RecordingOut"];
type Minute = Schemas["MinuteListItem"];
type Course = Schemas["CourseOccurrence"];

/**
 * 根据单条待办生成可直接追问的问题。
 * 逾期时优先讨论补救，避免继续用截止时间制造焦虑。
 */
export function buildTodoQuestion(todo: Pick<Todo, "title" | "is_overdue">): string {
  return todo.is_overdue
    ? `「${todo.title}」已经过了截止时间。我现在该怎么补救？请只依据现有记录回答。`
    : `我准备先处理「${todo.title}」。帮我拆成现在就能开始的几步，并提醒我截止时间。`;
}

/**
 * 从真实待办、通知、录音和今日课程中生成最多三条下一步。
 * 优先级与移动端保持一致：最近截止 → 待确认通知 → 待整理录音 → 今日课程 → 通用问题。
 * 所有集合都允许为空，任一接口失败时调用方仍可使用最后的通用问题。
 */
export function buildNextActions({
  todos = [],
  notices = [],
  recordings = [],
  minutes = [],
  todayCourses = [],
  limit = 3,
}: {
  todos?: readonly Todo[];
  notices?: readonly Notice[];
  recordings?: readonly Recording[];
  minutes?: readonly Minute[];
  todayCourses?: readonly Course[];
  limit?: number;
}): NextAction[] {
  if (limit <= 0) return [];

  const pendingTodos = todos
    .filter((todo) => todo.status === "pending")
    .sort((left, right) => {
      if (!left.due_at && !right.due_at) return 0;
      if (!left.due_at) return 1;
      if (!right.due_at) return -1;
      return Date.parse(left.due_at) - Date.parse(right.due_at);
    });
  const pendingNotices = notices
    .filter((notice) => !notice.confirmed_at)
    .sort((left, right) => Date.parse(right.created_at) - Date.parse(left.created_at));

  const actions: NextAction[] = [];

  if (pendingTodos[0]) {
    const todo = pendingTodos[0];
    actions.push({
      id: `todo-${todo.id}`,
      label: todo.is_overdue ? "有一项已经截止，看看怎么补救" : "先拆解最近的截止任务",
      question: buildTodoQuestion(todo),
    });
  }

  if (pendingNotices[0]) {
    const notice = pendingNotices[0];
    const actionItem = notice.items?.find((item) => item.selected && !item.confirmed && item.title);
    actions.push({
      id: `notice-${notice.id}`,
      label:
        pendingNotices.length > 1 ? `${pendingNotices.length} 条通知待核对` : "有一条通知待核对",
      question: actionItem?.title
        ? `请核对这条通知里的事项：${actionItem.title}。告诉我需要确认什么，并引用通知原文。`
        : "最近有哪些通知需要我确认？先帮我找出最该处理的一条，并给出原文依据。",
    });
  }

  const readyMinuteRecordingIds = new Set(
    minutes.filter((minute) => minute.status === "ready").map((minute) => minute.recording_id),
  );
  const pendingRecordings = recordings.filter(
    (recording) =>
      recording.purpose === "class" &&
      Boolean(recording.audio_uploaded_at || recording.audio_object_key) &&
      recording.asr_status !== "failed" &&
      !readyMinuteRecordingIds.has(recording.id),
  );

  if (pendingRecordings.length > 0) {
    const processing = pendingRecordings.some(
      (recording) => recording.asr_status === "queued" || recording.asr_status === "transcribing",
    );
    actions.push({
      id: "recordings-pending",
      label: processing ? "录音正在转写，完成后再整理纪要" : "有录音还没整理成纪要",
      question: "我有哪些课堂录音还没有生成纪要？按时间列一下，并告诉我下一步该处理哪条。",
    });
  }

  if (todayCourses.length > 0) {
    actions.push({
      id: "today-courses",
      label: "看看今天的课程安排",
      question: "我今天还有哪些课？按时间顺序说明教室和注意事项。",
    });
  }

  actions.push({
    id: "week-homework",
    label: "看看本周还有哪些作业",
    question: "这周还有哪些作业没交？按紧急程度排序，并给出对应的待办依据。",
  });
  actions.push({
    id: "prioritize-now",
    label: "不知道先做什么",
    question: "结合我的待办、通知和课程，我现在最该先做什么？请给出理由。",
  });

  return actions.slice(0, limit);
}
