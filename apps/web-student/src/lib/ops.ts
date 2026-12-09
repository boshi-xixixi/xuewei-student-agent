import { ApiError, request } from "@xuewei/api-client";
import { useEffect } from "react";

/** 前端错误只上报稳定元数据，不收集堆栈、请求参数或用户输入。 */
export function reportWebError(error: unknown, fallbackCode = "WEB_RUNTIME_ERROR"): void {
  const isApi = error instanceof ApiError;
  const message = isApi
    ? error.message
    : error instanceof Error
      ? error.message.slice(0, 500)
      : "页面发生未知错误";
  void request("post", "/api/v1/ops/client-errors", {
    body: {
      message,
      path: `${window.location.pathname}${window.location.search}`.slice(0, 300),
      code: isApi ? error.code : fallbackCode,
      status_code: isApi && error.status >= 400 && error.status <= 599 ? error.status : 500,
      request_id: isApi ? error.requestId : undefined,
      platform: "web-student",
    },
  }).catch(() => undefined);
}

/** 监听未捕获异常与 Promise rejection；不阻止浏览器默认行为。 */
export function installGlobalErrorReporting(): () => void {
  /** 运行时错误上报。 */
  function onError(event: ErrorEvent) {
    reportWebError(event.error ?? event.message, "WEB_UNCAUGHT_ERROR");
  }
  /** 未处理 Promise 错误上报。 */
  function onRejection(event: PromiseRejectionEvent) {
    reportWebError(event.reason, "WEB_UNHANDLED_REJECTION");
  }
  window.addEventListener("error", onError);
  window.addEventListener("unhandledrejection", onRejection);
  return () => {
    window.removeEventListener("error", onError);
    window.removeEventListener("unhandledrejection", onRejection);
  };
}

/** 维护状态轮询；503 由请求层通过自定义事件即时通知。 */
export function useMaintenanceStatus(enabled: boolean, onMaintenance: (message: string) => void) {
  useEffect(() => {
    if (!enabled) return;
    let disposed = false;
    /** 读取公开维护状态，失败时不改变当前页面。 */
    async function check() {
      try {
        const status = await request("get", "/api/v1/ops/maintenance");
        if (!disposed && status.enabled) onMaintenance(status.message);
      } catch {
        // 网络故障交给原有页面错误态，不把它误判为维护模式。
      }
    }
    void check();
    const timer = window.setInterval(check, 15_000);
    /** 接收 API 客户端识别到的维护错误。 */
    function onMaintenanceEvent(event: Event) {
      const detail = (event as CustomEvent<{ message?: string }>).detail;
      if (!disposed) onMaintenance(detail?.message ?? "学委正在维护，请稍后再试。");
    }
    window.addEventListener("xuewei:maintenance", onMaintenanceEvent);
    return () => {
      disposed = true;
      window.clearInterval(timer);
      window.removeEventListener("xuewei:maintenance", onMaintenanceEvent);
    };
  }, [enabled, onMaintenance]);
}
