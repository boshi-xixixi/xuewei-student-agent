import {
  createRootRoute,
  createRoute,
  createRouter,
  lazyRouteComponent,
  Outlet,
  redirect,
} from "@tanstack/react-router";
import { request, tokenStore } from "@xuewei/api-client";
import { AdminLayout } from "./components/admin-layout";
import { ME_QUERY_KEY } from "./lib/auth";
import { queryClient } from "./lib/query";

/** 开发环境下显示具体错误，生产环境只展示通用提示 */
function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : "未知路由错误";
}

/**
 * 根路由：只渲染子路由。
 */
const rootRoute = createRootRoute({
  component: () => <Outlet />,
  notFoundComponent: lazyRouteComponent(() => import("./pages/not-found"), "NotFoundPage"),
  errorComponent: ({ error, reset }) => (
    <div className="flex min-h-screen items-center justify-center bg-paper px-6">
      <div className="w-full max-w-md rounded-card border border-line bg-surface p-8 text-center">
        <h1 className="text-[20px] font-bold text-ink">管理页面加载失败</h1>
        <p className="mt-2 text-[13px] leading-[1.7] text-pencil">
          网络波动或新版本资源尚未加载完成。请重试，或刷新页面。
        </p>
        {import.meta.env.DEV ? (
          <p className="mt-3 break-words text-[11px] text-redpen">{errorMessage(error)}</p>
        ) : null}
        <div className="mt-5 flex justify-center gap-2">
          <button
            type="button"
            onClick={reset}
            className="h-9 rounded-btn bg-pen px-4 text-[13px] font-semibold text-on-pen"
          >
            重试
          </button>
          <button
            type="button"
            onClick={() => window.location.reload()}
            className="h-9 rounded-btn border border-line-strong px-4 text-[13px] text-ink"
          >
            刷新页面
          </button>
        </div>
      </div>
    </div>
  ),
});

/**
 * 登录页，公开可访问。
 */
const loginRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "/login",
  component: lazyRouteComponent(() => import("./pages/login"), "LoginPage"),
});

/**
 * 需要登录的管理端外壳。
 * beforeLoad 里同时校验登录态与角色：非管理员在渲染任何管理界面之前就被挡掉，
 * 不能只靠登录页拦截——学生账号的 token 可以直接复用或改 URL 绕过登录页。
 */
const adminRoute = createRoute({
  getParentRoute: () => rootRoute,
  id: "admin",
  component: AdminLayout,
  beforeLoad: async () => {
    if (!tokenStore.isAuthenticated) {
      throw redirect({ to: "/login" });
    }

    const user = await queryClient
      .ensureQueryData({
        queryKey: ME_QUERY_KEY,
        queryFn: () => request("get", "/api/v1/users/me"),
      })
      .catch(() => null);

    // 令牌失效、账号被禁用、或根本不是管理员：统一清令牌回登录页
    if (user?.role !== "admin") {
      tokenStore.clear();
      throw redirect({ to: "/login" });
    }
  },
});

/**
 * 业务页全部按路由懒加载：登录页不加载 ECharts 与表格代码。
 */
const overviewRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/",
  component: lazyRouteComponent(() => import("./pages/overview"), "OverviewPage"),
});

const usersRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/users",
  component: lazyRouteComponent(() => import("./pages/users"), "UsersPage"),
});

const usageRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/usage",
  component: lazyRouteComponent(() => import("./pages/usage"), "UsagePage"),
});

const feedbackRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/feedback",
  component: lazyRouteComponent(() => import("./pages/feedback"), "FeedbackPage"),
});

const experimentsRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/experiments",
  component: lazyRouteComponent(() => import("./pages/experiments"), "ExperimentsPage"),
});

const eventsRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/events",
  component: lazyRouteComponent(() => import("./pages/events"), "EventsPage"),
});

const errorsRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/errors",
  component: lazyRouteComponent(() => import("./pages/errors"), "ErrorsPage"),
});

const flagsRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/flags",
  component: lazyRouteComponent(() => import("./pages/flags"), "FlagsPage"),
});

const auditLogsRoute = createRoute({
  getParentRoute: () => adminRoute,
  path: "/audit-logs",
  component: lazyRouteComponent(() => import("./pages/audit-logs"), "AuditLogsPage"),
});

const routeTree = rootRoute.addChildren([
  loginRoute,
  adminRoute.addChildren([
    overviewRoute,
    usersRoute,
    usageRoute,
    feedbackRoute,
    experimentsRoute,
    eventsRoute,
    errorsRoute,
    flagsRoute,
    auditLogsRoute,
  ]),
]);

/**
 * 管理端路由器实例。
 */
export const router = createRouter({
  routeTree,
  // 与 vite 的 base 保持一致，路由与资源都挂在 /admin/ 下
  basepath: "/admin",
  defaultPreload: "intent",
});

declare module "@tanstack/react-router" {
  interface Register {
    router: typeof router;
  }
}
