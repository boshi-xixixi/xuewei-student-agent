"""确定性教学数据模型：学期、节假日、课程、周课次与调课。"""

import uuid
from datetime import date, time
from typing import Any

from sqlalchemy import Boolean, Date, ForeignKey, Index, Integer, String, Time, UniqueConstraint
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class Semester(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """学期与教学周起点；日期均为中国校园本地日期。"""

    __tablename__ = "semesters"

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    start_date: Mapped[date] = mapped_column(Date, nullable=False)
    end_date: Mapped[date] = mapped_column(Date, nullable=False)
    total_weeks: Mapped[int] = mapped_column(Integer, nullable=False)
    is_current: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    # 例：{"1": {"start": "08:00", "end": "08:45"}}；未配置时课次只返回节次。
    period_schedule: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict, nullable=False)


class Holiday(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """节假日与调休日；type=holiday 停课，type=makeup 按指定星期上课。"""

    __tablename__ = "holidays"
    __table_args__ = (UniqueConstraint("semester_id", "date", name="uq_holidays_semester_date"),)

    semester_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("semesters.id", ondelete="CASCADE"), index=True
    )
    date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    type: Mapped[str] = mapped_column(String(20), nullable=False)
    name: Mapped[str | None] = mapped_column(String(120))
    # 调休日按星期几的课表上课，例如国庆周六按周一课表。
    makeup_weekday: Mapped[int | None] = mapped_column(Integer)


class Course(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """课程基础信息；每门课独立配置是否允许录音。"""

    __tablename__ = "courses"
    __table_args__ = (Index("ix_courses_user_semester", "user_id", "semester_id"),)

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    semester_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("semesters.id", ondelete="CASCADE"), index=True
    )
    name: Mapped[str] = mapped_column(String(160), nullable=False)
    teacher: Mapped[str | None] = mapped_column(String(120))
    room: Mapped[str | None] = mapped_column(String(120))
    color: Mapped[str] = mapped_column(String(16), default="#2F5BEA", nullable=False)
    recording_enabled: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    archived: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)


class CourseSession(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """周课次；支持单双周、有效周范围、连堂和显式上下课时间。"""

    __tablename__ = "course_sessions"
    __table_args__ = (Index("ix_course_sessions_user_weekday", "user_id", "weekday"),)

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    course_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="CASCADE"), index=True
    )
    weekday: Mapped[int] = mapped_column(Integer, nullable=False)
    period_start: Mapped[int] = mapped_column(Integer, nullable=False)
    period_end: Mapped[int] = mapped_column(Integer, nullable=False)
    start_time: Mapped[time | None] = mapped_column(Time)
    end_time: Mapped[time | None] = mapped_column(Time)
    week_type: Mapped[str] = mapped_column(String(10), default="all", nullable=False)
    valid_from_week: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    valid_to_week: Mapped[int | None] = mapped_column(Integer)
    week_numbers: Mapped[list[int] | None] = mapped_column(JSONB)
    room_override: Mapped[str | None] = mapped_column(String(120))


class SessionOverride(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """单次调课/停课/加课；保留原日期与新日期，不修改周课次模板。"""

    __tablename__ = "session_overrides"
    __table_args__ = (
        Index("ix_session_overrides_user_date", "user_id", "date"),
        Index("ix_session_overrides_user_new_date", "user_id", "new_date"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    session_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("course_sessions.id", ondelete="SET NULL"), index=True
    )
    course_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="CASCADE"), index=True
    )
    date: Mapped[date] = mapped_column(Date, nullable=False)
    action: Mapped[str] = mapped_column(String(20), nullable=False)
    new_date: Mapped[date | None] = mapped_column(Date)
    new_period_start: Mapped[int | None] = mapped_column(Integer)
    new_period_end: Mapped[int | None] = mapped_column(Integer)
    new_start_time: Mapped[time | None] = mapped_column(Time)
    new_end_time: Mapped[time | None] = mapped_column(Time)
    new_room: Mapped[str | None] = mapped_column(String(120))
    reason: Mapped[str | None] = mapped_column(String(500))
    source_notice_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True))
