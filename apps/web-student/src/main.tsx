import { RouterProvider } from "@tanstack/react-router";
import { tokenStore } from "@xuewei/api-client";
import { initTheme } from "@xuewei/ui/lib/theme";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "./lib/api";
import { installGlobalErrorReporting } from "./lib/ops";
import { router } from "./router";
import "./styles.css";

const root = document.getElementById("root");
if (!root) throw new Error("找不到 #root 挂载节点");

// 在首屏渲染前应用主题，避免深色用户先看到一瞬纸白。
initTheme();
installGlobalErrorReporting();

/**
 * 刷新失败、账号被禁用等情况下请求层会清空令牌。
 * 这里监听令牌变化：已在应用内却变成未登录时，立刻回登录页，
 * 避免页面一直显示「加载失败 / 登录状态已失效」而没有出口。
 */
tokenStore.subscribe(() => {
  const path = window.location.pathname;
  const isPublicPage = path === "/" || path === "/login" || path === "/register";
  if (!tokenStore.isAuthenticated && !isPublicPage) {
    void router.navigate({ to: "/login" });
  }
});

createRoot(root).render(
  <StrictMode>
    <RouterProvider router={router} />
  </StrictMode>,
);
