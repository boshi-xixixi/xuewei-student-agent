import { type QueryClient, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, request, type Schemas, tokenStore } from "@xuewei/api-client";

/** 当前用户查询 key，登出时据此清理缓存 */
export const ME_QUERY_KEY = ["users", "me"] as const;

/** 公开注册状态查询 key；登录页与注册页共享同一份结果 */
export const REGISTRATION_STATUS_QUERY_KEY = ["auth", "registration-status"] as const;

/**
 * 保存登录或注册成功后的会话。
 * 令牌写入本地存储，用户写入 React Query，随后由路由和 ConsentGate 接续处理。
 */
function saveAuthPair(queryClient: QueryClient, pair: Schemas["TokenPair"]): void {
  tokenStore.set({
    accessToken: pair.access_token,
    refreshToken: pair.refresh_token,
    accessExpiresAt: pair.access_expires_at,
  });
  queryClient.setQueryData(ME_QUERY_KEY, pair.user);
}

/**
 * 当前用户。登录后由 login 的 onSuccess 写入缓存，后续走常规查询。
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

/** 验证码登录载荷 */
export interface LoginWithCodePayload {
  email: string;
  code: string;
}

/** 注册表单载荷；昵称由页面校验后传入，空昵称不提交 */
export interface RegisterPayload {
  email: string;
  password: string;
  displayName?: string;
}

/**
 * 查询是否开放自助注册。
 * 这是公开接口，失败时由页面按“尚未确认开放”处理，绝不默认开放表单。
 */
export function useRegistrationStatus() {
  return useQuery({
    queryKey: REGISTRATION_STATUS_QUERY_KEY,
    queryFn: () => request("get", "/api/v1/auth/registration-status"),
    staleTime: 30_000,
  });
}

/**
 * 邮箱密码登录。成功后保存双令牌并把用户写进缓存。
 */
export function useLogin() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (payload: LoginPayload) =>
      request("post", "/api/v1/auth/login", {
        body: { email: payload.email, password: payload.password, platform: "web-student" },
      }),
    onSuccess: (pair) => saveAuthPair(queryClient, pair),
  });
}

/** 发送登录验证码；是否真正发信必须以响应的 sent 为准。 */
export function useSendEmailCode() {
  return useMutation({
    mutationFn: (email: string) =>
      request("post", "/api/v1/auth/email-code", {
        body: { email, platform: "web-student" },
      }),
  });
}

/** 邮箱验证码登录；成功后与密码登录共用同一份会话保存逻辑。 */
export function useLoginWithCode() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (payload: LoginWithCodePayload) =>
      request("post", "/api/v1/auth/login-with-code", {
        body: {
          email: payload.email,
          code: payload.code,
          platform: "web-student",
        },
      }),
    onSuccess: (pair) => saveAuthPair(queryClient, pair),
  });
}

/**
 * 自助注册。成功响应与登录一致，直接建立会话，不需要邮箱验证码。
 */
export function useRegister() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (payload: RegisterPayload) =>
      request("post", "/api/v1/auth/register", {
        body: {
          email: payload.email,
          password: payload.password,
          display_name: payload.displayName || null,
          platform: "web-student",
        },
      }),
    onSuccess: (pair) => saveAuthPair(queryClient, pair),
    onError: (error) => {
      // 注册期间开关关闭时同步公开状态缓存，登录页不再保留“开放注册”的旧文案。
      if (error instanceof ApiError && error.code === "REGISTRATION_DISABLED") {
        queryClient.setQueryData(REGISTRATION_STATUS_QUERY_KEY, {
          enabled: false,
          mode: "invite_only",
        } satisfies Schemas["RegistrationStatusOut"]);
      }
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
