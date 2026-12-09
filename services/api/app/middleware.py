"""HTTP 中间件：请求 ID、访问日志、维护拦截与基础限流。"""

import time
import uuid

import structlog
from fastapi import Request
from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

from app.core.config import settings
from app.core.database import SessionFactory
from app.modules.ops.service import get_maintenance, record_error

logger = structlog.get_logger("xuewei.http")

# 管理员、健康检查、公开协议与认证刷新/退出必须在维护期间可用。
_MAINTENANCE_EXEMPT_PREFIXES = (
    "/api/admin",
    "/api/v1/ops/",
    "/healthz",
    "/readyz",
    "/docs",
    "/openapi.json",
)
_MAINTENANCE_EXEMPT_PATHS = {
    "/api/v1/auth/login",
    "/api/v1/auth/login-with-code",
    "/api/v1/auth/refresh",
    "/api/v1/auth/logout",
    "/api/v1/auth/registration-status",
    "/api/v1/users/me",
    "/api/v1/rules",
}


def _maintenance_exempt(path: str, method: str = "GET") -> bool:
    """判断路径和方法是否属于运维、管理员或恢复登录所必需的入口。"""
    if path.startswith(_MAINTENANCE_EXEMPT_PREFIXES):
        return True
    if path == "/api/v1/users/me":
        # 只允许读取当前身份用于恢复登录态，资料修改仍属于学生写操作。
        return method == "GET"
    return path in _MAINTENANCE_EXEMPT_PATHS


class RequestContextMiddleware(BaseHTTPMiddleware):
    """为每个请求注入 request_id，并记录状态码与耗时，不记录请求体和令牌。"""

    async def dispatch(self, request: Request, call_next):
        """处理请求并返回响应；异常也会记录，由统一异常处理器生成错误体。"""
        request_id = request.headers.get("X-Request-ID") or uuid.uuid4().hex
        request.state.request_id = request_id
        started = time.perf_counter()
        if request.url.path.startswith("/api/v1/") and not _maintenance_exempt(
            request.url.path, request.method
        ):
            try:
                async with SessionFactory() as db:
                    enabled, message = await get_maintenance(db, use_cache=True)
            except Exception:
                # 数据库故障不能让所有请求在中间件里再次失败，交给原有健康检查和异常处理。
                enabled, message = False, ""
            if enabled:
                response = JSONResponse(
                    status_code=503,
                    content={
                        "error": {
                            "code": "MAINTENANCE_MODE",
                            "message": message,
                            "request_id": request_id,
                        }
                    },
                )
                response.headers["Retry-After"] = "300"
                return response

        try:
            response = await call_next(request)
        except Exception as exc:
            logger.exception(
                "request_failed",
                request_id=request_id,
                method=request.method,
                path=request.url.path,
            )
            try:
                async with SessionFactory() as db:
                    await record_error(
                        db,
                        source="server",
                        path=request.url.path,
                        method=request.method,
                        # 不保存 str(exc)：数据库异常可能携带 SQL 参数或用户内容。
                        message=f"未处理服务端异常：{type(exc).__name__}",
                        error_type=type(exc).__name__,
                        request_id=request_id,
                    )
            except Exception:
                logger.exception("error_log_persist_failed", request_id=request_id)
            raise
        elapsed_ms = round((time.perf_counter() - started) * 1000, 1)
        if response.status_code >= 500 and request.url.path.startswith("/api/"):
            try:
                async with SessionFactory() as db:
                    await record_error(
                        db,
                        source="server",
                        path=request.url.path,
                        method=request.method,
                        message=f"HTTP {response.status_code}",
                        status_code=response.status_code,
                        code="SERVER_ERROR_RESPONSE",
                        request_id=request_id,
                    )
            except Exception:
                logger.exception("error_response_log_persist_failed", request_id=request_id)
        response.headers["X-Request-ID"] = request_id
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["Permissions-Policy"] = "camera=(), microphone=(self), geolocation=()"
        if request.url.path.startswith(("/api/", "/healthz", "/readyz")):
            response.headers["Cache-Control"] = "no-store"
            response.headers["Content-Security-Policy"] = (
                "default-src 'none'; frame-ancestors 'none'"
            )
        if settings.is_production:
            response.headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains"
        logger.info(
            "request_completed",
            request_id=request_id,
            method=request.method,
            path=request.url.path,
            status_code=response.status_code,
            elapsed_ms=elapsed_ms,
        )
        return response
