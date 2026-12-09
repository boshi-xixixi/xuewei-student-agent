"""通知五节解析与人工确认契约。"""

import uuid
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field

from app.schemas.common import ORMModel


class NoticeCreate(BaseModel):
    """粘贴/转发通知文本；课程可省略，确认时还能调整。"""

    raw_text: str = Field(min_length=5, max_length=30000)
    source_type: Literal["paste", "wechat", "screenshot", "other"] = "paste"
    source_label: str | None = Field(default=None, max_length=200)
    course_id: uuid.UUID | None = None


class ManualTaskInput(BaseModel):
    """AI 不可用时由用户手动填写的候选待办。"""

    title: str = Field(min_length=1, max_length=300)
    due_text: str | None = Field(default=None, max_length=200)
    due_at: datetime | None = None
    details: str | None = None
    evidence: str | None = None


class ManualNoticeCreate(BaseModel):
    """手动建立通知与待确认事项，保留原文供回查。"""

    raw_text: str = Field(min_length=1, max_length=30000)
    source_label: str | None = Field(default=None, max_length=200)
    course_id: uuid.UUID | None = None
    tasks: list[ManualTaskInput] = Field(min_length=1, max_length=50)


class NoticeItemOut(ORMModel):
    """一条可核对的候选待办。"""

    id: uuid.UUID
    item_key: str
    sort_no: int
    title: str
    due_at: datetime | None
    due_text: str | None
    details: str | None
    evidence: str | None
    selected: bool
    confirmed: bool
    ddl_id: uuid.UUID | None
    extra: dict[str, Any]


class NoticeOut(ORMModel):
    """通知原文、五节结果和逐项待办。"""

    id: uuid.UUID
    course_id: uuid.UUID | None
    source_type: str
    source_label: str | None
    raw_text: str | None
    image_object_key: str | None
    status: str
    parsed_result: dict[str, Any]
    parser_model: str | None
    parse_error: str | None
    confirmed_at: datetime | None
    created_at: datetime
    items: list[NoticeItemOut] = Field(default_factory=list)


class NoticeItemUpdate(BaseModel):
    """用户在确认前修正候选内容。"""

    title: str | None = Field(default=None, min_length=1, max_length=300)
    due_at: datetime | None = None
    due_text: str | None = Field(default=None, max_length=200)
    details: str | None = None
    evidence: str | None = None
    selected: bool | None = None


class NoticeConfirmRequest(BaseModel):
    """确认选中的候选待办；不传 item_ids 时确认全部 selected 项。"""

    item_ids: list[uuid.UUID] | None = None
    course_id: uuid.UUID | None = None


class NoticeOcrResult(BaseModel):
    """通知图片 OCR 结果；客户端应先让用户校对原文，再调用 /notices 解析。"""

    raw_text: str
    warnings: list[str] = Field(default_factory=list)
    model: str | None = None


class NoticeConfirmResult(BaseModel):
    """确认结果，返回正式 DDL ID。"""

    notice_id: uuid.UUID
    created_count: int
    skipped_count: int
    ddl_ids: list[uuid.UUID]
    status: str
