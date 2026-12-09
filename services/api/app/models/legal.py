"""用户协议确认、录音授权快照与待删除对象模型。"""

import uuid
from datetime import datetime

from sqlalchemy import Boolean, DateTime, ForeignKey, Integer, String, Text, UniqueConstraint
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class UserConsent(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """按协议版本保存用户确认记录；不保存身份证号等额外身份信息。"""

    __tablename__ = "user_consents"
    __table_args__ = (
        UniqueConstraint(
            "user_id",
            "document_type",
            "document_version",
            name="uq_user_consents_document_version",
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    document_type: Mapped[str] = mapped_column(String(30), nullable=False, index=True)
    document_version: Mapped[str] = mapped_column(String(40), nullable=False)
    age_group: Mapped[str | None] = mapped_column(String(20))
    guardian_confirmed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    platform: Mapped[str | None] = mapped_column(String(30))
    accepted_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    withdrawn_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class RecordingConsent(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一次录音创建时的场景授权快照，避免后续修改文本导致无法还原当时选择。"""

    __tablename__ = "recording_consents"

    recording_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("recordings.id", ondelete="CASCADE"), unique=True, index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    scope_version: Mapped[str] = mapped_column(String(40), nullable=False)
    privacy_version: Mapped[str] = mapped_column(String(40), nullable=False)
    participants_confirmed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    upload_confirmed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    ai_processing_confirmed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    confirmed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ai_confirmed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class PendingObjectDeletion(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """数据库记录删除后仍需重试删除的对象；成功前保留对象键和错误信息。"""

    __tablename__ = "pending_object_deletions"

    object_key: Mapped[str] = mapped_column(Text, nullable=False, unique=True, index=True)
    user_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), index=True)
    status: Mapped[str] = mapped_column(String(20), default="pending", nullable=False, index=True)
    attempts: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    last_error: Mapped[str | None] = mapped_column(String(500))
    last_attempt_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    delete_after: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), index=True)
