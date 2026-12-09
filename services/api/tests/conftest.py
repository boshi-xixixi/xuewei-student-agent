"""pytest 测试夹具：独立测试数据库、真实 HTTP 应用与测试用户。"""

import os

os.environ["APP_ENV"] = "test"
os.environ["DATABASE_URL"] = os.getenv(
    "TEST_DATABASE_URL",
    "postgresql+asyncpg://xuewei:xuewei@127.0.0.1:5432/xuewei_test",
)
os.environ["JWT_SECRET"] = "test-secret-with-at-least-32-characters"
os.environ["ARQ_ENABLED"] = "false"
os.environ["RATE_LIMIT_ENABLED"] = "false"
os.environ["STORAGE_BACKEND"] = "local"

import pytest_asyncio
from httpx import ASGITransport, AsyncClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.core.config import settings
from app.core.database import get_db
from app.core.security import hash_password
from app.main import app
from app.models import Base
from app.models.notification import SystemFlag
from app.models.user import User

test_engine = create_async_engine(settings.database_url, pool_pre_ping=True, poolclass=NullPool)
TestSessionFactory = async_sessionmaker(test_engine, expire_on_commit=False)


@pytest_asyncio.fixture
async def db():
    """每个测试重建表，保证用例之间不共享数据。"""
    async with test_engine.begin() as connection:
        await connection.run_sync(Base.metadata.create_all)
        # vector 扩展由数据库管理员预置；业务账号只清空本表数据，避免无权重建扩展。
        await connection.execute(
            __import__("sqlalchemy").text(
                "TRUNCATE TABLE "
                + ", ".join(table.name for table in reversed(Base.metadata.sorted_tables))
                + " RESTART IDENTITY CASCADE"
            )
        )
    async with TestSessionFactory() as session:
        for key in (
            "registration_enabled",
            "recording_enabled",
            "realtime_transcription_enabled",
            "batch_transcription_enabled",
            "material_parsing_enabled",
            "course_qa_enabled",
            "push_enabled",
            "minutes_enabled",
            "timetable_ai_enabled",
            "notice_ai_enabled",
        ):
            session.add(SystemFlag(key=key, enabled=key != "registration_enabled"))
        await session.commit()
        yield session


@pytest_asyncio.fixture
async def client(db, tmp_path):
    """创建绕过真实网络的 ASGI 客户端，并覆盖数据库和存储目录。"""

    async def override_get_db():
        """复用测试会话，异常时回滚。"""
        try:
            yield db
        except Exception:
            await db.rollback()
            raise

    app.dependency_overrides[get_db] = override_get_db
    settings.local_storage_dir = str(tmp_path / "uploads")
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as async_client:
        yield async_client
    app.dependency_overrides.clear()


async def create_test_user(email: str = "student@example.com", role: str = "student") -> User:
    """直接创建已激活测试用户，返回 ORM 对象。"""
    async with TestSessionFactory() as session:
        user = User(
            email=email,
            password_hash=hash_password("test12345"),
            role=role,
            status="active",
        )
        session.add(user)
        await session.commit()
        await session.refresh(user)
        return user


async def login(
    client: AsyncClient, email: str = "student@example.com", password: str = "test12345"
) -> str:
    """登录并返回 access token，可指定管理员发号时设置的初始密码。"""
    response = await client.post("/api/v1/auth/login", json={"email": email, "password": password})
    assert response.status_code == 200, response.text
    return response.json()["access_token"]


def auth_headers(token: str) -> dict:
    """生成 Bearer 请求头。"""
    return {"Authorization": f"Bearer {token}"}
