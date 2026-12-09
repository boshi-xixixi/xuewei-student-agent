import { Icon } from "@xuewei/ui/components/icon";
import { Bell, BookOpen, Check, FileText, MapPin, Mic, ScanText } from "lucide-react";
import { type KeyboardEvent, useRef, useState } from "react";
import { XueweiMascot } from "../xuewei-mascot";

/** 产品预览页签；仅用于展示不同界面，不发起请求 */
const PREVIEW_TABS = [
  { id: "today", label: "今日" },
  { id: "courseware", label: "课件" },
  { id: "minutes", label: "纪要" },
] as const;

type PreviewTab = (typeof PREVIEW_TABS)[number]["id"];

/**
 * 首屏右侧的「今日纸」。
 * 使用示例数据展示今日流、课件出处和课堂纪要，明确标注为界面预览；
 * 页签采用 WAI-ARIA Tabs 模式，支持左右方向键、Home 与 End，不自动轮播。
 */
export function TodayPaper() {
  const [activeTab, setActiveTab] = useState<PreviewTab>("today");
  const tabRefs = useRef<Record<PreviewTab, HTMLButtonElement | null>>({
    today: null,
    courseware: null,
    minutes: null,
  });

  /** 处理页签键盘导航，并把焦点移动到新选中的页签 */
  function handleTabKeyDown(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    let nextIndex: number | null = null;

    if (event.key === "ArrowRight") nextIndex = (index + 1) % PREVIEW_TABS.length;
    if (event.key === "ArrowLeft") {
      nextIndex = (index - 1 + PREVIEW_TABS.length) % PREVIEW_TABS.length;
    }
    if (event.key === "Home") nextIndex = 0;
    if (event.key === "End") nextIndex = PREVIEW_TABS.length - 1;
    if (nextIndex === null) return;

    event.preventDefault();
    const nextTab = PREVIEW_TABS[nextIndex];
    setActiveTab(nextTab.id);
    tabRefs.current[nextTab.id]?.focus();
  }

  return (
    <fieldset className="today-paper">
      <legend className="sr-only">学委产品界面示例</legend>
      <div className="today-paper-sheet" aria-hidden="true" />

      <div className="today-paper-main">
        <div className="today-paper-header">
          <div>
            <p className="today-paper-date">周五 · 第 14 教学周</p>
            <p className="today-paper-title">我的学习桌面</p>
          </div>
          <div className="today-paper-brand">
            <span>界面示例</span>
            <XueweiMascot size={30} />
          </div>
        </div>

        <div className="today-tabs" role="tablist" aria-label="预览产品页面">
          {PREVIEW_TABS.map((tab, index) => {
            const selected = activeTab === tab.id;
            return (
              <button
                key={tab.id}
                ref={(node) => {
                  tabRefs.current[tab.id] = node;
                }}
                type="button"
                role="tab"
                id={`preview-tab-${tab.id}`}
                aria-selected={selected}
                aria-controls={`preview-panel-${tab.id}`}
                tabIndex={selected ? 0 : -1}
                className={selected ? "is-active" : undefined}
                onClick={() => setActiveTab(tab.id)}
                onKeyDown={(event) => handleTabKeyDown(event, index)}
              >
                {tab.label}
              </button>
            );
          })}
        </div>

        <div
          className="today-panel"
          role="tabpanel"
          id="preview-panel-today"
          aria-labelledby="preview-tab-today"
          hidden={activeTab !== "today"}
        >
          <div className="today-alert">
            <div className="today-alert-label">
              <Icon icon={Bell} size="sm" />
              最近的一件事
            </div>
            <p>
              数据结构作业 <span>今晚 23:59 截止</span>， 还差最后一道图论题。
            </p>
            <p className="today-alert-source">来自班级通知 · 可核对原文</p>
          </div>

          <div className="today-course-list">
            <CourseRow time="10:00" name="数据结构与算法" room="理教 203" status="已结束" muted />
            <CourseRow time="14:00" name="机器学习导论" room="二教 105" status="进行中" ongoing />
          </div>

          <div className="today-todo-list">
            <TodoRow title="读《Pattern Recognition》第 3 章" time="3 天后" done={false} />
            <TodoRow title="提交实验报告" time="已完成" done />
          </div>
        </div>

        <div
          className="today-panel today-source-panel"
          role="tabpanel"
          id="preview-panel-courseware"
          aria-labelledby="preview-tab-courseware"
          hidden={activeTab !== "courseware"}
        >
          <div className="today-question">
            <span>你问</span>
            <p>图的遍历，考试需要掌握哪些内容？</p>
          </div>

          <div className="today-answer">
            <span className="today-answer-icon">
              <Icon icon={BookOpen} size="sm" />
            </span>
            <div>
              <p>先掌握 DFS 与 BFS 的遍历顺序，再比较适用场景和时间复杂度。</p>
              <div className="today-citation">
                <ScanText size={14} aria-hidden="true" />
                课件第 128 页 · 图的遍历
              </div>
            </div>
          </div>

          <div className="today-source-quote">
            <span>课件原文</span>
            <p>深度优先搜索沿一条路径继续访问，直到无法前进，再回溯到未访问的邻接点。</p>
          </div>
        </div>

        <div
          className="today-panel today-source-panel"
          role="tabpanel"
          id="preview-panel-minutes"
          aria-labelledby="preview-tab-minutes"
          hidden={activeTab !== "minutes"}
        >
          <div className="today-minute-heading">
            <span className="today-minute-icon">
              <Icon icon={FileText} size="sm" />
            </span>
            <div>
              <p>数据结构与算法 · 课堂纪要</p>
              <span>要点与作业已整理</span>
            </div>
          </div>

          <ul className="today-minute-list">
            <li>
              <span>01</span>
              <p>DFS 与 BFS 的遍历过程、实现方式及复杂度比较。</p>
            </li>
            <li>
              <span>02</span>
              <p>图论题需在今晚 23:59 前提交至教学平台。</p>
            </li>
            <li>
              <span>03</span>
              <p>老师强调先理解遍历顺序，再练习手动模拟。</p>
            </li>
          </ul>

          <div className="today-recording-source">
            <Icon icon={Mic} size="sm" />
            <span>来自课堂录音 · 每段纪要都能回到转写</span>
          </div>
        </div>

        <div className="today-paper-footer">
          <Icon icon={ScanText} size="sm" />
          <span>AI 整理保留出处，未提及的内容不补写</span>
        </div>
      </div>
    </fieldset>
  );
}

