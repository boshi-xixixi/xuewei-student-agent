import {
  createRootRoute,
  createRoute,
  createRouter,
  lazyRouteComponent,
  Outlet,
  redirect,
} from "@tanstack/react-router";
import { tokenStore } from "@xuewei/api-client";
import { RouteEffects } from "./components/route-effects";
import { validateCourseSearch } from "./lib/course-tabs";

/**
 * 根布局：只负责标题、回顶与子路由。
 * 介绍页不挂载数据层；公开页与工作台分别在各自布局内按需挂载。
 */
function RootLayout() {
  return (
    <>
      <RouteEffects />
      <Outlet />
    </>
  );
}

/**
 * 根路由：只渲染子路由。
 */
const rootRoute = createRootRoute({
  component: RootLayout,
  notFoundComponent: lazyRouteComponent(() => import("./pages/not-found"), "NotFoundPage"),
  errorComponent: lazyRouteComponent(() => import("./components/route-error"), "RouteError"),
});

/** 登录、注册、找回密码与协议页共用的轻量布局 */
const publicRoute = createRoute({
  getParentRoute: () => rootRoute,
  id: "public",
  component: lazyRouteComponent(() => import("./components/public-layout"), "PublicLayout"),
});

/**
 * 公开产品介绍页：未登录可访问，是站点首页。
 */
const landingRoute = createRoute({
  getParentRoute: () => rootRoute,
  path: "/",
  component: lazyRouteComponent(() => import("./pages/landing"), "LandingPage"),
});

/**
 * 登录页，公开可访问。已登录用户直接进今日流，不重复登录。
 */
const loginRoute = createRoute({
  getParentRoute: () => publicRoute,
  path: "/login",
  beforeLoad: () => {
    if (tokenStore.isAuthenticated) {
      throw redirect({ to: "/today" });
    }
  },
  component: lazyRouteComponent(() => import("./pages/login"), "LoginPage"),
});

/**
 * 自助注册页，公开可访问。已登录用户不重复注册，直接进入今日流。
 */
const registerRoute = createRoute({
  getParentRoute: () => publicRoute,
  path: "/register",
  beforeLoad: () => {
    if (tokenStore.isAuthenticated) {
      throw redirect({ to: "/today" });
    }
  },
  component: lazyRouteComponent(() => import("./pages/register"), "RegisterPage"),
});

/** 公开协议页：未登录用户也能从登录页查看完整文本。 */
const termsRoute = createRoute({
  getParentRoute: () => publicRoute,
  path: "/legal/terms",
  component: lazyRouteComponent(() => import("./pages/legal"), "TermsLegalPage"),
});

const privacyRoute = createRoute({
  getParentRoute: () => publicRoute,
  path: "/legal/privacy",
  component: lazyRouteComponent(() => import("./pages/legal"), "PrivacyLegalPage"),
});

/**
 * 忘记密码页，公开可访问。已登录用户不需要找回密码，直接进入今日流。
 */
const forgotPasswordRoute = createRoute({
  getParentRoute: () => publicRoute,
  path: "/forgot-password",
  beforeLoad: () => {
    if (tokenStore.isAuthenticated) {
      throw redirect({ to: "/today" });
    }
  },
  component: lazyRouteComponent(() => import("./pages/forgot-password"), "ForgotPasswordPage"),
});

/**
 * 需要登录的应用外壳。beforeLoad 里做鉴权，未登录直接跳登录页。
 */
const appRoute = createRoute({
  getParentRoute: () => rootRoute,
  id: "app",
  component: lazyRouteComponent(() => import("./components/app-layout"), "AppLayout"),
  beforeLoad: () => {
    if (!tokenStore.isAuthenticated) {
      throw redirect({ to: "/login" });
    }
  },
});

/**
 * 业务页全部按路由懒加载：首屏只下载当前页需要的代码。
 */
const todayRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/today",
  component: lazyRouteComponent(() => import("./pages/today"), "TodayPage"),
});

const assistantRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/assistant",
  validateSearch: (search: Record<string, unknown>) => ({
    q: typeof search.q === "string" && search.q.length <= 500 ? search.q : undefined,
    courseId:
      typeof search.courseId === "string" && search.courseId.length <= 36
        ? search.courseId
        : undefined,
  }),
  component: lazyRouteComponent(() => import("./pages/assistant"), "AssistantPage"),
});

const coursesRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/courses",
  component: lazyRouteComponent(() => import("./pages/courses"), "CoursesPage"),
});

const courseDetailRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/courses/$courseId",
  validateSearch: validateCourseSearch,
  component: lazyRouteComponent(() => import("./pages/course-detail"), "CourseDetailPage"),
});

const todosRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/todos",
  validateSearch: (search: Record<string, unknown>) => ({
    ddl: typeof search.ddl === "string" && search.ddl.length <= 36 ? search.ddl : undefined,
    notification:
      typeof search.notification === "string" && search.notification.length <= 36
        ? search.notification
        : undefined,
  }),
  component: lazyRouteComponent(() => import("./pages/todos"), "TodosPage"),
});

const todoDetailRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/todos/$ddlId",
  component: lazyRouteComponent(() => import("./pages/todo-detail"), "TodoDetailPage"),
});

const academicsRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/academics",
  component: lazyRouteComponent(() => import("./pages/academics"), "AcademicsPage"),
});

const tonightRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/tonight",
  component: lazyRouteComponent(() => import("./pages/tonight"), "TonightPage"),
});

const fileToolsRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/file-tools",
  component: lazyRouteComponent(() => import("./pages/file-tools"), "FileToolsPage"),
});

const questionsRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/questions",
  component: lazyRouteComponent(() => import("./pages/questions"), "QuestionsPage"),
});

const reviewRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/review",
  component: lazyRouteComponent(() => import("./pages/review"), "ReviewPage"),
});

const focusRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/focus",
  validateSearch: (search: Record<string, unknown>) => ({
    ddl: typeof search.ddl === "string" && search.ddl.length <= 36 ? search.ddl : undefined,
    subtask:
      typeof search.subtask === "string" && search.subtask.length <= 36
        ? search.subtask
        : undefined,
    planItem:
      typeof search.planItem === "string" && search.planItem.length <= 36
        ? search.planItem
        : undefined,
  }),
  component: lazyRouteComponent(() => import("./pages/focus"), "FocusPage"),
});

const meRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/me",
  component: lazyRouteComponent(() => import("./pages/me"), "MePage"),
});

const timetableRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/timetable",
  component: lazyRouteComponent(() => import("./pages/timetable"), "TimetablePage"),
});

const timetableImportRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/timetable/import",
  component: lazyRouteComponent(() => import("./pages/timetable-import"), "TimetableImportPage"),
});

const minutesRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/minutes",
  component: lazyRouteComponent(() => import("./pages/minutes"), "MinutesPage"),
});

const minuteDetailRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/minutes/$recordingId",
  component: lazyRouteComponent(() => import("./pages/minute-detail"), "MinuteDetailPage"),
});

const noticesRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/notices",
  component: lazyRouteComponent(() => import("./pages/notices"), "NoticesPage"),
});

const noticeDetailRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/notices/$noticeId",
  component: lazyRouteComponent(() => import("./pages/notice-detail"), "NoticeDetailPage"),
});

const settingsRoute = createRoute({
  getParentRoute: () => appRoute,
  path: "/settings",
  validateSearch: (search: Record<string, unknown>) => ({
    tab:
      search.tab === "account" ||
      search.tab === "notifications" ||
      search.tab === "data" ||
      search.tab === "support"
        ? search.tab
        : undefined,
  }),
  component: lazyRouteComponent(() => import("./pages/settings"), "SettingsPage"),
});

const routeTree = rootRoute.addChildren([
  landingRoute,
  publicRoute.addChildren([
    loginRoute,
    registerRoute,
    termsRoute,
    privacyRoute,
    forgotPasswordRoute,
  ]),
  appRoute.addChildren([
    todayRoute,
    assistantRoute,
    coursesRoute,
    courseDetailRoute,
    todosRoute,
    todoDetailRoute,
    academicsRoute,
    tonightRoute,
    focusRoute,
    reviewRoute,
    questionsRoute,
    fileToolsRoute,
    meRoute,
    timetableRoute,
    timetableImportRoute,
    minutesRoute,
    minuteDetailRoute,
    noticesRoute,
    noticeDetailRoute,
    settingsRoute,
  ]),
]);

/**
 * 学生端路由器实例。
 */
export const router = createRouter({
  routeTree,
  defaultPreload: "intent",
});

declare module "@tanstack/react-router" {
  interface Register {
    router: typeof router;
  }
}
