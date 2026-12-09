"""错题、好题收藏与题目图片模型。"""

import uuid

from sqlalchemy import ForeignKey, Index, Integer, String, Text
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class Question(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """用户主动收藏的一道题，不包含公开题库或自动解题结果。"""

    __tablename__ = "questions"
    __table_args__ = (
        Index("ix_questions_user_course_type", "user_id", "course_id", "question_type"),
        Index("ix_questions_user_created", "user_id", "created_at"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    course_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="SET NULL")
    )
    question_type: Mapped[str] = mapped_column(String(20), default="wrong", nullable=False)
    stem: Mapped[str] = mapped_column(Text, default="", nullable=False)
    answer: Mapped[str | None] = mapped_column(Text)
    analysis: Mapped[str | None] = mapped_column(Text)
    source_exam: Mapped[str | None] = mapped_column(String(200))
    source_material_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True))
    tags: Mapped[list[str]] = mapped_column(JSONB, default=list, nullable=False)
    knowledge_points: Mapped[list[str]] = mapped_column(JSONB, default=list, nullable=False)
    is_favorite: Mapped[bool] = mapped_column(default=False, nullable=False)
    ocr_status: Mapped[str] = mapped_column(String(20), default="manual", nullable=False)


class QuestionMedia(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """题目的一张原始图片；对象键由服务端生成并按用户隔离。"""

    __tablename__ = "question_media"
    __table_args__ = (Index("ix_question_media_question_position", "question_id", "position"),)

    question_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("questions.id", ondelete="CASCADE"), nullable=False
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    object_key: Mapped[str] = mapped_column(String(600), nullable=False)
    content_type: Mapped[str] = mapped_column(String(100), nullable=False)
    size_bytes: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    position: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    ocr_text: Mapped[str | None] = mapped_column(Text)
