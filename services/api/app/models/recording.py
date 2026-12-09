"""录音、转写分段、纪要与每日用量模型。"""

import uuid
from datetime import date, datetime
from typing import Any

from sqlalchemy import (
    BigInteger,
    Boolean,
    Date,
    DateTime,
    Float,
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


class Recording(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一次课堂录音会话；client_recording_id 用于创建接口幂等。"""

    __tablename__ = "recordings"
    __table_args__ = (
        UniqueConstraint("user_id", "client_recording_id", name="uq_recordings_user_client"),
        Index("ix_recordings_user_started", "user_id", "started_at"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    course_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="SET NULL"), index=True
    )
    session_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True))
    client_recording_id: Mapped[str | None] = mapped_column(String(120))
    status: Mapped[str] = mapped_column(String(20), default="created", nullable=False, index=True)
    asr_mode: Mapped[str] = mapped_column(String(20), default="realtime", nullable=False)
    purpose: Mapped[str] = mapped_column(
        String(20), default="class", server_default="class", nullable=False, index=True
    )
    asr_status: Mapped[str] = mapped_column(String(20), default="pending", nullable=False)
    failure_reason: Mapped[str | None] = mapped_column(String(500))
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    duration_sec: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    last_seq: Mapped[int] = mapped_column(BigInteger, default=0, nullable=False)
    uploaded_bytes: Mapped[int] = mapped_column(BigInteger, default=0, nullable=False)
    audio_object_key: Mapped[str | None] = mapped_column(String(600))
    audio_content_type: Mapped[str | None] = mapped_column(String(100))
    audio_uploaded_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    usage_recorded: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    asr_usage_recorded: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    asr_started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    asr_completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    asr_attempts: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    asr_provider: Mapped[str | None] = mapped_column(String(40))
    asr_audio_hash: Mapped[str | None] = mapped_column(String(64))
    consent_confirmed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    retention_expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class TranscriptSegment(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """带相对毫秒时间戳的转写分段；segment_no 可用于流式更新。"""

    __tablename__ = "transcript_segments"
    __table_args__ = (
        UniqueConstraint("recording_id", "segment_no", name="uq_transcripts_recording_segment"),
        Index("ix_transcripts_recording_order", "recording_id", "segment_no"),
    )

    recording_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("recordings.id", ondelete="CASCADE"), index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    segment_no: Mapped[int] = mapped_column(Integer, nullable=False)
    start_ms: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    end_ms: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    text: Mapped[str] = mapped_column(Text, nullable=False)
    is_final: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    confidence: Mapped[float | None] = mapped_column(Float)
    source: Mapped[str] = mapped_column(String(20), default="manual", nullable=False)


class Minute(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """结构化课堂纪要；JSON 字段同时保留原文证据，便于人工核对。"""

    __tablename__ = "minutes"
    __table_args__ = (UniqueConstraint("recording_id", name="uq_minutes_recording"),)

    recording_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("recordings.id", ondelete="CASCADE"), index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    course_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="SET NULL"), index=True
    )
    status: Mapped[str] = mapped_column(String(20), default="generating", nullable=False)
    topic: Mapped[str | None] = mapped_column(String(300))
    summary: Mapped[str | None] = mapped_column(Text)
    key_points: Mapped[list[Any]] = mapped_column(JSONB, default=list, nullable=False)
    emphasis: Mapped[list[Any]] = mapped_column(JSONB, default=list, nullable=False)
    todos: Mapped[list[Any]] = mapped_column(JSONB, default=list, nullable=False)
    keywords: Mapped[list[str]] = mapped_column(JSONB, default=list, nullable=False)
    model: Mapped[str | None] = mapped_column(String(120))
    error_message: Mapped[str | None] = mapped_column(String(500))
    generated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    edited_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class RecordingChunk(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """客户端直传/补传的音频分片元数据，按 seq 幂等接收。"""

    __tablename__ = "recording_chunks"
    __table_args__ = (
        UniqueConstraint("recording_id", "seq", name="uq_recording_chunks_recording_seq"),
    )

    recording_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("recordings.id", ondelete="CASCADE"), index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    seq: Mapped[int] = mapped_column(BigInteger, nullable=False)
    start_ms: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    end_ms: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    size_bytes: Mapped[int] = mapped_column(BigInteger, nullable=False)
    object_key: Mapped[str] = mapped_column(String(600), nullable=False)
    sha256: Mapped[str | None] = mapped_column(String(64))


class DailyUsage(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """按用户和本地日期记录转写秒数及模型用量，唯一约束保证重复结账幂等。"""

    __tablename__ = "daily_usage"
    __table_args__ = (UniqueConstraint("user_id", "usage_date", name="uq_daily_usage_user_date"),)

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    usage_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    realtime_seconds: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    batch_seconds: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    voice_question_seconds: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    llm_input_tokens: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    llm_output_tokens: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    asr_cost_estimate: Mapped[float] = mapped_column(Float, default=0, nullable=False)
    llm_cost_estimate: Mapped[float] = mapped_column(Float, default=0, nullable=False)
