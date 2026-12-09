import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearch } from "@tanstack/react-router";
import { ApiError, request, type Schemas } from "@xuewei/api-client";
import { Button, Card, Icon } from "@xuewei/ui";
import {
  ArrowUpRight,
  BookOpenCheck,
  CheckCircle2,
  FileText,
  GraduationCap,
  History,
  Mail,
  MessageCircle,
  RotateCcw,
  SendHorizontal,
  Sparkles,
  Trash2,
} from "lucide-react";
import { type KeyboardEvent, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { LearningSkillsPanel } from "../components/learning-skills-panel";
import { XueweiMascot } from "../components/xuewei-mascot";
import { formatDateTime } from "../lib/format";
import { buildNextActions } from "../lib/next-actions";

/** 一条前端对话消息；来源直接使用后端校验后的结构，不自行推断 */
interface ChatMessage {
  /** 本地稳定 id，仅用于 React 列表 key */
  id: number;
  role: "user" | "assistant";
  content: string;
  sources?: Schemas["AssistantSource"][];
}

/** 发送失败时保留请求快照，重试不需要用户重新输入 */
interface LastRequest {
  question: string;
  history: Schemas["AssistantHistoryMessage"][];
}

/** 来源类型对应的中文标签和图标；实际跳转参数由 source 中的真实 ID 决定。 */
const SOURCE_META: Record<
  Schemas["AssistantSource"]["type"],
  { label: string; icon: typeof BookOpenCheck }
> = {
  ddl: { label: "待办", icon: CheckCircle2 },
  course: { label: "课程", icon: BookOpenCheck },
  notice: { label: "通知", icon: Mail },
  minutes: { label: "纪要", icon: FileText },
  material: { label: "课件", icon: BookOpenCheck },
};

/**
 * AI 问答页。
 * 每次提问只携带最近 6 条消息帮助理解追问；事实来源由后端从本人真实记录中校验。
 * 页面不提供任何“已完成/已创建”操作，问答只读，不修改课表、待办或通知。
 */
export function AssistantPage() {
  const search = useSearch({ from: "/app/assistant" });
  // 课程详情带入的检索范围；只影响本页后续提问，不泄露其他课程资料。
  const courseId = search.courseId;
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [historyOpen, setHistoryOpen] = useState(false);
  const [activeConversationId, setActiveConversationId] = useState<string | null>(null);
  const queryClient = useQueryClient();
  // 从课程详情等入口带入问题；只预填，不自动发送，避免未经确认消耗模型调用。
  const [question, setQuestion] = useState(search.q ?? "");
  const [learningOpen, setLearningOpen] = useState(Boolean(courseId));
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [lastRequest, setLastRequest] = useState<LastRequest | null>(null);
  const nextId = useRef(1);
  const bottomRef = useRef<HTMLDivElement>(null);
  const textareaRef = useRef<HTMLTextAreaElement>(null);
  const actions = useContextActions();
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
    staleTime: 60_000,
  });
  const navigate = useNavigate();

  /**
   * 消息数量或等待状态变化后滚到最新一条。
   * 只依赖长度，不依赖消息数组引用，避免回答内容变化之外的重复滚动。
   */
  const messageCount = messages.length;
  useEffect(() => {
    // 空对话不滚动；新增消息或出现等待提示时定位到底部。
    if (messageCount === 0 && !pending) return;
    bottomRef.current?.scrollIntoView({ block: "nearest" });
  }, [messageCount, pending]);

  /**
   * 发送问题。
   * @param rawQuestion 用户本次输入
   * @param history 本次请求携带的最近对话
   * @param appendUser 是否把问题追加到消息列表；重试时问题已经在列表中
   */
  async function sendQuestion(
    rawQuestion: string,
    history: Schemas["AssistantHistoryMessage"][],
    appendUser: boolean,
  ) {
    const trimmed = rawQuestion.trim();
    if (trimmed.length < 2 || trimmed.length > 500 || pending) return;

    const requestSnapshot = { question: trimmed, history };
    setLastRequest(requestSnapshot);
    setError(null);
    setPending(true);

    if (appendUser) {
      setMessages((previous) => [
        ...previous,
        { id: nextId.current++, role: "user", content: trimmed },
      ]);
      setQuestion("");
    }

    try {
      const response = await request("post", "/api/v1/assistant/chat", {
        body: {
          question: trimmed,
          // 已有会话由后端读取最近六条消息，避免前端重复发送同一段上下文。
          history: activeConversationId ? [] : history,
          course_id: courseId ?? null,
          conversation_id: activeConversationId,
          auto_create_conversation: true,
        },
      });
      setMessages((previous) => [
        ...previous,
        {
          id: nextId.current++,
          role: "assistant",
          content: response.answer,
          sources: response.sources ?? [],
        },
      ]);
      if (response.conversation_id) setActiveConversationId(response.conversation_id);
      await queryClient.invalidateQueries({ queryKey: ["assistant-conversations"] });
      setLastRequest(null);
    } catch (caught) {
      setError(friendlyError(caught));
    } finally {
      setPending(false);
      // 发送后把焦点还给输入框，便于连续追问；重试时不强行抢焦点
      if (appendUser) textareaRef.current?.focus();
    }
  }

  /** 从当前已完成消息中提取最近 6 条历史，失败请求不进入历史 */
  function buildHistory(): Schemas["AssistantHistoryMessage"][] {
    return messages
      .filter((message) => message.content.trim().length > 0)
      .slice(-6)
      .map((message) => ({ role: message.role, content: message.content }));
  }

  /** 提交输入框中的新问题 */
  function handleSubmit() {
    if (pending) return;
    const history = buildHistory();
    void sendQuestion(question, history, true);
  }

  /** 按上次请求快照重试，不重复追加用户气泡 */
  function handleRetry() {
    if (!lastRequest || pending) return;
    void sendQuestion(lastRequest.question, lastRequest.history, false);
  }

  /** 清空当前视图并开始新会话；旧会话仍保留在历史列表中。 */
  function handleReset() {
    setMessages([]);
    setActiveConversationId(null);
    setError(null);
    setLastRequest(null);
    setQuestion("");
    nextId.current = 1;
    textareaRef.current?.focus();
  }

  /**
   * 回车发送、Shift+回车换行；中文输入法组词期间不拦截回车。
   */
  function handleKeyDown(event: KeyboardEvent<HTMLTextAreaElement>) {
    if (event.key !== "Enter" || event.shiftKey || event.nativeEvent.isComposing) return;
    event.preventDefault();
    handleSubmit();
  }

  const canSend = question.trim().length >= 2 && question.length <= 500 && !pending;

  return (
    <div className="flex flex-col gap-6">
      <header className="flex items-start justify-between gap-4">
        <div>
          <p className="mb-1 text-[13px] text-pencil">
            {courseId
              ? "当前优先检索这门课的已解析课件，并结合你的校园记录"
              : "基于你的课表、待办、通知与纪要"}
          </p>
          <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">问学委</h1>
        </div>
        <div className="mt-1 flex items-center gap-1">
          <button
            type="button"
            onClick={() => setHistoryOpen((open) => !open)}
            disabled={pending}
            aria-expanded={historyOpen}
            className="pressable inline-flex h-8 items-center gap-1.5 rounded-btn px-2.5 text-[12px] text-pencil hover:bg-row-hover hover:text-ink"
          >
            <Icon icon={History} size="sm" />
            历史
          </button>
          {messages.length > 0 ? (
            <button
              type="button"
              onClick={handleReset}
              disabled={pending}
              className="pressable inline-flex h-8 items-center gap-1.5 rounded-btn px-2.5 text-[12px] text-pencil hover:bg-row-hover hover:text-ink disabled:opacity-45"
            >
              <Icon icon={RotateCcw} size="sm" />
              新对话
            </button>
          ) : null}
        </div>
      </header>

      <div className="flex justify-end">
        <Button variant="ghost" size="sm" onClick={() => setLearningOpen((open) => !open)}>
          <Icon icon={GraduationCap} size="sm" />
          {learningOpen ? "收起学习技能" : "自测 / 费曼讲解"}
        </Button>
      </div>

      {learningOpen ? (
        <LearningSkillsPanel
          key={courseId ?? "no-course"}
          courseId={courseId}
          courses={courses.data ?? []}
          onCourseChange={(nextCourseId) => {
            void navigate({
              to: "/assistant",
              search: { courseId: nextCourseId || undefined, q: search.q },
              replace: true,
            });
          }}
        />
      ) : null}

      {historyOpen ? (
        <ConversationHistory
          courseId={courseId}
          activeId={activeConversationId}
          disabled={pending}
          onActiveDeleted={handleReset}
          onLoaded={(conversation) => {
            setActiveConversationId(conversation.id);
            setMessages(
              (conversation.messages ?? []).map((message) => ({
                id: nextId.current++,
                role: message.role,
                content: message.content,
                sources: message.sources ?? [],
              })),
            );
            setError(null);
            setLastRequest(null);
            setHistoryOpen(false);
          }}
        />
      ) : null}

      {messages.length === 0 ? (
        <Card className="flex flex-col items-center px-6 py-12 text-center">
          <XueweiMascot size={56} />
          <h2 className="mt-5 text-[17px] font-semibold text-ink">你的校园数据，直接问</h2>
          <p className="mt-2 max-w-md text-[13px] leading-[1.7] text-pencil">
            我会先查阅你的真实记录再回答，并给出可核对的依据。
            数据里没有的内容不会编造，也不会替你修改任何安排。
          </p>
          <div className="mt-7 w-full max-w-lg">
            <p className="mb-2 text-left text-[11px] font-semibold text-pencil">下一步可以问</p>
            <div className="grid gap-2.5 sm:grid-cols-2">
              {actions.map((action) => (
                <button
                  key={action.id}
                  type="button"
                  onClick={() => void sendQuestion(action.question, [], true)}
                  disabled={pending}
                  className="pressable flex items-start gap-2 rounded-btn border border-line bg-paper px-3.5 py-3 text-left text-[13px] leading-[1.5] text-ink transition-colors hover:border-line-strong hover:bg-row-hover disabled:opacity-45"
                >
                  <Icon icon={MessageCircle} size="sm" className="mt-0.5 shrink-0 text-pencil" />
                  <span>{action.label}</span>
                </button>
              ))}
            </div>
          </div>
        </Card>
      ) : (
        <div className="flex flex-col gap-5" role="log" aria-live="polite" aria-label="对话内容">
          {messages.map((message) => (
            <MessageBubble key={message.id} message={message} />
          ))}

          {pending ? (
            <div className="flex items-start gap-3">
              <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-pen-soft">
                <XueweiMascot size={25} />
              </span>
              <div className="rounded-card border border-line bg-surface px-4 py-3 text-[13px] text-pencil">
                正在查阅你的课表、待办、通知和纪要…
              </div>
            </div>
          ) : null}
        </div>
      )}

      {error ? (
        <div
          role="alert"
          className="flex flex-wrap items-center justify-between gap-3 rounded-btn border border-redpen/30 bg-redpen-soft px-4 py-3"
        >
          <p className="text-[13px] leading-[1.6] text-redpen">{error}</p>
          {lastRequest ? (
            <button
              type="button"
              onClick={handleRetry}
              disabled={pending}
              className="pressable inline-flex h-7 shrink-0 items-center gap-1 rounded-btn border border-redpen/40 px-2.5 text-[12px] font-medium text-redpen disabled:opacity-45"
            >
              <Icon icon={RotateCcw} size="sm" />
              重试
            </button>
          ) : null}
        </div>
      ) : null}

      <div ref={bottomRef} />

      {/* 输入区在移动端停在底部导航上方，桌面端停在视口下方，长对话时随时可追问 */}
      <div className="sticky bottom-[76px] z-10 md:bottom-4">
        <Card className="bg-surface p-2.5">
          <label htmlFor="assistant-question" className="sr-only">
            输入你的问题
          </label>
          <textarea
            id="assistant-question"
            ref={textareaRef}
            value={question}
            onChange={(event) => setQuestion(event.target.value)}
            onKeyDown={handleKeyDown}
            maxLength={500}
            rows={2}
            placeholder="问课程、截止时间、通知或纪要…"
            className="max-h-36 min-h-[52px] w-full resize-y rounded-btn bg-transparent px-2.5 py-2 text-[14px] leading-[1.6] text-ink placeholder:text-pencil focus:outline-none"
          />
          <div className="flex items-center justify-between gap-3 border-t border-line-soft px-1.5 pt-2">
            <p className="text-[11px] text-pencil">
              {question.length > 400 ? `${question.length}/500 · ` : ""}
              Enter 发送，Shift + Enter 换行
            </p>
            <button
              type="button"
              onClick={handleSubmit}
              disabled={!canSend}
              className="pressable inline-flex h-8 items-center gap-1.5 rounded-btn bg-pen px-3.5 text-[13px] font-semibold text-on-pen disabled:cursor-not-allowed disabled:bg-line-strong disabled:text-pencil"
            >
              <Icon icon={SendHorizontal} size="sm" />
              发送
            </button>
          </div>
        </Card>
        <p className="mt-2 text-center text-[11px] leading-[1.5] text-pencil">
          AI 回答可能有误，截止时间与通知原文请以“依据”和原始记录为准。
        </p>
      </div>
    </div>
  );
}

