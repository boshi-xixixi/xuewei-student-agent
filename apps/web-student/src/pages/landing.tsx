import { Link } from "@tanstack/react-router";
import { Icon } from "@xuewei/ui/components/icon";
import {
  ArrowDown,
  ArrowRight,
  Bell,
  BookOpen,
  CalendarDays,
  Check,
  FileText,
  Mail,
  Mic,
  ShieldCheck,
} from "lucide-react";
import { FountainPen } from "../components/landing/fountain-pen";
import { Reveal } from "../components/landing/reveal";
import { SiteHeader } from "../components/landing/site-header";
import { TodayPaper } from "../components/landing/today-paper";
import { XueweiMascot } from "../components/xuewei-mascot";
import { hasDownload, siteConfig } from "../lib/site";

/** 汇入今日流的四类真实学习信息 */
const INPUT_SOURCES = [
  {
    icon: Mail,
    label: "班级通知",
    detail: "截止时间、提交要求与原文出处",
  },
  {
    icon: CalendarDays,
    label: "课表",
    detail: "上课时间、教室与教学周",
  },
  {
    icon: Mic,
    label: "课堂录音",
    detail: "转写、重点、作业与关键词",
  },
  {
    icon: BookOpen,
    label: "课件资料",
    detail: "按页引用，回答有依据",
  },
] as const;

/** 四条产品原则，避免用无法验证的效果数据做转化 */
const PRINCIPLES = [
  {
    title: "先核对，再安排",
    description: "通知解析保留原文，AI 纪要可以回到录音；没有提到的信息就标记未提及。",
  },
  {
    title: "确定的事，交给规则",
    description: "课表、教学周和 DDL 由明确规则计算，不让模型猜测日期。",
  },
  {
    title: "提醒有分寸",
    description: "低优先级只进入今日流；夜间静音、同类冷却，不拿打扰换活跃。",
  },
  {
    title: "只对你可见",
    description: "学习记录不进入排行榜，也不发给老师。工具应该帮你，而不是监督你。",
  },
] as const;

/**
 * 公开产品介绍页。
 * 内容顺序：品牌首屏与今日纸 → 信息汇入的学习流 → 可核对原则 → 下载或邀请内测。
 * 所有预览均为示例数据；不编造用户量、评分、提分效果，也不放置虚假下载二维码。
 */
