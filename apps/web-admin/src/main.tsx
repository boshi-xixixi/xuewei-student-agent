import { QueryClientProvider } from "@tanstack/react-query";
import { RouterProvider } from "@tanstack/react-router";
import { tokenStore } from "@xuewei/api-client";
import { initTheme, MotionProvider } from "@xuewei/ui";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { Toaster } from "sonner";
import "./lib/api";
import { queryClient } from "./lib/query";
import { router } from "./router";
import "./styles.css";

const root = document.getElementById("root");
if (!root) throw new Error("找不到 #root 挂载节点");

// 与学生端共用主题偏好，管理端也支持浅/深色与跟随系统。
initTheme();

/**
 * 令牌被清空（刷新失败、账号被禁用）时回管理端登录页。
 * /admin/login 本身就是公开页，不需要重复跳转。
 */
tokenStore.subscribe(() => {
  if (!tokenStore.isAuthenticated && !window.location.pathname.endsWith("/login")) {
    void router.navigate({ to: "/login" });
  }
});

createRoot(root).render(
  <StrictMode>
    <MotionProvider>
      <QueryClientProvider client={queryClient}>
        <RouterProvider router={router} />
        <Toaster position="top-center" richColors={false} />
      </QueryClientProvider>
    </MotionProvider>
  </StrictMode>,
);
