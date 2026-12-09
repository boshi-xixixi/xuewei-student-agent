"""录音、转写、纪要与配额契约。"""

import uuid
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field

from app.schemas.common import ORMModel


class RecordingCreate(BaseModel):
    """开始录音前创建会话；必须已完成录音合规授权。"""

    course_id: uuid.UUID | None = None
    session_id: uuid.UUID | None = None
    client_recording_id: str = Field(min_length=1, max_length=120)
    started_at: datetime | None = None
    asr_mode: Literal["realtime", "batch", "audio_only"] = "realtime"
    purpose: Literal["class", "voice_question"] = "class"
    consent_confirmed: bool = False
    # 新版分项授权；未传时沿用旧版合并同意，避免旧 APK 立即失效。
    participants_confirmed: bool | None = None
    upload_confirmed: bool | None = None
    ai_processing_confirmed: bool | None = None
    privacy_version: str | None = Field(default=None, max_length=40)
    consent_scope_version: str | None = Field(default=None, max_length=40)


class RecordingStop(BaseModel):
    """结束录音；duration_sec 由客户端计时并作为无 ASR 回调时的参考值。"""

    ended_at: datetime | None = None
    duration_sec: int | None = Field(default=None, ge=0, le=43200)
    client_last_seq: int | None = Field(default=None, ge=0)


class RecordingOut(ORMModel):
    """录音会话状态。"""

    id: uuid.UUID
    course_id: uuid.UUID | None
    client_recording_id: str | None
    status: str
    asr_mode: str
    purpose: str = "class"
    asr_status: str
    failure_reason: str | None
    asr_started_at: datetime | None = None
    asr_completed_at: datetime | None = None
    asr_attempts: int = 0
    started_at: datetime
    ended_at: datetime | None
    duration_sec: int
    last_seq: int
    uploaded_bytes: int
    audio_object_key: str | None
    audio_uploaded_at: datetime | None
    consent_confirmed: bool
    retention_expires_at: datetime | None
    created_at: datetime


class QuotaOut(BaseModel):
    """今日转写配额；分钟数均向上取整，避免客户端与服务端显示不一致。"""

    date: str
    daily_limit_minutes: int
    realtime_used_seconds: int
    realtime_used_minutes: int
    realtime_remaining_minutes: int
    realtime_allowed: bool
    batch_used_seconds: int
    voice_question_seconds: int = 0
    total_used_seconds: int = 0
    total_used_minutes: int = 0
    total_remaining_minutes: int = 0
    batch_allowed: bool = True


class AudioChunkOut(BaseModel):
    """音频分片接收结果；received=true 表示本次或此前已安全保存。"""

    recording_id: uuid.UUID
    seq: int
    size_bytes: int
    received: bool = True
    total_received: int


class AudioCompleteRequest(BaseModel):
    """合并分片请求；total_chunks 必须与客户端实际分片数一致。"""

    total_chunks: int = Field(ge=1, le=10000)
    content_type: str = "audio/mp4"


class TranscriptSegmentOut(ORMModel):
    """一段带时间戳的转写文本。"""

    id: uuid.UUID
    segment_no: int
    start_ms: int
    end_ms: int
    text: str
    is_final: bool
    confidence: float | None


class TranscriptSegmentInput(BaseModel):
    """手动修正或补传一段转写；segment_no 相同则更新。"""

    segment_no: int = Field(ge=0)
    start_ms: int = Field(ge=0)
    end_ms: int = Field(ge=0)
    text: str = Field(min_length=1, max_length=20000)
    is_final: bool = True


class TranscriptBulkUpdate(BaseModel):
    """整篇转写校正后保存，不删除未出现在列表中的已有分段由 replace_all 控制。"""

    segments: list[TranscriptSegmentInput] = Field(max_length=5000)
    replace_all: bool = False


class MinuteTodo(BaseModel):
    """纪要中的候选作业/DDL，必须保留原文证据。"""

    title: str
    due_text: str | None = None
    due_at: datetime | None = None
    evidence: str | None = None
    selected: bool = True


class MinuteOut(ORMModel):
    """结构化课堂纪要。"""

    id: uuid.UUID
    recording_id: uuid.UUID
    course_id: uuid.UUID | None
    status: str
    topic: str | None
    summary: str | None
    key_points: list[Any]
    emphasis: list[Any]
    todos: list[Any]
    keywords: list[str]
    model: str | None
    error_message: str | None
    generated_at: datetime | None
    edited_at: datetime | None
    created_at: datetime


class MinuteUpdate(BaseModel):
    """用户编辑纪要；传入字段整体替换对应内容。"""

    topic: str | None = Field(default=None, max_length=300)
    summary: str | None = None
    key_points: list[Any] | None = None
    emphasis: list[Any] | None = None
    todos: list[Any] | None = None
    keywords: list[str] | None = None


class ConfirmMinuteTodosRequest(BaseModel):
    """确认纪要中的候选待办；indexes 对应 todos 数组下标。"""

    indexes: list[int] = Field(min_length=1, max_length=50)
    course_id: uuid.UUID | None = None


class ConfirmMinuteTodosResult(BaseModel):
    """本次新建/跳过数量及相关 DDL ID；ID 包含已存在并跳过的项。"""

    created_count: int
    skipped_count: int = 0
    ddl_ids: list[uuid.UUID]


class MinuteListItem(BaseModel):
    """纪要聚合列表项，避免前端逐条请求 /minute。"""

    id: uuid.UUID
    recording_id: uuid.UUID
    course_id: uuid.UUID | None
    topic: str | None
    status: str
    summary: str | None
    generated_at: datetime | None
    edited_at: datetime | None
    recording_started_at: datetime
    duration_sec: int


class AsrJobResult(BaseModel):
    """异步任务受理结果，不表示转写已经完成。"""

    recording_id: uuid.UUID
    job_id: str | None
    status: str
    message: str
