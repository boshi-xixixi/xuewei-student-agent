import { useMutation, useQuery } from "@tanstack/react-query";
import { ApiError, request, type Schemas } from "@xuewei/api-client";
import { Button, Card, Icon } from "@xuewei/ui";
import {
  BookOpenCheck,
  Check,
  ChevronDown,
  GraduationCap,
  LoaderCircle,
  RotateCcw,
  Sparkles,
} from "lucide-react";
import { useMemo, useState } from "react";
import { toast } from "sonner";
import { quizToReviewCard } from "../lib/learning-skills";
import { useCreateReviewCard } from "../lib/review-hooks";

/** 后端学习技能与结构化结果类型，由 OpenAPI 推导。 */
type Skill = Schemas["LearningSkillOut"];
type SkillResponse = Schemas["LearningSkillResponse"];
type QuizQuestion = Schemas["QuizQuestionOut"];

/** 把学习技能错误转换成可执行提示，保留请求编号便于排查。 */
function skillErrorMessage(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.code === "LEARNING_MATERIAL_NOT_READY") return error.message;
    if (error.code === "AI_NOT_CONFIGURED")
      return "AI 还没有配置好，暂时不能生成练习；你仍可手动创建复习卡。";
    if (error.status === 429) return "生成有点频繁，请稍等一分钟再试。";
    const suffix = error.requestId ? `（编号 ${error.requestId}）` : "";
    return `${error.message || "学习内容生成失败"}${suffix}`;
  }
  return "网络连接异常，请稍后重试。";
}

/**
 * 学习技能面板：课程必填，只请求该课程已解析课件。
 * 结果不写入普通聊天历史；保存复习卡必须由用户逐题点击确认。
 */
