import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request } from "@xuewei/api-client";
import { Icon } from "@xuewei/ui";
import type { LucideIcon } from "lucide-react";
import {
  Bell,
  BookOpen,
  CalendarDays,
  ChartNoAxesColumnIncreasing,
  CheckSquare,
  ChevronRight,
  FileQuestion,
  FileText,
  FolderCog,
  Mail,
  RotateCcw,
  Settings,
  Sparkles,
} from "lucide-react";
import { useCurrentUser } from "../lib/auth";

/** “我的”页面聚合入口；每一项都通向已经存在的真实功能。 */
interface MeEntry {
  to:
    | "/today"
    | "/courses"
    | "/academics"
    | "/review"
    | "/questions"
    | "/file-tools"
    | "/todos"
    | "/notices"
    | "/minutes"
    | "/timetable"
    | "/settings";
  title: string;
  description: string;
  icon: LucideIcon;
  meta?: string;
}

/**
 * 我的页面。
 * 按“学习内容 / 提醒与安排 / 账号”分组，不做工具宫格；数量均来自当前账号真实查询。
 */
export function MePage() {
  const { data: user } = useCurrentUser();
  const courses = useQuery({
    queryKey: ["courses"],
    queryFn: () => request("get", "/api/v1/courses"),
  });
  const todos = useQuery({
    queryKey: ["ddls", "me-pending"],
    queryFn: () => request("get", "/api/v1/ddls", { query: { status: "pending", limit: 200 } }),
  });
  const notifications = useQuery({
    queryKey: ["notifications"],
    queryFn: () => request("get", "/api/v1/notifications", { query: { limit: 50 } }),
  });
  const recordings = useQuery({
    queryKey: ["recordings", "me"],
    queryFn: () => request("get", "/api/v1/recordings", { query: { limit: 50 } }),
  });

  /** 数量达到请求上限时显示“+”，避免把截断结果误报为总数。 */
  function formatCount(count: number | undefined, limit: number, unit: string): string | undefined {
    if (count === undefined) return undefined;
    return `${count >= limit ? `${limit}+` : count} ${unit}`;
  }

  const pendingCount = todos.data?.length;
  const unreadCount = notifications.data?.filter((item) => !item.read_at).length;
  const courseCount = courses.data?.length;
  const recordingCount = recordings.data?.length;

  const learningEntries: MeEntry[] = [
    {
      to: "/courses",
      title: "我的课程",
      description: "课件、问答、纪要与课程待办",
      icon: BookOpen,
      meta: courseCount === undefined ? undefined : `${courseCount} 门`,
    },
    {
      to: "/academics",
      title: "学业",
      description: "绩点、成绩与考试安排",
      icon: ChartNoAxesColumnIncreasing,
    },
    {
      to: "/review",
      title: "复习卡",
      description: "今日到期、间隔复习与知识点正确率",
      icon: RotateCcw,
    },
    {
      to: "/questions",
      title: "错题与好题",
      description: "题干、答案、图片 OCR 与加入复习卡",
      icon: FileQuestion,
    },
    {
      to: "/file-tools",
      title: "文件工具",
      description: "图片转 PDF、合并拆分、OCR 与导入资料",
      icon: FolderCog,
    },
    {
      to: "/minutes",
      title: "课堂纪要",
      description: "录音、转写、重点与待办确认",
      icon: FileText,
      meta: formatCount(recordingCount, 50, "条"),
    },
    {
      to: "/todos",
      title: "待办与 DDL",
      description: "按截止时间安排，完成后保留记录",
      icon: CheckSquare,
      meta: formatCount(pendingCount, 200, "项待完成"),
    },
  ];

  const scheduleEntries: MeEntry[] = [
    {
      to: "/today",
      title: "今日",
      description: "今天的课程、提醒和待办",
      icon: Sparkles,
    },
    {
      to: "/timetable",
      title: "课表与教学周",
      description: "查看本周课程、教室与调课",
      icon: CalendarDays,
    },
    {
      to: "/notices",
      title: "通知与提醒",
      description: "通知解析、已读状态和主动提醒",
      icon: Bell,
      meta: formatCount(unreadCount, 50, "条未读"),
    },
  ];

  return (
    <div className="flex flex-col gap-8">
      <header>
        <p className="mb-1 text-[13px] text-pencil">学习记录、提醒与账号</p>
        <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">我的</h1>
      </header>

      <section aria-label="账号信息">
        <div className="flex items-center gap-4 border-y border-line py-5">
          <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-full bg-pen-soft text-pen">
            <Icon icon={BookOpen} size="md" />
          </span>
          <div className="min-w-0 flex-1">
            <h2 className="truncate text-[18px] font-semibold text-ink">
              {user?.display_name ?? "同学"}
            </h2>
            <p className="mt-0.5 truncate text-[12px] text-pencil">
              {user?.email ?? "正在读取账号…"}
            </p>
          </div>
          <Link
            to="/settings"
            search={{ tab: undefined }}
            aria-label="打开账号设置"
            className="flex h-9 w-9 items-center justify-center rounded-btn text-pencil transition-colors hover:bg-row-hover hover:text-ink"
          >
            <Icon icon={Settings} size="sm" />
          </Link>
        </div>
      </section>

      <MeGroup title="学习内容" entries={learningEntries} />
      <MeGroup title="提醒与安排" entries={scheduleEntries} />

      <section aria-label="账号与隐私">
        <h2 className="mb-3 text-[12px] font-semibold tracking-[0.08em] text-pencil">账号与隐私</h2>
        <div className="overflow-hidden rounded-card border border-line bg-surface">
          <MeRow
            entry={{
              to: "/settings",
              title: "设置",
              description: "外观、提醒、安全、数据导出与停用账号",
              icon: Settings,
            }}
          />
          <div className="flex items-center gap-3 border-t border-line-soft px-4 py-3.5 text-[12px] text-pencil">
            <Icon icon={Mail} size="sm" />
            飞书连接与专注、复习记录将在对应功能接入后出现在这里。
          </div>
        </div>
      </section>
    </div>
  );
}

