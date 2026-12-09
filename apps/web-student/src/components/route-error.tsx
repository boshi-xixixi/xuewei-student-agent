import { PageState } from "./page-state";

/**
 * 路由级错误兜底。
 * 懒加载 chunk 因发布旧缓存加载失败时提示刷新而不是整页空白；
 * 其他渲染异常也只显示通用提示，不把状态码或堆栈暴露给学生。
 */
export function RouteError({ error, reset }: { error: unknown; reset: () => void }) {
  return (
    <PageState
      kind="error"
      onRetry={reset}
      onReload={() => window.location.reload()}
      diagnostic={error}
    />
  );
}
