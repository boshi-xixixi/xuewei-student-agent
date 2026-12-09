"""文件工具箱异步任务模型：保存输入对象、处理状态与短期结果对象。"""

import uuid
from datetime import datetime
from typing import Any

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    String,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class FileJob(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """属于某一用户的一次文件处理任务；client_job_id 用于创建幂等。"""

    __tablename__ = "file_jobs"
    __table_args__ = (
        UniqueConstraint("user_id", "client_job_id", name="uq_file_jobs_user_client"),
        Index("ix_file_jobs_user_created", "user_id", "created_at"),
        Index("ix_file_jobs_user_status_created", "user_id", "status", "created_at"),
        Index("ix_file_jobs_expires_at", "expires_at"),
        CheckConstraint(
            "operation IN ('image_to_pdf', 'pdf_merge', 'pdf_split', 'ocr')",
            name="ck_file_jobs_operation",
        ),
        CheckConstraint(
            "status IN ('queued', 'processing', 'succeeded', 'failed')",
            name="ck_file_jobs_status",
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    client_job_id: Mapped[str | None] = mapped_column(String(120))
    operation: Mapped[str] = mapped_column(String(30), nullable=False)
    status: Mapped[str] = mapped_column(
        String(20), nullable=False, default="queued", server_default="queued"
    )
    # 输入键完全由服务端生成；列表和详情接口不直接暴露这些存储键。
    input_keys: Mapped[list[str]] = mapped_column(
        JSONB, nullable=False, default=list, server_default="[]"
    )
    options: Mapped[dict[str, Any]] = mapped_column(
        JSONB, nullable=False, default=dict, server_default="{}"
    )
    result_key: Mapped[str | None] = mapped_column(String(600))
    result_name: Mapped[str | None] = mapped_column(String(255))
    result_content_type: Mapped[str | None] = mapped_column(String(120))
    error_code: Mapped[str | None] = mapped_column(String(80))
    error_message: Mapped[str | None] = mapped_column(String(500))
    page_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0, server_default="0")
    started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    finished_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
