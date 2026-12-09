import { beforeEach, describe, expect, it, vi } from "vitest";

/**
 * 令牌存储的单元测试。
 * sessionStorage 在 Node 环境不存在，先装一个最小实现再导入被测模块。
 */
const store = new Map<string, string>();
Object.defineProperty(globalThis, "window", {
  value: {
    sessionStorage: {
      getItem: (key: string) => store.get(key) ?? null,
      setItem: (key: string, value: string) => void store.set(key, value),
      removeItem: (key: string) => void store.delete(key),
    },
  },
  writable: true,
});

const { tokenStore } = await import("./tokens");

/** 测试用令牌 */
const TOKENS = {
  accessToken: "access-1",
  refreshToken: "refresh-1",
  accessExpiresAt: "2026-12-04T14:00:00Z",
};

describe("tokenStore", () => {
  beforeEach(() => {
    store.clear();
    tokenStore.clear();
  });

  it("初始状态为未登录", () => {
    expect(tokenStore.get()).toBeNull();
    expect(tokenStore.isAuthenticated).toBe(false);
  });

  it("写入后能读回，并落进 sessionStorage", () => {
    tokenStore.set(TOKENS);

    expect(tokenStore.get()).toEqual(TOKENS);
    expect(tokenStore.isAuthenticated).toBe(true);
    expect(store.get("xuewei.tokens")).toContain("access-1");
  });

  it("清除后回到未登录，并从 sessionStorage 移除", () => {
    tokenStore.set(TOKENS);
    tokenStore.clear();

    expect(tokenStore.get()).toBeNull();
    expect(store.has("xuewei.tokens")).toBe(false);
  });

  it("订阅者在写入与清除时都会收到通知", () => {
    const listener = vi.fn();
    const unsubscribe = tokenStore.subscribe(listener);

    tokenStore.set(TOKENS);
    expect(listener).toHaveBeenCalledTimes(1);

    tokenStore.clear();
    expect(listener).toHaveBeenCalledTimes(2);

    // 取消订阅后不再收到通知
    unsubscribe();
    tokenStore.set(TOKENS);
    expect(listener).toHaveBeenCalledTimes(2);
  });

  it("sessionStorage 里是坏数据时按未登录处理，不抛异常", async () => {
    store.set("xuewei.tokens", "{ 坏 JSON");
    vi.resetModules();

    const { tokenStore: fresh } = await import("./tokens");
    expect(fresh.get()).toBeNull();
  });
});