/**
 * 读取建议所需的真实上下文。各查询独立失败、独立降级，不阻塞问答本身。
 * 复用今日页和纪要页的缓存键，避免页面切换后重复请求。
 */
function useContextActions() {
  const today = useQuery({
    queryKey: ["today"],
    queryFn: () => request("get", "/api/v1/today"),
    staleTime: 30_000,
  });
  const notices = useQuery({
    queryKey: ["notices", "all"],
    queryFn: () => request("get", "/api/v1/notices", { query: { status: "all", limit: 50 } }),
    staleTime: 30_000,
  });
  const recordings = useQuery({
    queryKey: ["recordings"],
    queryFn: () => request("get", "/api/v1/recordings", { query: { limit: 50 } }),
    staleTime: 30_000,
  });
  const minutes = useQuery({
    queryKey: ["minutes", "all"],
    queryFn: () => request("get", "/api/v1/minutes", { query: { limit: 50 } }),
    staleTime: 30_000,
  });

  return buildNextActions({
    todos: today.data?.todos ?? [],
    notices: notices.data ?? [],
    recordings: recordings.data ?? [],
    minutes: minutes.data ?? [],
    todayCourses: today.data?.courses ?? [],
  });
}

/**
 * 历史会话面板。列表只展示与当前课程范围一致的会话；
 * 点击后读取完整消息和来源快照，删除操作需二次确认。
 */