export function LandingPage() {
  return (
    <div className="landing" id="top">
      <a href="#landing-main" className="skip-link">
        跳到主要内容
      </a>
      <SiteHeader />

      <main id="landing-main">
        {/* ============ 首屏：一句价值主张 + 一张真实结构的今日纸 ============ */}
        <section className="landing-hero" aria-labelledby="hero-title">
          <div className="landing-hero-ruler" aria-hidden="true">
            <span />
          </div>

          <div className="landing-hero-inner">
            <div className="landing-hero-copy">
              <p className="landing-eyebrow hero-enter">
                <span aria-hidden="true" />
                你的 AI 学委 · 内测进行中
              </p>

              <h1 id="hero-title" className="landing-hero-title hero-enter hero-delay-1">
                学习的事，
                <br />
                学委替你记着。
              </h1>

              <p className="landing-hero-description hero-enter hero-delay-2">
                通知、课表、课堂录音和课件，汇成一张今天的纸。 该做什么、出自哪里，都清清楚楚。
              </p>

              <div className="landing-hero-actions hero-enter hero-delay-3">
                <Link to="/login" className="landing-primary-action">
                  打开网页版
                  <Icon icon={ArrowRight} size="sm" />
                </Link>
                <a href="#download" className="landing-secondary-action">
                  下载 App
                  <Icon icon={ArrowDown} size="sm" />
                </a>
              </div>

              <p className="landing-hero-note hero-enter hero-delay-4">
                已有账号可直接登录 · 新用户可在注册页查看当前开放方式
              </p>

              <div className="landing-hero-trust hero-enter hero-delay-4">
                <Check size={14} strokeWidth={2} aria-hidden="true" />
                不自动刷课，不自动答题，不打小报告
              </div>
            </div>

            <div className="landing-hero-visual hero-enter hero-delay-2">
              <FountainPen className="landing-fountain-pen" />
              <div className="paper-float">
                <TodayPaper />
              </div>
              <p className="landing-preview-caption">
                <span aria-hidden="true" />
                一张纸，看清今天
              </p>
            </div>
          </div>

          <a href="#workflow" className="landing-scroll-cue" aria-label="继续了解学习工作流">
            <span>看看它怎么工作</span>
            <Icon icon={ArrowDown} size="sm" />
          </a>
        </section>

        {/* ============ 学习工作流：四个入口汇入同一张今日纸 ============ */}
        <section
          id="workflow"
          className="landing-workflow landing-section"
          aria-labelledby="workflow-title"
        >
          <div className="landing-section-inner">
            <Reveal>
              <div className="landing-section-heading landing-heading-split">
                <div>
                  <p className="landing-section-kicker">一条学习流</p>
                  <h2 id="workflow-title">
                    零散的信息，
                    <br />
                    最后都落到今天。
                  </h2>
                </div>
                <p>
                  不再在群聊、课表、录音和文件夹之间来回找。
                  学委把散落的学习线索整理成安排，你确认后再进入今日。
                </p>
              </div>
            </Reveal>

            <div className="landing-flow-composition">
              <div className="landing-flow-sources">
                {INPUT_SOURCES.map((source, index) => (
                  <div className="landing-flow-source" key={source.label}>
                    <span className="landing-flow-icon">
                      <Icon icon={source.icon} size="sm" />
                    </span>
                    <div>
                      <h3>{source.label}</h3>
                      <p>{source.detail}</p>
                    </div>
                    <span className="landing-flow-index" aria-hidden="true">
                      0{index + 1}
                    </span>
                  </div>
                ))}
              </div>

              <div className="landing-flow-merge" aria-hidden="true">
                <span />
                <Icon icon={ArrowRight} size="sm" />
              </div>

              <Reveal className="landing-flow-destination">
                <div className="landing-destination-paper">
                  <p className="landing-destination-label">今日</p>
                  <h3>先做最重要的那一件。</h3>
                  <div className="landing-destination-task is-priority">
                    <span className="landing-task-marker" aria-hidden="true" />
                    <div>
                      <p>数据结构作业</p>
                      <span>今晚 23:59 · 班级通知</span>
                    </div>
                    <Bell size={16} aria-hidden="true" />
                  </div>
                  <div className="landing-destination-task">
                    <span className="landing-task-marker" aria-hidden="true" />
                    <div>
                      <p>复习图的遍历</p>
                      <span>来自今天的课堂纪要</span>
                    </div>
                  </div>
                  <div className="landing-destination-task">
                    <span className="landing-task-marker" aria-hidden="true" />
                    <div>
                      <p>机器学习 · 二教 105</p>
                      <span>14:00 开始 · 课表</span>
                    </div>
                  </div>
                  <p className="landing-destination-footnote">每项安排都保留来源，方便回头核对。</p>
                </div>
              </Reveal>
            </div>

            <div className="landing-flow-steps">
              <div>
                <span>01</span>
                <p>收集学习信息</p>
              </div>
              <span className="landing-step-line" aria-hidden="true" />
              <div>
                <span>02</span>
                <p>整理并保留出处</p>
              </div>
              <span className="landing-step-line" aria-hidden="true" />
              <div>
                <span>03</span>
                <p>确认后安排到今日</p>
              </div>
            </div>
          </div>
        </section>

        {/* ============ 可核对：一个具体的问答出处示例 ============ */}
        <section
          id="evidence"
          className="landing-evidence landing-section"
          aria-labelledby="evidence-title"
        >
          <div className="landing-section-inner landing-evidence-grid">
            <Reveal className="landing-evidence-copy">
              <p className="landing-section-kicker">可核对，才可信</p>
              <h2 id="evidence-title">
                它给你的不只是答案，
                <br />
                还有翻到原文的路。
              </h2>
              <p>
                答疑引用课件页码，通知解析回指原文，课堂纪要对应录音。
                不确定的地方会说明，而不是替你补上一个听起来合理的答案。
              </p>
              <ul className="landing-evidence-list">
                <li>
                  <Icon icon={FileText} size="sm" />
                  课件回答定位到具体页码
                </li>
                <li>
                  <Icon icon={Mic} size="sm" />
                  课堂要点回到对应录音片段
                </li>
                <li>
                  <Icon icon={Mail} size="sm" />
                  通知待办保留原始内容
                </li>
              </ul>
            </Reveal>

            <Reveal delay={90} className="landing-evidence-demo">
              <figure className="landing-citation-figure">
                <div className="landing-citation-question">
                  <span>关于今天的课</span>
                  <blockquote>“DFS 和 BFS 的区别是什么？”</blockquote>
                </div>
                <div className="landing-citation-answer">
                  <p>
                    DFS 优先沿一条路径深入，直到无法继续再回溯；BFS
                    逐层访问相邻节点。两者的遍历顺序和适用场景不同。
                  </p>
                  <div className="landing-citation-source">
                    <BookOpen size={17} aria-hidden="true" />
                    <div>
                      <span>数据结构与算法 · 课件</span>
                      <strong>第 128 页 · 图的遍历</strong>
                    </div>
                  </div>
                </div>
                <figcaption>界面内容为功能示例，非真实用户记录。</figcaption>
              </figure>
            </Reveal>
          </div>
        </section>

        {/* ============ 克制原则：深底、少装饰、四条清楚的边界 ============ */}
        <section className="landing-principles" aria-labelledby="principles-title">
          <div className="landing-section-inner">
            <Reveal>
              <div className="landing-principles-heading">
                <p className="landing-section-kicker">有所不为</p>
                <h2 id="principles-title">宁可少说一句，也不打扰你。</h2>
                <ShieldCheck size={28} strokeWidth={1.4} aria-hidden="true" />
              </div>
            </Reveal>

            <div className="landing-principles-grid">
              {PRINCIPLES.map((principle, index) => (
                <article key={principle.title}>
                  <span>{String(index + 1).padStart(2, "0")}</span>
                  <h3>{principle.title}</h3>
                  <p>{principle.description}</p>
                </article>
              ))}
            </div>
          </div>
        </section>

        {/* ============ 最终行动：真实下载地址或如实说明内测 ============ */}
        <section
          id="download"
          className="landing-download landing-section"
          aria-labelledby="download-title"
        >
          <div className="landing-section-inner">
            <Reveal>
              <div className="landing-download-composition">
                <div className="landing-download-mascot" aria-hidden="true">
                  <XueweiMascot size={92} />
                </div>
                <div className="landing-download-copy">
                  <p className="landing-section-kicker">开始使用</p>
                  <h2 id="download-title">把学委放到学习桌上。</h2>
                  <p>
                    网页版查看今日、课表、纪要与通知；App
                    用于课堂录音和随时查看。数据在同一账号下汇合。
                  </p>

                  <div className="landing-download-actions">
                    <Link to="/login" className="landing-primary-action">
                      登录网页版
                      <Icon icon={ArrowRight} size="sm" />
                    </Link>

                    {siteConfig.androidUrl ? (
                      <a
                        href={siteConfig.androidUrl}
                        target="_blank"
                        rel="noreferrer"
                        className="landing-secondary-action"
                      >
                        下载 Android 版
                        <Icon icon={ArrowDown} size="sm" />
                      </a>
                    ) : null}

                    {siteConfig.iosUrl ? (
                      <a
                        href={siteConfig.iosUrl}
                        target="_blank"
                        rel="noreferrer"
                        className="landing-secondary-action"
                      >
                        iOS / TestFlight
                        <Icon icon={ArrowDown} size="sm" />
                      </a>
                    ) : null}
                  </div>

                  <p className="landing-download-note">
                    {hasDownload
                      ? "下载前请确认来源；安装与使用问题可联系内测管理员。"
                      : "安装包与内测资格可向管理员咨询；网页版支持登录和注册，是否开放自助注册以页面状态为准。"}
                  </p>
                </div>

                {siteConfig.qrImageUrl ? (
                  <div className="landing-download-qr">
                    <img src={siteConfig.qrImageUrl} alt="扫码下载学委 App" />
                    <span>扫码下载</span>
                  </div>
                ) : (
                  <div className="landing-invite-note">
                    <span>账号入口</span>
                    <p>
                      <Link to="/login">登录</Link>
                      <span aria-hidden="true"> · </span>
                      <Link to="/register">注册</Link>
                    </p>
                    <small>开放状态以注册页为准</small>
                  </div>
                )}
              </div>
            </Reveal>
          </div>
        </section>
      </main>

      <footer className="landing-footer">
        <div className="landing-footer-inner">
          <div className="landing-footer-brand">
            <XueweiMascot size={22} />
            <span>学委 · 只对你负责</span>
          </div>
          <div className="landing-footer-meta">
            <span>© 2026 学委</span>
            {siteConfig.icp ? (
              <a href="https://beian.miit.gov.cn/" target="_blank" rel="noreferrer">
                {siteConfig.icp}
              </a>
            ) : null}
          </div>
        </div>
      </footer>
    </div>
  );
}
