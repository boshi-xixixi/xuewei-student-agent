"""运维错误日志；只保存排障元数据，不保存请求正文或用户内容。"""

import uuid
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, Index, Integer, String
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.core.time import now_utc
from app.models.base import Base, UUIDPrimaryKeyMixin


class ErrorLog(UUIDPrimaryKeyMixin, Base):
    """服务端 5xx 或 Web 未捕获错误的一条脱敏记录。"""

    __tablename__ = "error_logs"
    __table_args__ = (
        Index("ix_error_logs_created_source", "created_at", "source"),
        Index("ix_error_logs_status_created", "status_code", "created_at"),
    )

    source: Mapped[str] = mapped_column(String(20), nullable=False)
    status_code: Mapped[int] = mapped_column(Integer, default=500, nullable=False)
    code: Mapped[str] = mapped_column(String(80), default="INTERNAL_ERROR", nullable=False)
    method: Mapped[str | None] = mapped_column(String(10))
    path: Mapped[str] = mapped_column(String(300), nullable=False)
    error_type: Mapped[str | None] = mapped_column(String(120))
    message: Mapped[str] = mapped_column(String(500), default="", nullable=False)
    request_id: Mapped[str | None] = mapped_column(String(64), index=True)
    platform: Mapped[str] = mapped_column(String(30), default="server", nullable=False)
    user_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), index=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=now_utc, nullable=False, index=True
    )
