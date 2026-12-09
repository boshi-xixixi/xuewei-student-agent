"""FastAPI 应用入口与路由注册。"""

from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import text

from app.core.config import settings
from app.core.database import engine
from app.core.errors import register_exception_handlers
from app.core.logging import setup_logging
from app.middleware import RequestContextMiddleware
from app.modules.academic.router import router as academic_router
from app.modules.account.router import router as account_router
from app.modules.admin.router import router as admin_router
from app.modules.analytics.router import router as analytics_router
from app.modules.assistant.router import router as assistant_router
from app.modules.auth.router import router as auth_router
from app.modules.auth.router import users_router
from app.modules.ddl.router import router as ddl_router
from app.modules.exam.router import router as exam_router
from app.modules.experiment.router import router as experiment_router
from app.modules.file_tool.router import router as file_tool_router
from app.modules.insights.router import router as insights_router
from app.modules.learning.skills import router as learning_skills_router
from app.modules.legal.router import router as legal_router
from app.modules.material.router import router as material_router
from app.modules.notice.router import router as notice_router
from app.modules.notification.receipts import router as push_receipt_router
from app.modules.notification.router import router as notification_router
from app.modules.notification.webpush import router as webpush_router
from app.modules.ops.router import router as ops_router
from app.modules.question.router import router as question_router
from app.modules.recording.realtime import router as realtime_router
from app.modules.recording.router import router as recording_router
from app.modules.review.router import router as review_router
from app.modules.search.router import router as search_router
from app.modules.study.router import router as study_router
from app.modules.today.router import router as today_router

setup_logging(settings.app_debug)


@asynccontextmanager
async def lifespan(app: FastAPI):
    """应用生命周期：启动时不自动建表，生产结构变更统一走 Alembic。"""
    yield
    await engine.dispose()


app = FastAPI(
    title="学委 API",
    version="0.1.0",
    description=(
        "学委后端接口。确定性校历/课表/DDL 由规则计算；AI 输出必须经用户确认后才进入正式时间轴。"
    ),
    # 生产环境不公开交互式文档和在线 Schema；客户端使用随代码管理的 OpenAPI 文件。
    openapi_url=None if settings.is_production else "/openapi.json",
    docs_url=None if settings.is_production else "/docs",
    redoc_url=None if settings.is_production else "/redoc",
    lifespan=lifespan,
)

register_exception_handlers(app)
app.add_middleware(RequestContextMiddleware)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origin_list,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["X-Request-ID"],
)

app.include_router(auth_router, prefix=settings.api_v1_prefix)
app.include_router(users_router, prefix=settings.api_v1_prefix)
app.include_router(legal_router, prefix=settings.api_v1_prefix)
app.include_router(academic_router, prefix=settings.api_v1_prefix)
app.include_router(search_router, prefix=settings.api_v1_prefix)
app.include_router(study_router, prefix=settings.api_v1_prefix)
app.include_router(exam_router, prefix=settings.api_v1_prefix)
app.include_router(file_tool_router, prefix=settings.api_v1_prefix)
app.include_router(review_router, prefix=settings.api_v1_prefix)
app.include_router(question_router, prefix=settings.api_v1_prefix)
app.include_router(insights_router, prefix=settings.api_v1_prefix)
app.include_router(account_router, prefix=settings.api_v1_prefix)
app.include_router(material_router, prefix=settings.api_v1_prefix)
app.include_router(ddl_router, prefix=settings.api_v1_prefix)
app.include_router(today_router, prefix=settings.api_v1_prefix)
app.include_router(assistant_router, prefix=settings.api_v1_prefix)
app.include_router(learning_skills_router, prefix=settings.api_v1_prefix)
app.include_router(recording_router, prefix=settings.api_v1_prefix)
app.include_router(realtime_router, prefix=settings.api_v1_prefix)
app.include_router(notice_router, prefix=settings.api_v1_prefix)
app.include_router(notification_router, prefix=settings.api_v1_prefix)
app.include_router(webpush_router, prefix=settings.api_v1_prefix)
app.include_router(push_receipt_router, prefix=settings.api_v1_prefix)
app.include_router(analytics_router, prefix=settings.api_v1_prefix)
app.include_router(experiment_router, prefix=settings.api_v1_prefix)
app.include_router(ops_router, prefix=settings.api_v1_prefix)
app.include_router(admin_router, prefix=settings.admin_prefix)


@app.get("/healthz", tags=["运维"], summary="进程健康检查")
async def healthz():
    """只检查进程是否存活，不访问外部依赖。"""
    return {"status": "ok"}


@app.get("/readyz", tags=["运维"], summary="就绪检查")
async def readyz():
    """检查 PostgreSQL 与 Redis；所有调用方只返回汇总，避免依赖细节泄露。"""
    checks = {"database": False, "redis": False}
    try:
        async with engine.connect() as connection:
            await connection.execute(text("SELECT 1"))
        checks["database"] = True
    except Exception:
        pass
    try:
        from redis.asyncio import Redis

        client = Redis.from_url(settings.redis_url)
        try:
            checks["redis"] = bool(await client.ping())
        finally:
            await client.aclose()
    except Exception:
        pass
    healthy = all(checks.values())
    content = {"status": "ok" if healthy else "not_ready"}
    return JSONResponse(status_code=200 if healthy else 503, content=content)


@app.get("/", include_in_schema=False)
async def root():
    """根路径提示，不暴露额外服务信息。"""
    return {
        "name": "学委 API",
        "version": "0.1.0",
        "docs": None if settings.is_production else "/docs",
    }