function ConversationHistory({
  courseId,
  activeId,
  disabled = false,
  onActiveDeleted,
  onLoaded,
}: {
  courseId?: string;
  activeId: string | null;
  disabled?: boolean;
  onActiveDeleted: () => void;
  onLoaded: (conversation: Schemas["ConversationDetail"]) => void;
}) {
  const queryClient = useQueryClient();
  const conversations = useQuery({
    queryKey: ["assistant-conversations"],
    queryFn: () => request("get", "/api/v1/assistant/conversations", { query: { limit: 30 } }),
  });
  const open = useMutation({
    mutationFn: (id: string) =>
      request("get", "/api/v1/assistant/conversations/{conversation_id}", {
        path: { conversation_id: id },
      }),
    onSuccess: onLoaded,
    onError: (error) => toast.error(error instanceof Error ? error.message : "会话加载失败"),
  });
  const remove = useMutation({
    mutationFn: (id: string) =>
      request("delete", "/api/v1/assistant/conversations/{conversation_id}", {
        path: { conversation_id: id },
      }),
    onSuccess: async (_, deletedId) => {
      if (deletedId === activeId) onActiveDeleted();
      await queryClient.invalidateQueries({ queryKey: ["assistant-conversations"] });
      toast.success("会话已删除");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "删除失败"),
  });

  const items = conversations.data?.filter(
    (conversation) => (conversation.course_id ?? undefined) === courseId,
  );

  return (
    <Card className="flex flex-col gap-2 p-3" aria-label="历史会话">
      <p className="px-2 py-1 text-[11px] font-semibold text-pencil">
        {courseId ? "本课程的课件问答" : "通用校园问答"} · 最近 30 条
      </p>
      {conversations.isLoading ? (
        <p className="px-2 py-4 text-[13px] text-pencil">正在读取历史会话…</p>
      ) : items && items.length > 0 ? (
        <div className="flex max-h-72 flex-col gap-1 overflow-y-auto">
          {items.map((conversation) => (
            <div
              key={conversation.id}
              className={`group flex items-center gap-2 rounded-btn px-2 py-2 ${
                activeId === conversation.id ? "bg-pen-soft" : "hover:bg-row-hover"
              }`}
            >
              <button
                type="button"
                onClick={() => open.mutate(conversation.id)}
                disabled={disabled || open.isPending || remove.isPending}
                className="min-w-0 flex-1 text-left disabled:opacity-55"
              >
                <span className="block truncate text-[13px] font-medium text-ink">
                  {conversation.title}
                </span>
                <span className="mt-0.5 block text-[11px] text-pencil">
                  {formatDateTime(conversation.updated_at)}
                </span>
              </button>
              <button
                type="button"
                aria-label={`删除会话 ${conversation.title}`}
                disabled={disabled || remove.isPending}
                onClick={() => {
                  if (window.confirm("删除这段会话及其消息？此操作不可恢复。")) {
                    remove.mutate(conversation.id);
                  }
                }}
                className="flex h-8 w-8 shrink-0 items-center justify-center rounded-btn text-pencil hover:bg-redpen-soft hover:text-redpen disabled:opacity-45"
              >
                <Icon icon={Trash2} size="sm" />
              </button>
            </div>
          ))}
        </div>
      ) : (
        <p className="px-2 py-4 text-[13px] text-pencil">还没有保存过的历史会话。</p>
      )}
    </Card>
  );
}