/** 课程行：时间、状态点、课程名称与教室 */
function CourseRow({
  time,
  name,
  room,
  status,
  ongoing = false,
  muted = false,
}: {
  time: string;
  name: string;
  room: string;
  status: string;
  ongoing?: boolean;
  muted?: boolean;
}) {
  return (
    <div className="today-course-row">
      <span className="today-course-time">{time}</span>
      <span className={`today-course-dot${ongoing ? " is-ongoing" : ""}`} aria-hidden="true" />
      <div className="today-course-info">
        <p className={muted ? "is-muted" : undefined}>{name}</p>
        <span>
          <Icon icon={MapPin} size="sm" />
          {room}
        </span>
      </div>
      <span className={`today-course-status${ongoing ? " is-ongoing" : ""}`}>{status}</span>
    </div>
  );
}

/** 待办行：静态展示完成状态，不伪装成可点击复选框 */
function TodoRow({ title, time, done }: { title: string; time: string; done: boolean }) {
  return (
    <div className="today-todo-row">
      <span className={`today-todo-check${done ? " is-done" : ""}`} aria-hidden="true">
        {done ? <Check size={11} strokeWidth={3} /> : null}
      </span>
      <span className={done ? "is-done" : undefined}>{title}</span>
      <time>{time}</time>
    </div>
  );
}
