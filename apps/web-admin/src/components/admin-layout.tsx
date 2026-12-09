import { Link, Outlet, useRouterState } from "@tanstack/react-router";
import { Avatar, Icon, PageTransition } from "@xuewei/ui";
import {
  Activity,
  BarChart3,
  FlaskConical,
  Hourglass,
  LogOut,
  MessageSquare,
  ScrollText,
  ShieldAlert,
  SlidersHorizontal,
  Users,
} from "lucide-react";
import { useCurrentUser, useLogout } from "../lib/auth";

/** 侧边栏导航，分三组 */
const NAV_GROUPS: Array<{
  label: string;
  items: Array<{
    to:
      | "/"
      | "/users"
      | "/usage"
      | "/feedback"
      | "/experiments"
      | "/events"
      | "/errors"
      | "/flags"
      | "/audit-logs";
    label: string;
    icon: typeof Users;
  }>;
}> = [
  {
    label: "运营",
    items: [
      { to: "/", label: "概览", icon: BarChart3 },
      { to: "/users", label: "用户", icon: Users },
      { to: "/usage", label: "配额与用量", icon: Hourglass },
      { to: "/feedback", label: "反馈", icon: MessageSquare },
    ],
  },
  {
    label: "数据",
    items: [
      { to: "/experiments", label: "实验", icon: FlaskConical },
      { to: "/errors", label: "错误看板", icon: ShieldAlert },
      { to: "/events", label: "事件浏览", icon: Activity },
    ],
  },
  {
    label: "系统",
    items: [
      { to: "/flags", label: "全局开关", icon: SlidersHorizontal },
      { to: "/audit-logs", label: "审计日志", icon: ScrollText },
    ],
  },
] as const;

/**
 * 管理端主框架：左侧栏 240px 固定 → 主内容区 padding 36px 40px。
 * 侧边栏选中项左侧有 3px 钢笔蓝竖条，悬停时图标右移 2px。
 */
export function AdminLayout() {
  const { data: user } = useCurrentUser();
  const logout = useLogout();
  const pathname = useRouterState({ select: (state) => state.location.pathname });

  return (
    <div className="min-h-screen bg-paper md:flex">
      <a href="#admin-main-content" className="skip-link">
        跳到主要内容
      </a>
      <aside className="sticky top-0 hidden h-screen w-[240px] shrink-0 border-r border-line bg-surface py-6 md:block">
        <div className="mb-7 flex items-center gap-3 px-6">
          <Avatar size="md" />
          <span className="font-display text-[21px] font-semibold tracking-[0.02em] text-ink">
            学委
          </span>
          <span className="ml-auto rounded-tag border border-line-strong px-1.5 py-0.5 text-[10px] font-semibold text-pencil">
            管理端
          </span>
        </div>

        <nav className="flex flex-col gap-7" aria-label="主导航">
          {NAV_GROUPS.map((group) => (
            <div key={group.label} className="px-3">
              <div className="mb-2 px-3 text-[11px] font-semibold tracking-[0.6px] text-pencil">
                {group.label}
              </div>
              <div className="flex flex-col gap-0.5">
                {group.items.map((item) => {
                  const active = item.to === "/" ? pathname === "/" : pathname.startsWith(item.to);
                  return (
                    <Link
                      key={item.to}
                      to={item.to}
                      className={`group relative flex items-center gap-2.5 rounded-btn px-3 py-2.5 text-[14px] transition-colors duration-(--dur-fast) ease-(--ease-in-out) ${
                        active
                          ? "bg-row-hover font-semibold text-ink"
                          : "text-pencil hover:bg-row-hover hover:text-ink"
                      }`}
                    >
                      {/* 左侧 3px 竖条，scaleY 弹性生长 */}
                      <span
                        className={`nav-indicator absolute top-1/2 left-0 h-[18px] w-[3px] -translate-y-1/2 rounded-r-[2px] bg-pen ${
                          active ? "scale-y-100" : "scale-y-0"
                        }`}
                        aria-hidden="true"
                      />
                      <Icon
                        icon={item.icon}
                        size="md"
                        className="transition-transform duration-(--dur-fast) ease-(--ease-spring) group-hover:translate-x-[2px]"
                      />
                      {item.label}
                    </Link>
                  );
                })}
              </div>
            </div>
          ))}
        </nav>

        <div className="absolute inset-x-0 bottom-6 px-6">
          <div className="mb-2 truncate text-[12px] text-pencil">{user?.email ?? ""}</div>
          <button
            type="button"
            onClick={() => logout.mutate()}
            disabled={logout.isPending}
            className="pressable flex h-8 w-full items-center gap-1.5 rounded-btn px-2 text-[13px] text-pencil hover:text-ink disabled:opacity-45"
          >
            <Icon icon={LogOut} size="sm" />
            退出登录
          </button>
        </div>
      </aside>

      <div className="min-w-0 flex-1">
        {/* 移动端管理端不保留固定侧栏，改为可横向滚动的顶部导航 */}
        <header className="sticky top-0 z-20 border-b border-line bg-surface/95 px-4 py-3 backdrop-blur-md md:hidden">
          <div className="mb-2 flex items-center justify-between">
            <span className="text-[16px] font-bold text-ink">学委 · 管理端</span>
            <button
              type="button"
              onClick={() => logout.mutate()}
              className="text-[12px] text-pencil hover:text-ink"
            >
              退出
            </button>
          </div>
          <nav className="-mx-1 flex gap-1 overflow-x-auto pb-1" aria-label="移动端管理导航">
            {NAV_GROUPS.flatMap((group) => group.items).map((item) => {
              const active = item.to === "/" ? pathname === "/" : pathname.startsWith(item.to);
              return (
                <Link
                  key={item.to}
                  to={item.to}
                  className={`shrink-0 rounded-btn px-2.5 py-1.5 text-[12px] ${
                    active ? "bg-pen-soft font-semibold text-pen" : "text-pencil"
                  }`}
                >
                  {item.label}
                </Link>
              );
            })}
          </nav>
        </header>

        <main
          id="admin-main-content"
          tabIndex={-1}
          className="min-w-0 px-5 py-7 pb-16 outline-none sm:px-8 md:overflow-y-auto md:px-10 md:py-9 md:pb-15"
        >
          <PageTransition routeKey={pathname}>
            <Outlet />
          </PageTransition>
        </main>
      </div>
    </div>
  );
}
