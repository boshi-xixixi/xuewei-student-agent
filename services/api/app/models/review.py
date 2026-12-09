"""复习卡、复习记录与间隔状态模型。"""

import uuid
from datetime import datetime

from sqlalchemy import DateTime, Float, ForeignKey, Index, Integer, String, Text, UniqueConstraint
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.core.time import now_utc
from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class ReviewCard(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一张可回溯的问答卡；draft 为 AI 候选，confirmed 才进入复习队列。"""

    __tablename__ = "review_cards"
    __table_args__ = (
        Index("ix_review_cards_user_course_status", "user_id", "course_id", "status"),
        Index("ix_review_cards_user_next_review", "user_id", "next_review_at"),
        Index("ix_review_cards_source", "user_id", "source_type", "source_id"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    course_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="SET NULL")
    )
    question: Mapped[str] = mapped_column(Text, nullable=False)
    answer: Mapped[str] = mapped_column(Text, nullable=False)
    tags: Mapped[list[str]] = mapped_column(JSONB, default=list, nullable=False)
    knowledge_points: Mapped[list[str]] = mapped_column(JSONB, default=list, nullable=False)
    source_type: Mapped[str] = mapped_column(String(30), default="manual", nullable=False)
    source_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True))
    source_material_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True))
    evidence: Mapped[str | None] = mapped_column(Text)
    page_start: Mapped[int | None] = mapped_column(Integer)
    page_end: Mapped[int | None] = mapped_column(Integer)
    status: Mapped[str] = mapped_column(String(20), default="confirmed", nullable=False, index=True)
    next_review_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, index=True, default=now_utc
    )
    interval_days: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    ease_factor: Mapped[float] = mapped_column(Float, default=2.5, nullable=False)
    repetitions: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    correct_streak: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    lapses: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    last_reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class ReviewLog(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一次复习评分；client_review_id 防止离线重试重复计数。"""

    __tablename__ = "review_logs"
    __table_args__ = (
        UniqueConstraint("user_id", "client_review_id", name="uq_review_logs_user_client"),
        Index("ix_review_logs_user_reviewed", "user_id", "reviewed_at"),
        Index("ix_review_logs_card", "card_id", "reviewed_at"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    card_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("review_cards.id", ondelete="CASCADE"), nullable=False
    )
    client_review_id: Mapped[str | None] = mapped_column(String(120))
    rating: Mapped[int] = mapped_column(Integer, nullable=False)
    reviewed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    interval_before: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    interval_after: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    time_spent_sec: Mapped[int | None] = mapped_column(Integer)
