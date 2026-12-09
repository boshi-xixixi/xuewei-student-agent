"""业务异常与统一错误响应，方便移动端按 code 做稳定处理。"""

from typing import Any

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException


class AppError(Exception):
    """可预期的业务异常；code 是稳定机器码，message 是可展示中文。"""

    def __init__(
        self,
        code: str,
        message: str,
        status_code: int = 400,
        details: Any | None = None,
    ) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code
        self.details = details


def error_body(code: str, message: str, request: Request, details: Any | None = None) -> dict:
    """构造统一错误结构，并保留 request_id 便于查日志。"""
    body: dict[str, Any] = {
        "error": {
            "code": code,
            "message": message,
            "request_id": getattr(request.state, "request_id", None),
        }
    }
    if details is not None:
        body["error"]["details"] = details
    return body


def register_exception_handlers(app: FastAPI) -> None:
    """注册业务、参数校验和 HTTP 异常处理器，避免错误格式分散。"""

    @app.exception_handler(AppError)
    async def handle_app_error(request: Request, exc: AppError) -> JSONResponse:
        """处理主动抛出的业务错误。"""
        return JSONResponse(
            status_code=exc.status_code,
            content=error_body(exc.code, exc.message, request, exc.details),
        )

    @app.exception_handler(RequestValidationError)
    async def handle_validation(request: Request, exc: RequestValidationError) -> JSONResponse:
        """把 Pydantic 校验错误转换为可 JSON 序列化的字段级 details。"""
        details = []
        for item in exc.errors():
            # 不回显 input/url/ctx，避免把密码、令牌或完整提交内容写进响应和日志。
            details.append(
                {
                    "field": ".".join(str(part) for part in item.get("loc", ())),
                    "reason": item.get("type", "validation_error"),
                    "message": item.get("msg", "字段格式不正确"),
                }
            )
        return JSONResponse(
            status_code=422,
            content=error_body(
                "VALIDATION_ERROR",
                "提交的内容有误，请检查后重试",
                request,
                details,
            ),
        )

    @app.exception_handler(StarletteHTTPException)
    async def handle_http(request: Request, exc: StarletteHTTPException) -> JSONResponse:
        """统一框架 HTTP 错误，例如 404、405 和请求体过大。"""
        code_by_status = {
            401: "UNAUTHORIZED",
            403: "FORBIDDEN",
            404: "NOT_FOUND",
            405: "METHOD_NOT_ALLOWED",
            409: "CONFLICT",
            413: "PAYLOAD_TOO_LARGE",
            429: "RATE_LIMITED",
        }
        message = exc.detail if isinstance(exc.detail, str) else "请求失败"
        return JSONResponse(
            status_code=exc.status_code,
            headers=exc.headers,
            content=error_body(code_by_status.get(exc.status_code, "HTTP_ERROR"), message, request),
        )
