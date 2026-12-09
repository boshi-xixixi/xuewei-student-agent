"""考试安排与课程成绩模型。

所有记录都冗余保存 user_id，便于统一执行用户隔离和注销级联；课程、学期与
DDL 的关联只用于导航和校验，不能替代查询中的 user_id 条件。
"""

import uuid
from datetime import datetime
from decimal import Decimal
from typing import Any

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    Numeric,
    String,
    Text,
)
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.core.time import now_utc
from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


def _default_is_passed(context: Any) -> bool:
    """ORM 直接插入且未显式传 is_passed 时，按百分制 60 分生成默认值。"""
    score = context.current_parameters.get("score")
    if score is None:
        return False
    try:
        return Decimal(str(score)) >= Decimal("60")
    except Exception:
        # 非法分数交给 Numeric/CheckConstraint 与 API 校验拒绝，这里不掩盖异常。
        return False


class Exam(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一场考试安排；pending 表示待用户核对，只有 confirmed 才进入提醒扫描。"""

    __tablename__ = "exams"
    __table_args__ = (
        CheckConstraint(
            "end_at IS NULL OR end_at > start_at",
            name="ck_exams_end_after_start",
        ),
        Index("ix_exams_user_start", "user_id", "start_at"),
        Index("ix_exams_user_course", "user_id", "course_id"),
        Index(
            "ix_exams_reminder_scan",
            "user_id",
            "confirmation_status",
            "status",
            "start_at",
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    course_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="CASCADE"), nullable=False
    )
    semester_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("semesters.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    ddl_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("ddls.id", ondelete="SET NULL"), index=True
    )
    title: Mapped[str] = mapped_column(String(300), nullable=False)
    start_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    end_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    location: Mapped[str | None] = mapped_column(String(200))
    seat: Mapped[str | None] = mapped_column(String(80))
    scope_text: Mapped[str | None] = mapped_column(Text)
    source: Mapped[str] = mapped_column(String(20), default="manual", nullable=False)
    source_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), index=True)
    evidence: Mapped[str | None] = mapped_column(Text)
    confirmation_status: Mapped[str] = mapped_column(
        String(20), default="confirmed", nullable=False, index=True
    )
    confirmed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    # status 表示考试本身的生命周期；confirmation_status 表示信息是否经用户确认。
    status: Mapped[str] = mapped_column(String(20), default="scheduled", nullable=False, index=True)
    extra: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict, nullable=False)


class CourseGrade(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一条课程成绩。

    学分使用录入时的快照，不依赖课程表未来变化。同一 course_id 可以存在多条
    记录，用于重修、补考或不同考试批次；汇总默认把每条记录都作为独立成绩计入。
    """

    __tablename__ = "course_grades"
    __table_args__ = (
        CheckConstraint("score >= 0 AND score <= 100", name="ck_course_grades_score_range"),
        CheckConstraint("credits >= 0 AND credits <= 30", name="ck_course_grades_credits_range"),
        Index("ix_course_grades_user_semester", "user_id", "semester_id"),
        Index("ix_course_grades_user_course", "user_id", "course_id"),
        Index("ix_course_grades_user_recorded", "user_id", "recorded_at"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    course_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="CASCADE"), nullable=False
    )
    semester_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("semesters.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    exam_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("exams.id", ondelete="SET NULL"), index=True
    )
    score: Mapped[Decimal] = mapped_column(Numeric(5, 2), nullable=False)
    credits: Mapped[Decimal] = mapped_column(Numeric(5, 2), nullable=False)
    grade_type: Mapped[str] = mapped_column(String(30), default="final", nullable=False)
    exam_batch: Mapped[str | None] = mapped_column(String(120))
    is_passed: Mapped[bool] = mapped_column(Boolean, default=_default_is_passed, nullable=False)
    recorded_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=now_utc, nullable=False
    )
    remark: Mapped[str | None] = mapped_column(String(500))
