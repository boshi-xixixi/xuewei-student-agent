/** 令牌对，与后端 TokenPair 的令牌字段对应 */
export interface TokenSet {
  accessToken: string;
  refreshToken: string;
  /** access 过期时间，ISO 8601 */
  accessExpiresAt: string;
}

const STORAGE_KEY = "xuewei.tokens";

/**
 * 令牌存储。
 * 按后端接入指南要求，refresh token 不落 localStorage（XSS 可长期窃取），
 * 这里用 sessionStorage：标签页级生命周期，关闭即清除。
 */
class TokenStore {
  private tokens: TokenSet | null = null;
  private listeners = new Set<() => void>();

  constructor() {
    this.tokens = this.read();
  }

  /** 从 sessionStorage 读取，解析失败按未登录处理 */
  private read(): TokenSet | null {
    if (typeof window === "undefined") return null;
    try {
      const raw = window.sessionStorage.getItem(STORAGE_KEY);
      return raw ? (JSON.parse(raw) as TokenSet) : null;
    } catch {
      return null;
    }
  }

  /** 当前令牌，未登录为 null */
  get(): TokenSet | null {
    return this.tokens;
  }

  /** 是否已登录 */
  get isAuthenticated(): boolean {
    return this.tokens !== null;
  }

  /** 写入令牌并通知订阅者 */
  set(tokens: TokenSet): void {
    this.tokens = tokens;
    if (typeof window !== "undefined") {
      window.sessionStorage.setItem(STORAGE_KEY, JSON.stringify(tokens));
    }
    this.emit();
  }

  /** 清除令牌并通知订阅者（登出、刷新失败、检测到 refresh 重放时调用） */
  clear(): void {
    this.tokens = null;
    if (typeof window !== "undefined") {
      window.sessionStorage.removeItem(STORAGE_KEY);
    }
    this.emit();
  }

  /** 订阅令牌变化，返回取消订阅函数 */
  subscribe(listener: () => void): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  private emit(): void {
    for (const listener of this.listeners) listener();
  }
}

export const tokenStore = new TokenStore();
