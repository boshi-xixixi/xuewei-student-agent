"""规则、通知记录、用户反馈与系统止血开关。"""

import uuid
from datetime import datetime
from typing import Any

from sqlalchemy import Boolean, DateTime, ForeignKey, Index, Integer, String, Text, UniqueConstraint
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class Rule(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """数据库驱动的路由规则；user_id 为空表示全局默认规则。"""

    __tablename__ = "rules"
    __table_args__ = (Index("ix_rules_trigger_enabled", "trigger_type", "enabled"),)

    user_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    trigger_type: Mapped[str] = mapped_column(String(50), nullable=False)
    condition: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict, nullable=False)
    action: Mapped[str] = mapped_column(String(50), nullable=False)
    channel: Mapped[str] = mapped_column(String(20), default="inapp", nullable=False)
    priority: Mapped[int] = mapped_column(Integer, default=50, nullable=False)
    cooldown_min: Mapped[int] = mapped_column(Integer, default=360, nullable=False)
    quiet_override: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)


class Notification(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一条进入今日流或推送中心的通知；dedupe_key 防止定时任务重复发送。"""

    __tablename__ = "notifications"
    __table_args__ = (
        UniqueConstraint("user_id", "dedupe_key", name="uq_notifications_user_dedupe"),
        Index("ix_notifications_user_created", "user_id", "created_at"),
        Index("ix_notifications_user_read", "user_id", "read_at"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    rule_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("rules.id", ondelete="SET NULL")
    )
    type: Mapped[str] = mapped_column(String(50), nullable=False, index=True)
    title: Mapped[str] = mapped_column(String(300), nullable=False)
    body: Mapped[str] = mapped_column(Text, nullable=False)
    payload: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict, nullable=False)
    channel: Mapped[str] = mapped_column(String(20), default="inapp", nullable=False)
    priority: Mapped[int] = mapped_column(Integer, default=50, nullable=False)
    dedupe_key: Mapped[str] = mapped_column(String(300), nullable=False)
    status: Mapped[str] = mapped_column(String(20), default="created", nullable=False)
    scheduled_for: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    push_planned_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    sent_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    delivered_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    actioned_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    dismissed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    feedback: Mapped[str | None] = mapped_column(String(20))
    push_error: Mapped[str | None] = mapped_column(String(500))
    provider_message_id: Mapped[str | None] = mapped_column(String(160), index=True)
    push_device_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("device_tokens.id", ondelete="SET NULL")
    )


class Feedback(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """用户反馈；管理端可标记处理状态。"""

    __tablename__ = "feedback"

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    content: Mapped[str] = mapped_column(Text, nullable=False)
    page: Mapped[str | None] = mapped_column(String(80))
    contact: Mapped[str | None] = mapped_column(String(200))
    status: Mapped[str] = mapped_column(String(20), default="open", nullable=False, index=True)
    admin_note: Mapped[str | None] = mapped_column(Text)
    handled_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class SystemFlag(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """全局功能开关；与用户偏好分离，故障时可由管理员立即止血。"""

    __tablename__ = "system_flags"

    key: Mapped[str] = mapped_column(String(80), unique=True, nullable=False)
    enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    description: Mapped[str | None] = mapped_column(String(300))
    # 仅维护模式使用的学生可见公告；普通开关为空。
    message: Mapped[str | None] = mapped_column(String(500))
    updated_by: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True))


class AdminAuditLog(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """管理员敏感操作审计，不记录密码、令牌或用户正文内容。"""

    __tablename__ = "admin_audit_logs"
    __table_args__ = (Index("ix_admin_audit_admin_created", "admin_id", "created_at"),)

    admin_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    action: Mapped[str] = mapped_column(String(80), nullable=False)
    target_type: Mapped[str | None] = mapped_column(String(50))
    target_id: Mapped[str | None] = mapped_column(String(100))
    meta: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict, nullable=False)
    request_ip: Mapped[str | None] = mapped_column(String(80))