/** 一组“我的”入口，使用分隔线而非一堆独立卡片，减少视觉噪声。 */
function MeGroup({ title, entries }: { title: string; entries: MeEntry[] }) {
  return (
    <section aria-label={title}>
      <h2 className="mb-3 text-[12px] font-semibold tracking-[0.08em] text-pencil">{title}</h2>
      <div className="overflow-hidden rounded-card border border-line bg-surface">
        {entries.map((entry, index) => (
          <div key={entry.to} className={index > 0 ? "border-t border-line-soft" : undefined}>
            <MeRow entry={entry} />
          </div>
        ))}
      </div>
    </section>
  );
}

/** 单行入口：整行可点击，右侧显示真实数量与箭头。 */
function MeRow({ entry }: { entry: MeEntry }) {
  const IconComponent = entry.icon;
  return (
    <Link
      to={entry.to}
      className="group flex min-h-[72px] items-center gap-3 px-4 py-3.5 transition-colors hover:bg-row-hover"
    >
      <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-btn bg-paper text-pencil transition-colors group-hover:text-pen">
        <IconComponent size={18} strokeWidth={1.5} aria-hidden="true" />
      </span>
      <span className="min-w-0 flex-1">
        <span className="block text-[14px] font-semibold text-ink">{entry.title}</span>
        <span className="mt-0.5 block truncate text-[12px] text-pencil">{entry.description}</span>
      </span>
      {entry.meta ? <span className="shrink-0 text-[11px] text-pencil">{entry.meta}</span> : null}
      <Icon icon={ChevronRight} size="sm" className="shrink-0 text-pencil" />
    </Link>
  );
}
