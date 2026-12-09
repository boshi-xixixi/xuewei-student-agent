import { QueryClient } from "@tanstack/react-query";

/**
 * 全局 QueryClient。
 * 401 / 403 不重试：令牌失效由请求层单飞刷新处理，权限问题重试没有意义。
 */
export const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 30_000,
      retry: (failureCount, error) => {
        const status = (error as { status?: number }).status;
        if (status === 401 || status === 403 || status === 404) return false;
        return failureCount < 1;
      },
      refetchOnWindowFocus: false,
    },
  },
});
