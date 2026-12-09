import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request, type Schemas, tokenStore } from "@xuewei/api-client";

/** 当前用户查询 key，登出时据此清理缓存 */
export const ME_QUERY_KEY = ["users", "me"] as const;

/**
 * 当前用户。管理端只允许 role=admin 访问，角色判断在页面与路由层各做一次。
 */
export function useCurrentUser() {
  return useQuery({
    queryKey: ME_QUERY_KEY,
    queryFn: () => request("get", "/api/v1/users/me"),
    enabled: tokenStore.isAuthenticated,
  });
}

/** 登录表单载荷 */
export interface LoginPayload {
  email: string;
  password: string;
}

/**
 * 邮箱密码登录。成功后保存双令牌并把用户写进缓存。
 */
export function useLogin() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (payload: LoginPayload) =>
      request("post", "/api/v1/auth/login", {
        body: { email: payload.email, password: payload.password, platform: "web-admin" },
      }),
    onSuccess: (pair: Schemas["TokenPair"]) => {
      tokenStore.set({
        accessToken: pair.access_token,
        refreshToken: pair.refresh_token,
        accessExpiresAt: pair.access_expires_at,
      });
      queryClient.setQueryData(ME_QUERY_KEY, pair.user);
    },
  });
}

/**
 * 退出登录。即使服务端调用失败也要清掉本地令牌，避免卡在已登录状态。
 */
export function useLogout() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async () => {
      const tokens = tokenStore.get();
      if (!tokens) return;
      await request("post", "/api/v1/auth/logout", {
        body: { refresh_token: tokens.refreshToken },
      });
    },
    onSettled: () => {
      tokenStore.clear();
      queryClient.clear();
    },
  });
}
