"""学习计划、DDL 子任务与专注会话模型。"""

import uuid
from datetime import date, datetime

from sqlalchemy import (
    Boolean,
    Date,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class TaskSubtask(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """DDL 下的可执行子任务；排序和预计耗时由用户确认后保存。"""

    __tablename__ = "task_subtasks"
    __table_args__ = (
        Index("ix_task_subtasks_ddl_status", "ddl_id", "status", "position"),
        Index("ix_task_subtasks_user_status", "user_id", "status"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    ddl_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("ddls.id", ondelete="CASCADE"), nullable=False
    )
    title: Mapped[str] = mapped_column(String(300), nullable=False)
    status: Mapped[str] = mapped_column(String(20), default="pending", nullable=False)
    position: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    estimated_minutes: Mapped[int | None] = mapped_column(Integer)
    actual_seconds: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    source: Mapped[str] = mapped_column(String(20), default="manual", nullable=False)
    evidence: Mapped[str | None] = mapped_column(Text)


class StudyPlan(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """某一天的学习计划；draft 只有经用户确认后才作为正式安排。"""

    __tablename__ = "study_plans"
    __table_args__ = (Index("ix_study_plans_user_date_status", "user_id", "plan_date", "status"),)

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    plan_date: Mapped[date] = mapped_column(Date, nullable=False)
    title: Mapped[str] = mapped_column(String(200), default="今晚学习计划", nullable=False)
    status: Mapped[str] = mapped_column(String(20), default="draft", nullable=False)
    available_minutes: Mapped[int] = mapped_column(Integer, default=120, nullable=False)
    confirmed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    extra: Mapped[dict] = mapped_column(JSONB, default=dict, nullable=False)


class StudyPlanItem(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """计划中的一个有序任务项，保存标题快照避免原任务删除后无法复盘。"""

    __tablename__ = "study_plan_items"
    __table_args__ = (
        Index("ix_study_plan_items_plan_position", "plan_id", "position"),
        Index("ix_study_plan_items_user_status", "user_id", "status"),
    )

    plan_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("study_plans.id", ondelete="CASCADE"), nullable=False
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    ddl_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("ddls.id", ondelete="SET NULL")
    )
    subtask_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("task_subtasks.id", ondelete="SET NULL")
    )
    title: Mapped[str] = mapped_column(String(300), nullable=False)
    position: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    estimated_minutes: Mapped[int] = mapped_column(Integer, default=25, nullable=False)
    actual_seconds: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    status: Mapped[str] = mapped_column(String(20), default="pending", nullable=False)
    score: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    reasons: Mapped[list] = mapped_column(JSONB, default=list, nullable=False)
    started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class FocusSession(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一次番茄钟；client_session_id 保证离线重试和重复开始不会产生多条记录。"""

    __tablename__ = "focus_sessions"
    __table_args__ = (
        UniqueConstraint("user_id", "client_session_id", name="uq_focus_sessions_user_client"),
        Index("ix_focus_sessions_user_started", "user_id", "started_at"),
        Index("ix_focus_sessions_user_status", "user_id", "status"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    client_session_id: Mapped[str] = mapped_column(String(120), nullable=False)
    ddl_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("ddls.id", ondelete="SET NULL")
    )
    subtask_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("task_subtasks.id", ondelete="SET NULL")
    )
    plan_item_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("study_plan_items.id", ondelete="SET NULL")
    )
    course_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="SET NULL")
    )
    status: Mapped[str] = mapped_column(String(20), default="active", nullable=False)
    planned_minutes: Mapped[int] = mapped_column(Integer, default=25, nullable=False)
    focus_seconds: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    interruptions: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    last_resumed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    paused_total_seconds: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    paused_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    usage_recorded: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