/**
 * 单条消息。用户消息靠右，学委回答靠左；来源按钮跳到对应业务页核对。
 */
function MessageBubble({ message }: { message: ChatMessage }) {
  const isUser = message.role === "user";

  if (isUser) {
    return (
      <div className="flex justify-end">
        <div className="max-w-[85%] rounded-card bg-pen px-4 py-3 text-[14px] leading-[1.65] text-on-pen">
          <p className="whitespace-pre-wrap">{message.content}</p>
        </div>
      </div>
    );
  }

  return (
    <div className="flex items-start gap-3">
      <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-pen-soft">
        <XueweiMascot size={25} />
      </span>
      <div className="min-w-0 max-w-[88%] flex-1">
        <Card className="px-4 py-3.5">
          <p className="whitespace-pre-wrap text-[14px] leading-[1.7] text-ink">
            {message.content}
          </p>
        </Card>

        {message.sources && message.sources.length > 0 ? (
          <div className="mt-2.5">
            <p className="mb-1.5 flex items-center gap-1 px-1 text-[11px] font-semibold tracking-[0.4px] text-pencil">
              <Icon icon={Sparkles} size="sm" />
              回答依据 · {message.sources.length}
            </p>
            <div className="flex flex-col gap-1.5">
              {message.sources.map((source) => (
                <SourceLink key={`${source.type}:${source.id}`} source={source} />
              ))}
            </div>
          </div>
        ) : null}
      </div>
    </div>
  );
}