export function LearningSkillsPanel({
  courseId,
  courses,
  onCourseChange,
}: {
  courseId?: string;
  courses: ReadonlyArray<{ id: string; name: string }>;
  onCourseChange: (courseId: string) => void;
}) {
  const catalog = useQuery({
    queryKey: ["assistant", "skills"],
    queryFn: () => request("get", "/api/v1/assistant/skills"),
    staleTime: 60 * 60 * 1000,
  });
  const [activeSkill, setActiveSkill] = useState<Skill["id"]>("quiz");
  const [topic, setTopic] = useState("");
  const [result, setResult] = useState<SkillResponse | null>(null);
  const [resultVersion, setResultVersion] = useState(0);
  const [history, setHistory] = useState<Schemas["AssistantHistoryMessage"][]>([]);
  const [followUp, setFollowUp] = useState("");
  const [showCatalog, setShowCatalog] = useState(true);

  const skill = catalog.data?.find((item) => item.id === activeSkill);
  const selectedCourse = courses.find((item) => item.id === courseId);

  const generate = useMutation({
    mutationFn: (payload: { question: string; history: Schemas["AssistantHistoryMessage"][] }) =>
      request("post", "/api/v1/assistant/skills/chat", {
        body: {
          skill_id: activeSkill,
          course_id: courseId as string,
          question: payload.question,
          history: payload.history,
          question_count: 3,
        },
      }),
    onSuccess: (data, variables) => {
      setResult(data);
      setResultVersion((version) => version + 1);
      const exchange: Schemas["AssistantHistoryMessage"][] = [
        { role: "user", content: variables.question },
        { role: "assistant", content: data.answer },
      ];
      setHistory((previous) => [...previous, ...exchange].slice(-6));
      setFollowUp("");
      setShowCatalog(false);
    },
  });

  function selectSkill(next: Skill["id"]) {
    setActiveSkill(next);
    setResult(null);
    setHistory([]);
    const nextSkill = catalog.data?.find((item) => item.id === next);
    // 自测可以直接按课程重点出题；费曼必须有具体概念，避免随机抽取课件片段。
    setTopic(next === "quiz" ? (nextSkill?.suggested_prompt ?? "") : "");
  }

  function start() {
    if (!courseId) {
      toast.error("请先选择一门课程");
      return;
    }
    const enteredTopic = topic.trim();
    if (activeSkill === "feynman" && enteredTopic.length < 2) {
      toast.error("先写下你想弄懂的具体概念，例如“偏导数”");
      return;
    }
    const question = enteredTopic || skill?.suggested_prompt || "根据本课课件生成练习";
    void generate.mutateAsync({ question, history: [] }).catch(() => undefined);
  }

  function sendFollowUp() {
    const question = followUp.trim();
    if (question.length < 2 || !result || generate.isPending) return;
    void generate.mutateAsync({ question, history }).catch(() => undefined);
  }

  return (
    <Card className="flex flex-col gap-4 p-4 md:p-5" aria-label="学习技能">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <p className="flex items-center gap-1.5 text-[12px] font-semibold text-pen">
            <Icon icon={GraduationCap} size="sm" />
            学习技能 · 基于本课课件
          </p>
          <h2 className="mt-1 text-[17px] font-semibold text-ink">不只是回答，还能接着练</h2>
        </div>
        {result ? (
          <Button variant="ghost" size="sm" onClick={() => setShowCatalog((value) => !value)}>
            {showCatalog ? "收起设置" : "更换技能"}
            <Icon icon={ChevronDown} size="sm" />
          </Button>
        ) : null}
      </div>

      <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)]">
        <label className="flex flex-col gap-1.5 text-[12px] text-pencil">
          课程范围
          <select
            value={courseId ?? ""}
            onChange={(event) => {
              onCourseChange(event.target.value);
              setResult(null);
              setHistory([]);
            }}
            className="h-10 rounded-btn border border-line bg-surface px-3 text-[13px] text-ink focus:border-pen focus:outline-none"
          >
            <option value="">选择课程</option>
            {courses.map((course) => (
              <option key={course.id} value={course.id}>
                {course.name}
              </option>
            ))}
          </select>
        </label>
        <div className="flex flex-col gap-1.5 text-[12px] text-pencil">
          学习方法
          <div className="flex min-h-10 gap-1 rounded-btn border border-line bg-paper p-1">
            {(catalog.data ?? []).map((item) => (
              <button
                key={item.id}
                type="button"
                onClick={() => selectSkill(item.id)}
                className={`flex-1 rounded-btn px-2 text-[12px] font-medium transition-colors ${
                  activeSkill === item.id
                    ? "bg-surface text-pen shadow-sm"
                    : "text-pencil hover:text-ink"
                }`}
              >
                {item.name}
              </button>
            ))}
            {catalog.isError ? (
              <span className="px-2 py-2 text-[12px]">技能目录暂不可用</span>
            ) : null}
          </div>
        </div>
      </div>

      {showCatalog ? (
        <div className="rounded-btn border border-line-soft bg-paper p-3">
          <p className="text-[12px] leading-[1.7] text-pencil">
            {skill?.description ?? "正在读取学习方法…"}
            {selectedCourse
              ? ` 当前只检索「${selectedCourse.name}」的已解析资料。`
              : " 请先选择课程。"}
          </p>
          <label className="mt-3 flex flex-col gap-1.5 text-[12px] text-pencil">
            这次想练什么？
            <textarea
              value={topic}
              onChange={(event) => setTopic(event.target.value)}
              maxLength={500}
              rows={2}
              placeholder={skill?.input_placeholder ?? "例如：测一测第三章的核心概念"}
              className="resize-y rounded-btn border border-line bg-surface px-3 py-2 text-[13px] leading-[1.6] text-ink focus:border-pen focus:outline-none"
            />
          </label>
          <div className="mt-3 flex items-center justify-between gap-3">
            <p className="text-[11px] leading-[1.5] text-pencil">
              答案只作为参考；重要公式和考试范围请回到课件核对。
            </p>
            <Button size="sm" onClick={start} disabled={generate.isPending || !courseId}>
              {generate.isPending ? (
                <Icon icon={LoaderCircle} size="sm" className="animate-spin" />
              ) : (
                <Icon icon={Sparkles} size="sm" />
              )}
              {activeSkill === "quiz" ? "生成 3 道自测题" : "开始费曼讲解"}
            </Button>
          </div>
        </div>
      ) : null}

      {generate.isError ? (
        <div
          role="alert"
          className="flex flex-wrap items-center justify-between gap-2 rounded-btn border border-redpen/30 bg-redpen-soft px-3 py-2.5"
        >
          <p className="text-[12px] leading-[1.6] text-redpen">
            {skillErrorMessage(generate.error)}
          </p>
          <Button variant="ghost" size="sm" onClick={start} disabled={generate.isPending}>
            <Icon icon={RotateCcw} size="sm" />
            重试
          </Button>
        </div>
      ) : null}

      {generate.isPending && !result ? (
        <div className="flex items-center gap-2 rounded-btn bg-paper px-4 py-6 text-[13px] text-pencil">
          <Icon icon={LoaderCircle} size="sm" className="animate-spin" />
          正在阅读本课课件并设计练习，通常需要几秒到几十秒…
        </div>
      ) : null}

      {result ? (
        <LearningResult
          key={resultVersion}
          result={result}
          followUp={followUp}
          followUpPending={generate.isPending}
          onFollowUpChange={setFollowUp}
          onFollowUp={sendFollowUp}
          onRegenerate={start}
        />
      ) : null}
    </Card>
  );
}

