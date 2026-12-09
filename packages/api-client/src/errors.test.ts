import { describe, expect, it } from "vitest";
import { ApiError, parseApiError } from "./errors";

/**
 * 错误体解析的单元测试。
 * 覆盖后端统一错误结构、字段缺失时的兜底、以及两个派生判断。
 */
describe("parseApiError", () => {
  it("解析后端统一错误体", () => {
    const error = parseApiError(401, {
      error: {
        code: "TOKEN_EXPIRED",
        message: "登录已过期，请重新登录",
        request_id: "abc123",
      },
    });

    expect(error).toBeInstanceOf(ApiError);
    expect(error.code).toBe("TOKEN_EXPIRED");
    expect(error.message).toBe("登录已过期，请重新登录");
    expect(error.status).toBe(401);
    expect(error.requestId).toBe("abc123");
  });

  it("保留 422 的字段校验明细", () => {
    const details = [{ field: "email", reason: "格式不正确" }];
    const error = parseApiError(422, {
      error: { code: "VALIDATION_ERROR", message: "参数校验失败", details },
    });

    expect(error.details).toEqual(details);
  });

  it("错误体不是预期结构时退化为通用 HTTP 错误", () => {
    // 网关返回 HTML 或空响应体时不能抛未捕获异常
    const error = parseApiError(502, "<html>Bad Gateway</html>");

    expect(error.code).toBe("HTTP_502");
    expect(error.message).toBe("服务暂时没有响应，请稍后重试");
    expect(error.status).toBe(502);
  });

  it("后端返回英文技术文案时，对学生展示中文兜底", () => {
    const error = parseApiError(404, {
      error: { code: "NOT_FOUND", message: "Not Found", request_id: "req-1" },
    });

    expect(error.message).toBe("内容可能已被删除、移动，或当前账号没有查看权限");
    expect(error.status).toBe(404);
    expect(error.requestId).toBe("req-1");
  });

  it("错误体为 null 时不抛异常", () => {
    const error = parseApiError(500, null);

    expect(error.code).toBe("HTTP_500");
    expect(error.requestId).toBeUndefined();
  });

  it("isUnauthorized 只在 401 为真", () => {
    expect(parseApiError(401, null).isUnauthorized).toBe(true);
    expect(parseApiError(403, null).isUnauthorized).toBe(false);
  });

  it("isUpstreamUnavailable 在 502 与 503 为真", () => {
    expect(parseApiError(502, null).isUpstreamUnavailable).toBe(true);
    expect(parseApiError(503, null).isUpstreamUnavailable).toBe(true);
    expect(parseApiError(500, null).isUpstreamUnavailable).toBe(false);
  });
});
