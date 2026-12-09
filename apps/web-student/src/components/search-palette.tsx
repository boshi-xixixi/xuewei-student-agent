import { useQuery } from "@tanstack/react-query";
import { useNavigate } from "@tanstack/react-router";
import { request, type Schemas } from "@xuewei/api-client";
import { Icon } from "@xuewei/ui";
import {
  Bell,
  BookOpen,
  CalendarDays,
  CheckSquare,
  Clock3,
  FileQuestion,
  FileText,
  LoaderCircle,
  Mail,
  Search,
  Sparkles,
  X,
} from "lucide-react";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { validateCourseSearch } from "../lib/course-tabs";

/** 搜索结果类型对应的中文标签和图标，未知类型使用统一文档图标。 */
const RESULT_META: Record<
  Schemas["SearchResultOut"]["type"],
  { label: string; icon: typeof FileText }
> = {
  course: { label: "课程", icon: BookOpen },
  material: { label: "课件", icon: FileText },
  notice: { label: "通知原文", icon: Mail },
  notification: { label: "提醒", icon: Bell },
  ddl: { label: "待办", icon: CheckSquare },
  minute: { label: "纪要", icon: FileText },
  exam: { label: "考试", icon: CalendarDays },
  review_card: { label: "复习卡", icon: BookOpen },
  question: { label: "题目", icon: FileQuestion },
  file_job: { label: "文件任务", icon: Clock3 },
};

/** 空关键词时展示的常用入口，全部是已存在的真实页面。 */
const QUICK_LINKS = [
  { label: "今日安排", description: "课程、待办与提醒", to: "/today", icon: CalendarDays },
  { label: "问学委", description: "基于你的真实记录提问", to: "/assistant", icon: Sparkles },
  { label: "全部课程", description: "课件、纪要与相关待办", to: "/courses", icon: BookOpen },
  { label: "全部待办", description: "完成、恢复与延期", to: "/todos", icon: CheckSquare },
] as const;

/**
 * 全局搜索面板。
 * 使用原生 dialog 获得焦点圈定与 Escape 关闭；输入至少 2 字后防抖请求真实搜索接口。
 */
