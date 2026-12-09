import { useRouterState } from "@tanstack/react-router";
import { useEffect, useRef } from "react";

/** 路径到浏览器标题的映射；未登记的业务页使用默认标题 */
const PAGE_TITLES: Record<string, string> = {
  "/": "学委 · 作业我记着，你只管学",
  "/login": "登录 · 学委",
  "/forgot-password": "找回密码 · 学委",
  "/today": "今日 · 学委",
  "/assistant": "问学委 · 学委",
  "/courses": "课程 · 学委",
  "/academics": "学业 · 学委",
  "/tonight": "今晚计划 · 学委",
  "/focus": "专注 · 学委",
  "/review": "复习卡 · 学委",
  "/questions": "错题与好题 · 学委",
  "/file-tools": "文件工具 · 学委",
  "/todos": "待办 · 学委",
  "/me": "我的 · 学委",
  "/notices": "通知 · 学委",
  "/timetable": "课表 · 学委",
  "/timetable/import": "导入课表 · 学委",
  "/minutes": "纪要 · 学委",
  "/settings": "设置 · 学委",
};

/**
 * 路由副作用：更新页面标题，并在路径变化时回到顶部。
 * 只监听 pathname，避免查询参数变化或组件重渲染把用户正在阅读的位置拉回顶部。
 */
export function RouteEffects() {
  const pathname = useRouterState({ select: (state) => state.location.pathname });
  const previousPath = useRef(pathname);

  useEffect(() => {
    document.title =
      PAGE_TITLES[pathname] ??
      (pathname.startsWith("/minutes/")
        ? "课堂纪要 · 学委"
        : pathname.startsWith("/courses/")
          ? "课程详情 · 学委"
          : pathname.startsWith("/notices/")
            ? "通知核对 · 学委"
            : pathname.startsWith("/todos/")
              ? "待办详情 · 学委"
              : "页面未找到 · 学委");
    const isNewPath = previousPath.current !== pathname;
    if (isNewPath) {
      // 新页面直接到顶部并把焦点交给主内容；查询参数变化不打断当前阅读。
      window.scrollTo({ top: 0, behavior: "auto" });
      document.getElementById("main-content")?.focus({ preventScroll: true });
    }
    previousPath.current = pathname;
  }, [pathname]);

  return null;
}
