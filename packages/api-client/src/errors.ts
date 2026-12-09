/** 后端统一错误体的内部结构 */
interface ApiErrorBody {
  error?: {
    code?: string;
    message?: string;
    request_id?: string;
    details?: unknown;
  };
}

/**
 * 接口错误。code 是稳定错误码（见后端接入指南 2.4），message 可直接展示给用户。
 * 404 一律按「不存在或无权限」处理，不区分两者，避免泄露资源是否存在。
 */
export class ApiError extends Error {
  /** 稳定错误码，如 TOKEN_EXPIRED、RECORDING_QUOTA_EXCEEDED */
  readonly code: string;
  /** HTTP 状态码 */
  readonly status: number;
  /** 链路追踪 ID，反馈问题时报给后端 */
  readonly requestId?: string;
  /** 字段校验错误明细（422 时有值） */
  readonly details?: unknown;

  constructor(params: {
    code: string;
    message: string;
    status: number;
    requestId?: string;
    details?: unknown;
  }) {
    super(params.message);
    this.name = "ApiError";
    this.code = params.code;
    this.status = params.status;
    this.requestId = params.requestId;
    this.details = params.details;
  }

  /** 令牌失效或未登录，需要回登录页 */
  get isUnauthorized(): boolean {
    return this.status === 401;
  }

  /** 上游 AI / ASR / 存储不可用，应降级为手动路径，不要伪造成功 */
  get isUpstreamUnavailable(): boolean {
    return this.status === 502 || this.status === 503;
  }
}

/**
 * 把响应体解析成 ApiError。解析失败时退化为通用 HTTP 错误，保证不抛未捕获异常。
 */
export function parseApiError(status: number, body: unknown): ApiError {
  const parsed = body as ApiErrorBody | null;
  const err = parsed?.error;

  // 网关 HTML、空响应或旧后端可能没有可读 message。
  // 不把 HTTP 数字或 Bad Gateway 等英文直接交给终端用户；原始状态仍保留在 status。
  const fallbackMessage =
    status === 401 || status === 403
      ? "登录状态或访问权限已变化，请重新登录后再试"
      : status === 404
        ? "内容可能已被删除、移动，或当前账号没有查看权限"
        : status === 429
          ? "操作有些频繁，请稍等一会儿再试"
          : status >= 500
            ? "服务暂时没有响应，请稍后重试"
            : "请求没有完成，请稍后重试";
  const readableMessage =
    err?.message && /[\u4e00-\u9fff]/.test(err.message) ? err.message : fallbackMessage;

  return new ApiError({
    code: err?.code ?? `HTTP_${status}`,
    message: readableMessage,
    status,
    requestId: err?.request_id,
    details: err?.details,
  });
}