/** 一次技能结果：说明、题卡或费曼追问，以及真实课件来源。 */
function LearningResult({
  result,
  followUp,
  followUpPending,
  onFollowUpChange,
  onFollowUp,
  onRegenerate,
}: {
  result: SkillResponse;
  followUp: string;
  followUpPending: boolean;
  onFollowUpChange: (value: string) => void;
  onFollowUp: () => void;
  onRegenerate: () => void;
}) {
  return (
    <div className="flex flex-col gap-3">
      <div>
        <h3 className="text-[15px] font-semibold text-ink">{result.learning.title}</h3>
        <p className="mt-1 whitespace-pre-wrap text-[13px] leading-[1.75] text-ink-soft">
          {result.answer}
        </p>
        <p className="mt-1.5 text-[12px] leading-[1.6] text-pencil">
          {result.learning.instruction}
        </p>
      </div>

      {result.skill_id === "quiz" ? (
        <div className="flex flex-col gap-3">
          {(result.learning.questions ?? []).map((question, index) => (
            <QuizCard
              key={question.id}
              question={question}
              index={index}
              courseId={result.course_id}
            />
          ))}
        </div>
      ) : null}

      {result.skill_id === "feynman" && result.learning.feynman ? (
        <div className="rounded-btn border border-line bg-paper p-3.5">
          <p className="text-[13px] font-semibold text-ink">
            检查一下：{result.learning.feynman.concept}
          </p>
          <ol className="mt-2 flex list-decimal flex-col gap-1.5 pl-5 text-[13px] leading-[1.7] text-ink-soft">
            {(result.learning.feynman.checks ?? []).map((check) => (
              <li key={check}>{check}</li>
            ))}
          </ol>
          {result.learning.feynman.follow_up_prompt ? (
            <p className="mt-2 text-[12px] leading-[1.6] text-pencil">
              {result.learning.feynman.follow_up_prompt}
            </p>
          ) : null}
          <div className="mt-3 flex gap-2">
            <textarea
              value={followUp}
              onChange={(event) => onFollowUpChange(event.target.value)}
              rows={2}
              maxLength={500}
              placeholder="用你自己的话回答，或继续追问…"
              className="min-h-[44px] flex-1 resize-y rounded-btn border border-line bg-surface px-3 py-2 text-[13px] text-ink focus:border-pen focus:outline-none"
            />
            <Button
              size="sm"
              className="self-end"
              onClick={onFollowUp}
              disabled={followUp.trim().length < 2 || followUpPending}
            >
              {followUpPending ? (
                <Icon icon={LoaderCircle} size="sm" className="animate-spin" />
              ) : null}
              继续
            </Button>
          </div>
        </div>
      ) : null}

      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap gap-1.5">
          {(result.sources ?? []).slice(0, 4).map((source) => (
            <a
              key={source.id}
              href={
                source.course_id
                  ? `/courses/${source.course_id}?tab=materials&material=${source.material_id ?? ""}`
                  : "/courses"
              }
              className="inline-flex items-center gap-1 rounded-btn bg-paper px-2 py-1 text-[11px] text-pencil hover:text-pen"
            >
              <Icon icon={BookOpenCheck} size="sm" />
              {source.material_name || source.title}
              {source.page_start ? ` · P${source.page_start}` : ""}
            </a>
          ))}
        </div>
        <Button variant="ghost" size="sm" onClick={onRegenerate} disabled={followUpPending}>
          <Icon icon={RotateCcw} size="sm" />
          重新生成
        </Button>
      </div>
    </div>
  );
}

/** 单张自测题：答案默认隐藏，保存成功后不可重复提交。 */
function QuizCard({
  question,
  index,
  courseId,
}: {
  question: QuizQuestion;
  index: number;
  courseId: string;
}) {
  const [revealed, setRevealed] = useState(false);
  const [saved, setSaved] = useState(false);
  const createCard = useCreateReviewCard();
  const cardBody = useMemo(() => quizToReviewCard(courseId, question), [courseId, question]);

  async function save() {
    if (!cardBody || saved) {
      toast.error("这道题缺少有效课件来源，不能保存为复习卡");
      return;
    }
    try {
      await createCard.mutateAsync(cardBody);
      setSaved(true);
    } catch {
      // mutation 已展示真实错误；保留按钮供用户重试。
    }
  }

  return (
    <article className="rounded-btn border border-line bg-surface p-3.5">
      <div className="flex items-start gap-2.5">
        <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-btn bg-pen-soft text-[12px] font-semibold text-pen">
          {index + 1}
        </span>
        <div className="min-w-0 flex-1">
          {question.knowledge_point ? (
            <p className="mb-1 text-[11px] text-pencil">{question.knowledge_point}</p>
          ) : null}
          <p className="text-[14px] leading-[1.7] text-ink">{question.prompt}</p>
        </div>
      </div>
      {!revealed ? (
        <Button variant="secondary" size="sm" className="mt-3" onClick={() => setRevealed(true)}>
          我想好了，查看答案
        </Button>
      ) : (
        <div className="mt-3 rounded-btn bg-paper p-3">
          <p className="text-[12px] font-semibold text-pen">参考答案</p>
          <p className="mt-1 whitespace-pre-wrap text-[13px] leading-[1.75] text-ink">
            {question.answer}
          </p>
          {question.explanation ? (
            <p className="mt-2 text-[12px] leading-[1.7] text-pencil">{question.explanation}</p>
          ) : null}
          <div className="mt-3 flex justify-end">
            <Button
              variant={saved ? "ghost" : "secondary"}
              size="sm"
              onClick={() => void save()}
              disabled={saved || createCard.isPending}
            >
              <Icon icon={saved ? Check : BookOpenCheck} size="sm" />
              {saved ? "已加入复习卡" : createCard.isPending ? "保存中…" : "加入复习卡"}
            </Button>
          </div>
        </div>
      )}
    </article>
  );
}
