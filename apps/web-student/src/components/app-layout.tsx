import { Link, Outlet, useRouterState } from "@tanstack/react-router";
import { cn, Icon, PageTransition } from "@xuewei/ui";
import { MotionProvider } from "@xuewei/ui/motion/primitives";
import {
  BookOpen,
  CalendarDays,
  CheckSquare,
  FileText,
  LogOut,
  Mail,
  PanelLeftClose,
  PanelLeftOpen,
  Search,
  Settings,
  Sparkles,
  Sun,
  UserRound,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { Toaster } from "sonner";
import { useCurrentUser, useLogout } from "../lib/auth";
import { useMaintenanceStatus } from "../lib/ops";
import { ConsentGate } from "./consent-gate";
import { DataProviders } from "./data-providers";
import { MaintenancePage } from "./maintenance-page";
import { SearchPalette } from "./search-palette";
import { XueweiMascot } from "./xuewei-mascot";

/** 主导航：今日 / 问答 / 课程 / 待办 / 课表 / 纪要 / 通知 */
const NAV_ITEMS = [
  { to: "/today", label: "今日", icon: Sun },
  { to: "/assistant", label: "问答", icon: Sparkles },
  { to: "/courses", label: "课程", icon: BookOpen },
  { to: "/todos", label: "待办", icon: CheckSquare },
  { to: "/timetable", label: "课表", icon: CalendarDays },
  { to: "/minutes", label: "纪要", icon: FileText },
  { to: "/notices", label: "通知", icon: Mail },
  { to: "/me", label: "我的", icon: UserRound },
] as const;

/** 移动端固定五项；课表、纪要与通知从课程中心或“我的”进入。 */
const MOBILE_NAV_ITEMS = [
  NAV_ITEMS[0],
  NAV_ITEMS[2],
  NAV_ITEMS[1],
  NAV_ITEMS[3],
  NAV_ITEMS[7],
] as const;

/** 折叠状态在 localStorage 中的键；只记界面偏好，不存任何业务数据 */
const SIDEBAR_STORAGE_KEY = "xuewei.sidebar.collapsed";

/**
 * 读取侧栏折叠偏好。
 * 本地存储不可用或值损坏时默认展开，不能因为偏好读取失败挡住导航。
 */
function readSidebarCollapsed(): boolean {
  try {
    return window.localStorage.getItem(SIDEBAR_STORAGE_KEY) === "1";
  } catch {
    return false;
  }
}

/**
 * 学生端主框架。
 * 桌面端：侧栏可在 240px 展开态与 72px 图标栏之间切换，宽度由 flex 结构自然分配，
 * 主内容区不写死 margin，避免侧栏宽度变化后遮挡内容；
 * 移动端（< md）：顶部品牌栏 + 底部五项导航，不展示折叠按钮。
 * 页面切换用 PageTransition，只动 opacity 与 transform。
 */
function AppLayoutContent() {
  const { data: user } = useCurrentUser();
  const logout = useLogout();
  const pathname = useRouterState({ select: (state) => state.location.pathname });
  const [collapsed, setCollapsed] = useState(readSidebarCollapsed);
  const [searchOpen, setSearchOpen] = useState(false);
  const [maintenanceMessage, setMaintenanceMessage] = useState<string | null>(null);
  const searchTriggerRef = useRef<HTMLButtonElement>(null);
  const handleMaintenance = useCallback((message: string) => setMaintenanceMessage(message), []);
  useMaintenanceStatus(Boolean(user), handleMaintenance);

  // 桌面与手机统一支持 ⌘/Ctrl+K；输入框聚焦时也允许唤起，避免用户先失焦。
  useEffect(() => {
    /** 监听全局搜索快捷键，忽略浏览器保留的其他组合。 */
    function handleShortcut(event: KeyboardEvent) {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        setSearchOpen(true);
      }
    }
    window.addEventListener("keydown", handleShortcut);
    return () => window.removeEventListener("keydown", handleShortcut);
  }, []);

  /** 切换侧栏并持久化偏好；写入失败只影响本次会话，不影响交互 */
  function toggleSidebar() {
    setCollapsed((previous) => {
      const next = !previous;
      try {
        window.localStorage.setItem(SIDEBAR_STORAGE_KEY, next ? "1" : "0");
      } catch {
        // 隐私模式或存储已满时保持当前内存状态即可
      }
      return next;
    });
  }

  if (maintenanceMessage) {
    return <MaintenancePage message={maintenanceMessage} />;
  }

  return (
    <div className="flex min-h-screen bg-paper">
      <ConsentGate />
      {searchOpen ? (
        <SearchPalette
          onClose={() => {
            setSearchOpen(false);
            searchTriggerRef.current?.focus();
          }}
        />
      ) : null}
      {/* 键盘用户按 Tab 首先跳到正文，不必逐项穿过整个导航 */}
      <a href="#main-content" className="skip-link">
        跳到主要内容
      </a>

      {/* ============ 桌面端侧边栏 ============ */}
      <aside
        className={cn(
          "sticky top-0 hidden h-screen shrink-0 flex-col overflow-hidden border-r border-line bg-surface py-5 transition-[width] duration-(--dur-base) ease-(--ease-in-out) motion-reduce:transition-none md:flex",
          collapsed ? "w-[72px]" : "w-[240px]",
        )}
        aria-label="桌面端侧边栏"
      >
        <div
          className={cn(
            "mb-7 flex shrink-0 items-center",
            collapsed ? "flex-col gap-3 px-2" : "justify-between gap-2 px-5",
          )}
        >
          <Link
            to="/today"
            className={cn("flex min-w-0 items-center", collapsed ? "justify-center" : "gap-2.5")}
            aria-label="学委首页"
          >
            <XueweiMascot size={34} />
            <span
              className={cn(
                "whitespace-nowrap font-display text-[21px] font-semibold tracking-[0.02em] text-ink",
                collapsed && "sr-only",
              )}
            >
              学委
            </span>
          </Link>

          <button
            type="button"
            onClick={toggleSidebar}
            className="pressable flex h-8 w-8 shrink-0 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink"
            aria-label={collapsed ? "展开侧边栏" : "收起侧边栏"}
            aria-expanded={!collapsed}
            title={collapsed ? "展开侧边栏" : "收起侧边栏"}
          >
            <Icon icon={collapsed ? PanelLeftOpen : PanelLeftClose} size="sm" />
          </button>
        </div>

        <nav
          className="flex min-h-0 flex-1 flex-col gap-1 overflow-y-auto px-3"
          aria-label="主导航"
        >
          <button
            ref={searchTriggerRef}
            type="button"
            onClick={() => setSearchOpen(true)}
            title={collapsed ? "搜索（⌘/Ctrl + K）" : undefined}
            aria-label="全局搜索（⌘/Ctrl + K）"
            aria-haspopup="dialog"
            className={cn(
              "mb-3 flex h-9 shrink-0 items-center rounded-btn border border-line bg-paper text-[12px] text-pencil transition-colors hover:border-line-strong hover:text-ink",
              collapsed ? "justify-center px-0" : "gap-2 px-2.5",
            )}
          >
            <Icon icon={Search} size="sm" />
            <span className={cn("flex-1 text-left", collapsed && "sr-only")}>搜索</span>
            <kbd
              className={cn(
                "rounded-tag border border-line px-1 text-[10px]",
                collapsed && "sr-only",
              )}
            >
              ⌘K
            </kbd>
          </button>
          <p
            className={cn(
              "mb-2 h-[17px] px-3 text-[11px] font-semibold tracking-[0.6px] text-pencil",
              collapsed && "sr-only",
            )}
          >
            工作台
          </p>
          {NAV_ITEMS.map((item) => {
            const active = pathname.startsWith(item.to);
            return (
              <Link
                key={item.to}
                to={item.to}
                aria-current={active ? "page" : undefined}
                title={collapsed ? item.label : undefined}
                className={cn(
                  "group relative flex items-center rounded-btn py-2.5 text-[14px] transition-colors duration-(--dur-fast) ease-(--ease-in-out)",
                  collapsed ? "justify-center px-0" : "gap-2.5 px-3",
                  active
                    ? "bg-row-hover font-semibold text-ink"
                    : "text-pencil hover:bg-row-hover hover:text-ink",
                )}
              >
                {/* 左侧 3px 指示条，scaleY 弹性生长 */}
                <span
                  className={cn(
                    "nav-indicator absolute top-1/2 left-0 h-[18px] w-[3px] -translate-y-1/2 rounded-r-[2px] bg-pen",
                    active ? "scale-y-100" : "scale-y-0",
                  )}
                  aria-hidden="true"
                />
                <Icon
                  icon={item.icon}
                  size="sm"
                  className="transition-transform duration-(--dur-fast) ease-(--ease-spring) group-hover:translate-x-[2px]"
                />
                <span className={cn("truncate whitespace-nowrap", collapsed && "sr-only")}>
                  {item.label}
                </span>
              </Link>
            );
          })}
        </nav>

        <div className="mt-auto shrink-0 px-3">
          {/* 一句品牌约束，避免侧栏空得像会话列表；折叠时隐藏 */}
          {!collapsed ? (
            <div className="mx-3 mb-4 rounded-btn border border-line bg-paper px-3 py-2.5">
              <p className="text-[12px] leading-[1.6] text-pencil">不打小报告，只对你负责。</p>
            </div>
          ) : null}

          <div
            className={cn("flex items-center py-2", collapsed ? "flex-col gap-1" : "gap-2.5 px-3")}
          >
            <Link
              to="/me"
              className="flex min-w-0 flex-1 items-center gap-2.5 rounded-btn"
              aria-label="打开我的页面"
              title={collapsed ? "我的" : undefined}
            >
              <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-pen-soft">
                <XueweiMascot size={26} />
              </span>
              <span className={cn("min-w-0 flex-1", collapsed && "sr-only")}>
                <span className="block truncate text-[13px] font-medium text-ink">
                  {user?.display_name ?? "同学"}
                </span>
                <span className="block truncate text-[11px] text-pencil">{user?.email ?? ""}</span>
              </span>
            </Link>
            <Link
              to="/settings"
              search={{ tab: undefined }}
              className={cn(
                "pressable flex h-8 w-8 shrink-0 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink",
                (pathname.startsWith("/settings") || pathname.startsWith("/me")) &&
                  "bg-pen-soft text-pen",
              )}
              aria-label="打开设置"
              title="设置"
            >
              <Icon icon={Settings} size="sm" />
            </Link>
            <button
              type="button"
              onClick={() => logout.mutate()}
              disabled={logout.isPending}
              className="pressable flex h-8 w-8 shrink-0 items-center justify-center rounded-btn text-pencil hover:text-ink disabled:opacity-45"
              aria-label="退出登录"
              title="退出登录"
            >
              <Icon icon={LogOut} size="sm" />
            </button>
          </div>
        </div>
      </aside>

      {/* ============ 主内容区：flex-1 自动占满侧栏之外的宽度 ============ */}
      <div className="flex min-w-0 flex-1 flex-col">
        {/* 移动端顶部品牌栏 */}
        <header className="sticky top-0 z-10 flex h-14 items-center justify-between border-b border-line bg-paper/90 px-5 backdrop-blur-md md:hidden">
          <Link to="/today" className="flex items-center gap-2">
            <XueweiMascot size={28} />
            <span className="text-[17px] font-bold text-ink">学委</span>
          </Link>
          <div className="flex items-center gap-1">
            <button
              type="button"
              onClick={() => setSearchOpen(true)}
              className="pressable flex h-9 w-9 items-center justify-center rounded-btn text-pencil hover:bg-row-hover hover:text-ink"
              aria-label="全局搜索"
              aria-haspopup="dialog"
            >
              <Icon icon={Search} size="sm" />
            </button>
            <Link
              to="/settings"
              search={{ tab: undefined }}
              className={cn(
                "pressable flex h-9 w-9 items-center justify-center rounded-btn text-pencil hover:text-ink",
                (pathname.startsWith("/settings") || pathname.startsWith("/me")) &&
                  "bg-pen-soft text-pen",
              )}
              aria-label="打开设置"
            >
              <Icon icon={Settings} size="sm" />
            </Link>
            <button
              type="button"
              onClick={() => logout.mutate()}
              disabled={logout.isPending}
              className="pressable flex h-9 items-center gap-1 rounded-btn px-2 text-[12px] text-pencil hover:text-ink disabled:opacity-45"
              aria-label="退出登录"
            >
              <Icon icon={LogOut} size="sm" />
              <span>退出</span>
            </button>
          </div>
        </header>

        <main
          id="main-content"
          tabIndex={-1}
          className="relative z-2 mx-auto w-full max-w-3xl flex-1 px-5 pt-8 pb-28 outline-none sm:px-6 md:px-10 md:pt-10 md:pb-16"
        >
          <PageTransition routeKey={pathname}>
            <Outlet />
          </PageTransition>
        </main>
      </div>

      {/* ============ 移动端底部导航 ============ */}
      <nav
        className="fixed inset-x-0 bottom-0 z-30 border-t border-line bg-surface/95 pb-[env(safe-area-inset-bottom)] backdrop-blur-md md:hidden"
        aria-label="移动端主导航"
      >
        <div className="mx-auto flex max-w-md items-stretch justify-around">
          {MOBILE_NAV_ITEMS.map((item) => {
            const active =
              pathname.startsWith(item.to) ||
              (item.to === "/courses" && pathname.startsWith("/timetable"));
            return (
              <Link
                key={item.to}
                to={item.to}
                aria-current={active ? "page" : undefined}
                className={cn(
                  "relative flex min-h-[60px] flex-1 flex-col items-center justify-center gap-1 text-[11px] transition-colors",
                  active ? "font-semibold text-pen" : "text-pencil",
                )}
              >
                {/* 顶部 2px 指示条 */}
                <span
                  className={cn(
                    "nav-indicator absolute top-0 h-[2px] w-8 origin-center rounded-full bg-pen",
                    active ? "scale-x-100" : "scale-x-0",
                  )}
                  aria-hidden="true"
                />
                <Icon icon={item.icon} size="sm" />
                {item.label}
              </Link>
            );
          })}
        </div>
      </nav>
    </div>
  );
}

/**
 * 工作台外层：集中提供查询缓存、页面动效和全局轻提示。
 * Provider 不随子路由切换重建，避免导航时丢失缓存或重复加载。
 */
export function AppLayout() {
  return (
    <DataProviders>
      <MotionProvider>
        <Toaster position="top-center" richColors={false} />
        <AppLayoutContent />
      </MotionProvider>
    </DataProviders>
  );
}
