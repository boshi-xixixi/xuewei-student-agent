"""SQLAlchemy 声明基类与通用主键、时间戳。"""

import uuid
from datetime import datetime

from sqlalchemy import DateTime, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

from app.core.time import now_utc


class Base(DeclarativeBase):
    """所有业务表的声明基类。"""


class UUIDPrimaryKeyMixin:
    """统一使用 UUID 主键，避免多端生成 ID 冲突和自增 ID 遍历。"""

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)


class TimestampMixin:
    """统一记录创建与更新时间，更新时间由应用层维护。"""

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=now_utc, server_default=func.now(), nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=now_utc,
        onupdate=now_utc,
        server_default=func.now(),
        nullable=False,
    )
