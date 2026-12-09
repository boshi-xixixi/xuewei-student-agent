"""异步数据库引擎与会话管理。"""

from collections.abc import AsyncIterator

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.core.config import settings

_POOL_OPTIONS = (
    # pytest 每个用例使用独立事件循环；测试环境不复用连接，避免跨循环引用。
    {"poolclass": NullPool}
    if settings.app_env == "test"
    else {"pool_size": 5, "max_overflow": 10}
)

engine = create_async_engine(
    settings.database_url,
    pool_pre_ping=True,
    echo=False,
    **_POOL_OPTIONS,
)

SessionFactory = async_sessionmaker(engine, class_=AsyncSession, expire_on_commit=False)


async def get_db() -> AsyncIterator[AsyncSession]:
    """为每个请求提供独立数据库会话，异常时回滚并确保关闭。"""
    async with SessionFactory() as session:
        try:
            yield session
        except Exception:
            await session.rollback()
            raise