export function SearchPalette({ onClose }: { onClose: () => void }) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const navigate = useNavigate();
  const closingRef = useRef(false);
  const [query, setQuery] = useState("");
  const [debounced, setDebounced] = useState("");
  const [activeIndex, setActiveIndex] = useState(0);

  // 打开时进入模态并聚焦输入框；原生 dialog 负责 Tab 焦点限制。
  useEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog || dialog.open) return;
    dialog.showModal();
    inputRef.current?.focus();
  }, []);

  // 280ms 防抖，避免每个字符都发起跨表搜索。
  useEffect(() => {
    const timer = window.setTimeout(() => setDebounced(query.trim()), 280);
    return () => window.clearTimeout(timer);
  }, [query]);

  const enabled = debounced.length >= 2;
  const search = useQuery({
    queryKey: ["global-search", debounced],
    queryFn: () =>
      request("get", "/api/v1/search", {
        query: { q: debounced, page: 1, page_size: 12 },
      }),
    enabled,
  });

  const results = search.data?.items ?? [];
  const visibleResults = enabled ? results : [];
  const itemCount = enabled ? visibleResults.length : QUICK_LINKS.length;

  // 结果变少或从常用入口切换到搜索结果时，避免高亮停留在不存在的下标。
  useLayoutEffect(() => {
    if (activeIndex >= itemCount) {
      setActiveIndex(0);
      return;
    }
    document.getElementById(`search-option-${activeIndex}`)?.scrollIntoView({ block: "nearest" });
  }, [activeIndex, itemCount]);

  /** 先关闭原生模态再通知外层卸载，避免 Escape 触发重复 onClose。 */
  function handleClose() {
    if (closingRef.current) return;
    closingRef.current = true;
    dialogRef.current?.close();
    onClose();
  }

  /** 跳转到后端给出的业务路由；课程和待办显式解析参数，避免查询串被拼进 pathname。 */
  function goTo(path: string) {
    handleClose();
    const todoMatch = path.match(/^\/todos\/([0-9a-f-]+)(?:\?.*)?$/i);
    if (todoMatch) {
      void navigate({ to: "/todos/$ddlId", params: { ddlId: todoMatch[1] } });
      return;
    }
    const courseMatch = path.match(/^\/courses\/([0-9a-f-]+)(?:\?(.*))?$/i);
    if (courseMatch) {
      const query = new URLSearchParams(courseMatch[2] ?? "");
      void navigate({
        to: "/courses/$courseId",
        params: { courseId: courseMatch[1] },
        search: validateCourseSearch(Object.fromEntries(query.entries())),
      });
      return;
    }
    void navigate({ to: path as never });
  }

  /** 键盘上下选择、Enter 打开；输入框内不拦截普通字符和中文组词。 */
  function handleKeyDown(event: React.KeyboardEvent<HTMLInputElement>) {
    if (event.nativeEvent.isComposing) return;
    if (event.key === "ArrowDown") {
      event.preventDefault();
      setActiveIndex((index) => (itemCount === 0 ? 0 : (index + 1) % itemCount));
    } else if (event.key === "ArrowUp") {
      event.preventDefault();
      setActiveIndex((index) => (itemCount === 0 ? 0 : (index - 1 + itemCount) % itemCount));
    } else if (event.key === "Enter" && itemCount > 0) {
      event.preventDefault();
      if (enabled) {
        const result = visibleResults[activeIndex];
        if (result) goTo(result.route);
      } else {
        const link = QUICK_LINKS[activeIndex];
        if (link) goTo(link.to);
      }
    }
  }

  return (
    <dialog
      ref={dialogRef}
      onClose={handleClose}
      onCancel={(event) => {
        event.preventDefault();
        handleClose();
      }}
      aria-label="全局搜索"
      className="fixed inset-x-0 top-[12vh] mx-auto w-[calc(100%-32px)] max-w-[620px] rounded-card border border-line-strong bg-surface p-0 text-ink shadow-[0_18px_60px_rgba(28,27,25,0.18)] backdrop:bg-ink/35 backdrop:backdrop-blur-[2px]"
    >
      <div className="flex items-center gap-3 border-b border-line px-4 py-3.5">
        <Icon icon={Search} size="md" className="shrink-0 text-pencil" />
        <input
          ref={inputRef}
          value={query}
          onChange={(event) => {
            setQuery(event.target.value);
            setActiveIndex(0);
          }}
          onKeyDown={handleKeyDown}
          placeholder="搜索课程、课件、通知、待办或纪要…"
          maxLength={100}
          aria-label="搜索关键词"
          aria-controls="search-results"
          aria-activedescendant={itemCount > 0 ? `search-option-${activeIndex}` : undefined}
          className="min-w-0 flex-1 bg-transparent text-[15px] text-ink placeholder:text-pencil focus:outline-none"
        />
        <kbd className="hidden rounded-tag border border-line px-1.5 py-0.5 text-[10px] text-pencil sm:block">
          ESC
        </kbd>
        <button
          type="button"
          onClick={handleClose}
          aria-label="关闭搜索"
          className="flex h-8 w-8 shrink-0 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink sm:hidden"
        >
          <Icon icon={X} size="sm" />
        </button>
      </div>

      <div
        id="search-results"
        role="listbox"
        aria-label="搜索结果"
        className="max-h-[56vh] overflow-y-auto p-2"
      >
        {!enabled ? (
          <>
            <p className="px-3 py-2 text-[11px] font-semibold tracking-[0.5px] text-pencil">
              常用入口
            </p>
            {QUICK_LINKS.map((item, index) => (
              <button
                key={item.to}
                id={`search-option-${index}`}
                type="button"
                role="option"
                aria-selected={activeIndex === index}
                onMouseEnter={() => setActiveIndex(index)}
                onClick={() => goTo(item.to)}
                className={`flex w-full items-center gap-3 rounded-btn px-3 py-2.5 text-left ${
                  activeIndex === index ? "bg-pen-soft" : "hover:bg-row-hover"
                }`}
              >
                <Icon icon={item.icon} size="sm" className="text-pencil" />
                <span className="min-w-0 flex-1">
                  <span className="block text-[14px] font-medium text-ink">{item.label}</span>
                  <span className="block text-[12px] text-pencil">{item.description}</span>
                </span>
                <Icon icon={Search} size="sm" className="text-pencil opacity-0" />
              </button>
            ))}
          </>
        ) : search.isLoading ? (
          <div className="flex items-center justify-center gap-2 py-10 text-[13px] text-pencil">
            <Icon icon={LoaderCircle} size="sm" className="animate-spin" />
            正在搜索你的记录…
          </div>
        ) : search.isError ? (
          <div role="alert" className="px-4 py-8 text-center text-[13px] leading-[1.7] text-redpen">
            {search.error instanceof Error ? search.error.message : "搜索暂时不可用，请稍后重试"}
          </div>
        ) : results.length === 0 ? (
          <div className="px-4 py-10 text-center">
            <p className="text-[14px] font-medium text-ink">没有找到相关记录</p>
            <p className="mt-1.5 text-[12px] leading-[1.7] text-pencil">
              试试更短的关键词，或检查课程、通知和待办是否属于当前账号。
            </p>
          </div>
        ) : (
          results.map((result, index) => {
            const meta = RESULT_META[result.type] ?? RESULT_META.minute;
            return (
              <button
                key={`${result.type}:${result.id}`}
                id={`search-option-${index}`}
                type="button"
                role="option"
                aria-selected={activeIndex === index}
                onMouseEnter={() => setActiveIndex(index)}
                onClick={() => goTo(result.route)}
                className={`flex w-full items-start gap-3 rounded-btn px-3 py-2.5 text-left ${
                  activeIndex === index ? "bg-pen-soft" : "hover:bg-row-hover"
                }`}
              >
                <span className="mt-0.5 flex h-7 w-7 shrink-0 items-center justify-center rounded-btn bg-paper text-pencil">
                  <Icon icon={meta.icon} size="sm" />
                </span>
                <span className="min-w-0 flex-1">
                  <span className="flex items-center gap-2">
                    <span className="text-[11px] font-medium text-pencil">{meta.label}</span>
                    <span className="truncate text-[14px] font-medium text-ink">
                      {result.title}
                    </span>
                  </span>
                  {result.summary ? (
                    <span className="mt-0.5 line-clamp-2 block text-[12px] leading-[1.55] text-pencil">
                      {result.summary}
                    </span>
                  ) : null}
                  {result.page_start ? (
                    <span className="mt-0.5 block text-[11px] text-pencil">
                      第 {result.page_start}
                      {result.page_end && result.page_end > result.page_start
                        ? `–${result.page_end}`
                        : ""}{" "}
                      页
                    </span>
                  ) : null}
                </span>
              </button>
            );
          })
        )}
      </div>

      <div className="flex items-center justify-between border-t border-line px-4 py-2 text-[11px] text-pencil">
        <span>↑↓ 选择 · Enter 打开</span>
        <span>只搜索当前账号可见的内容</span>
      </div>
    </dialog>
  );
}
