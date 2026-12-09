"""请求依赖：当前用户、管理员校验和跨用户资源访问。"""

import uuid
from typing import Annotated

from fastapi import Depends, Query
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.errors import AppError
from app.core.security import decode_token
from app.models.user import User

bearer_scheme = HTTPBearer(auto_error=False, description="填写登录返回的 access_token")
DbSession = Annotated[AsyncSession, Depends(get_db)]


async def get_current_user(
    db: DbSession,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer_scheme)],
) -> User:
    """解析访问令牌并实时检查用户状态，确保禁用账号立即失去访问权。"""
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise AppError("UNAUTHORIZED", "请先登录", 401)
    payload = decode_token(credentials.credentials, "access")
    try:
        user_id = uuid.UUID(payload["sub"])
    except (ValueError, KeyError) as exc:
        raise AppError("INVALID_TOKEN", "登录凭证无效", 401) from exc
    user = await db.get(User, user_id)
    if user is None or user.status != "active":
        raise AppError("ACCOUNT_DISABLED", "账号不存在或已停用", 403)
    if user.token_version != payload.get("ver"):
        raise AppError("TOKEN_REVOKED", "登录状态已失效，请重新登录", 401)
    return user


CurrentUser = Annotated[User, Depends(get_current_user)]


async def get_admin_user(user: CurrentUser) -> User:
    """仅允许管理员访问 /api/admin，不做细粒度 RBAC。"""
    if user.role != "admin":
        raise AppError("FORBIDDEN", "没有管理员权限", 403)
    return user


AdminUser = Annotated[User, Depends(get_admin_user)]


async def get_owned_or_404(db: AsyncSession, model, object_id: uuid.UUID, user_id: uuid.UUID):
    """按主键和 user_id 读取资源；不存在与他人资源统一返回 404，避免探测。"""
    obj = await db.get(model, object_id)
    if obj is None or getattr(obj, "user_id", None) != user_id:
        raise AppError("RESOURCE_NOT_FOUND", "资源不存在", 404)
    return obj


class Pagination:
    """分页参数，page_size 上限 100，防止一次拉取过多数据。"""

    def __init__(
        self,
        page: Annotated[int, Query(ge=1)] = 1,
        page_size: Annotated[int, Query(ge=1, le=100)] = 20,
    ) -> None:
        self.page = page
        self.page_size = page_size

    @property
    def offset(self) -> int:
        """计算 SQL offset。"""
        return (self.page - 1) * self.page_size


PageParams = Annotated[Pagination, Depends()]