/**
 * 一条可回溯来源。同一条记录可能被模型重复引用，key 由调用处加序号去重。
 */
function SourceLink({ source }: { source: Schemas["AssistantSource"] }) {
  const meta = SOURCE_META[source.type] ?? SOURCE_META.notice;
  const className =
    "group flex items-center gap-2.5 rounded-btn border border-line bg-surface px-3 py-2 transition-colors hover:border-line-strong hover:bg-row-hover";
  const content = (
    <>
      <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-btn bg-paper text-pencil">
        <Icon icon={meta.icon} size="sm" />
      </span>
      <span className="min-w-0 flex-1">
        <span className="flex items-center gap-1.5">
          <span className="text-[11px] font-medium text-pencil">{meta.label}</span>
          <span className="truncate text-[13px] font-medium text-ink">{source.title}</span>
        </span>
        {source.detail ? (
          <span className="mt-0.5 block truncate text-[12px] text-pencil">{source.detail}</span>
        ) : null}
        {source.quote ? (
          <span className="mt-1 line-clamp-2 block text-[12px] leading-[1.55] text-pencil">
            “{source.quote}”
          </span>
        ) : null}
      </span>
      <Icon
        icon={ArrowUpRight}
        size="sm"
        className="shrink-0 text-pencil transition-transform duration-(--dur-fast) group-hover:translate-x-[1px] group-hover:-translate-y-[1px]"
      />
    </>
  );

  // 按来源类型分别构造路由参数；课件的 chunk_id 不能当成 material_id 使用。
  if (source.type === "ddl") {
    return (
      <Link to="/todos" search={{ ddl: source.id, notification: undefined }} className={className}>
        {content}
      </Link>
    );
  }
  if (source.type === "notice") {
    return (
      <Link to="/notices/$noticeId" params={{ noticeId: source.id }} className={className}>
        {content}
      </Link>
    );
  }
  if (source.type === "minutes") {
    // 纪要 id 与录音 id 不同；旧快照缺少 recording_id 时回退列表页。
    return source.recording_id ? (
      <Link
        to="/minutes/$recordingId"
        params={{ recordingId: source.recording_id }}
        className={className}
      >
        {content}
      </Link>
    ) : (
      <Link to="/minutes" className={className}>
        {content}
      </Link>
    );
  }
  if (source.type === "material") {
    return source.course_id ? (
      <Link
        to="/courses/$courseId"
        params={{ courseId: source.course_id }}
        search={{ material: source.material_id ?? undefined }}
        className={className}
      >
        {content}
      </Link>
    ) : (
      <Link to="/courses" className={className}>
        {content}
      </Link>
    );
  }
  const courseId = source.course_id ?? source.id;
  return courseId ? (
    <Link to="/courses/$courseId" params={{ courseId }} className={className}>
      {content}
    </Link>
  ) : (
    <Link to="/timetable" className={className}>
      {content}
    </Link>
  );
}

/**
 * 把后端错误转成学生能理解的提示；保留 request_id 方便排查，但不直接抛出技术堆栈。
 */
function friendlyError(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.code === "RATE_LIMITED") {
      return "提问太频繁了，每分钟最多 20 次，请稍后再试。";
    }
    if (error.code === "AI_NOT_CONFIGURED") {
      return "AI 服务尚未配置完成，请稍后再试；你的课表、待办和通知不受影响。";
    }
    if (error.status === 502 || error.status === 503) {
      return "AI 暂时没有给出有效回答，请稍后重试。";
    }
    if (error.status === 422) {
      return "问题需要是 2 到 500 个字符，请调整后再发送。";
    }
    const requestSuffix = error.requestId ? `（编号 ${error.requestId}）` : "";
    return `${error.message || "问答失败，请稍后重试"}${requestSuffix}`;
  }
  return "网络连接异常，请检查网络后重试。";
}
