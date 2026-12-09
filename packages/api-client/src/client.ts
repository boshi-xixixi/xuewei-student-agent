import { ApiError, parseApiError } from "./errors";
import type { paths } from "./schema";
import { tokenStore } from "./tokens";
import type { HttpMethod, RequestArgs, RequestConfig, ResponseOf, Schemas } from "./types";

/** 客户端配置 */
export interface ApiClientOptions {
  /** API 源，例如 https://your-domain.example；契约路径已含 /api/v1 或 /api/admin 前缀 */
  baseUrl: string;
  /** 平台标识，随登录请求上报，便于后端区分端 */
  platform: string;
  /** access 过期前多少秒提前刷新，默认 60 */
  refreshSkewSec?: number;
}

let options: ApiClientOptions = {
  baseUrl: "",
  platform: "web",
  refreshSkewSec: 60,
};

/**
 * 初始化客户端。必须在发第一个请求前调用。
 */
export function configureApi(next: ApiClientOptions): void {
  options = next;
}

/** 当前配置，供调试与健康检查使用 */
export function getApiOptions(): Readonly<ApiClientOptions> {
  return options;
}

/** 单飞刷新：并发请求遇到 401 时合并为同一个 Promise，避免同时刷新导致 refresh 重放误判 */
let refreshPromise: Promise<void> | null = null;

/** 把路径模板里的 {name} 替换成实际值，并做 URL 编码 */
function buildPath(template: string, params?: Record<string, string | number>): string {
  if (!params) return template;
  return template.replace(/\{(\w+)\}/g, (_, key: string) => {
    const value = params[key];
    if (value === undefined) {
      throw new Error(`缺少路径参数：${key}`);
    }
    return encodeURIComponent(String(value));
  });
}

/** 把查询参数对象序列化成 query string，跳过 undefined 与 null */
function buildQuery(query?: Record<string, unknown>): string {
  if (!query) return "";
  const search = new URLSearchParams();
  for (const [key, value] of Object.entries(query)) {
    if (value === undefined || value === null || value === "") continue;
    search.append(key, String(value));
  }
  const qs = search.toString();
  return qs ? `?${qs}` : "";
}

/** access 是否即将过期 */
function isAccessExpiring(): boolean {
  const tokens = tokenStore.get();
  if (!tokens) return false;
  const expiresAt = Date.parse(tokens.accessExpiresAt);
  if (Number.isNaN(expiresAt)) return true;
  return expiresAt - Date.now() <= (options.refreshSkewSec ?? 60) * 1000;
}

/**
 * 刷新令牌。成功后写入新令牌；失败或检测到 refresh 重放时清空本地令牌并抛错，
 * 调用方据此回登录页。
 */
async function refreshTokens(): Promise<void> {
  const tokens = tokenStore.get();
  if (!tokens) throw new ApiError({ code: "NO_TOKEN", message: "未登录", status: 401 });

  const response = await fetch(`${options.baseUrl}/api/v1/auth/refresh`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ refresh_token: tokens.refreshToken }),
  });

  if (!response.ok) {
    tokenStore.clear();
    throw parseApiError(response.status, await response.json().catch(() => null));
  }

  const pair = (await response.json()) as Schemas["TokenPair"];
  tokenStore.set({
    accessToken: pair.access_token,
    refreshToken: pair.refresh_token,
    accessExpiresAt: pair.access_expires_at,
  });
}

/** 需要刷新时返回同一个 Promise，已在刷新中则复用 */
function ensureFreshToken(): Promise<void> {
  if (!refreshPromise) {
    refreshPromise = refreshTokens().finally(() => {
      refreshPromise = null;
    });
  }
  return refreshPromise;
}

/**
 * 把浏览器网络异常转成可读的中文提示。
 * AbortError 是主动取消（如卸载或搜索防抖），保留原类型由调用方忽略。
 */
function normalizeNetworkError(error: unknown): unknown {
  if (
    typeof DOMException !== "undefined" &&
    error instanceof DOMException &&
    error.name === "AbortError"
  ) {
    return error;
  }
  if (error instanceof TypeError) {
    return new ApiError({
      code: "NETWORK_ERROR",
      message: "网络连接不稳定，请检查网络后重试",
      status: 0,
    });
  }
  return error;
}

/** 发起一次带鉴权的请求；401 时单飞刷新一次并重试 */
async function send<P extends keyof paths, M extends HttpMethod>(
  method: M,
  path: P,
  config: RequestConfig<P, M> | undefined,
  retried: boolean,
): Promise<ResponseOf<P, M>> {
  const tokens = tokenStore.get();

  // access 快过期时提前刷新，而不是等 401
  if (tokens && !retried && isAccessExpiring()) {
    await ensureFreshToken();
  }

  const headers: Record<string, string> = {};
  const current = tokenStore.get();
  if (current) headers.Authorization = `Bearer ${current.accessToken}`;
  if (config?.body !== undefined) headers["Content-Type"] = "application/json";

  const url =
    options.baseUrl +
    buildPath(path as string, config?.path as Record<string, string | number> | undefined) +
    buildQuery(config?.query as Record<string, unknown> | undefined);

  const response = await fetch(url, {
    method: method.toUpperCase(),
    headers,
    body: config?.body !== undefined ? JSON.stringify(config.body) : undefined,
    signal: config?.signal,
  }).catch((error: unknown) => {
    throw normalizeNetworkError(error);
  });

  if (response.status === 204) {
    return undefined as ResponseOf<P, M>;
  }

  const payload = await response.json().catch(() => null);

  if (!response.ok) {
    // 401 且还有 refresh token：刷新一次再重试；仍失败则清空令牌回登录页
    if (response.status === 401 && tokenStore.get() && !retried) {
      await ensureFreshToken();
      return send(method, path, config, true);
    }
    const apiError = parseApiError(response.status, payload);
    if (
      response.status === 503 &&
      apiError.code === "MAINTENANCE_MODE" &&
      options.platform === "web-student" &&
      typeof window !== "undefined"
    ) {
      window.dispatchEvent(
        new CustomEvent("xuewei:maintenance", { detail: { message: apiError.message } }),
      );
    }
    throw apiError;
  }

  return payload as ResponseOf<P, M>;
}

/**
 * 类型安全的请求入口。路径、方法、参数、请求体、响应体全部由 OpenAPI 契约推导，
 * 契约里不存在的接口或字段在编译期就会报错。
 *
 * @example
 * const today = await request("get", "/api/v1/today");
 * const ddl = await request("post", "/api/v1/ddls", { body: { title: "交作业" } });
 */
export function request<P extends keyof paths, M extends HttpMethod>(
  method: M,
  path: P,
  ...args: RequestArgs<P, M>
): Promise<ResponseOf<P, M>> {
  return send(method, path, args[0], false);
}

/** 上传 multipart 表单（音频、课表图片、通知截图）。不要手动设置 Content-Type，交给浏览器带 boundary */
export async function upload<T>(
  path: string,
  form: FormData,
  pathParams?: Record<string, string | number>,
): Promise<T> {
  const tokens = tokenStore.get();
  const headers: Record<string, string> = {};
  if (tokens) headers.Authorization = `Bearer ${tokens.accessToken}`;

  const response = await fetch(options.baseUrl + buildPath(path, pathParams), {
    method: "POST",
    headers,
    body: form,
  }).catch((error: unknown) => {
    throw normalizeNetworkError(error);
  });

  const payload = await response.json().catch(() => null);
  if (!response.ok) throw parseApiError(response.status, payload);
  return payload as T;
}
