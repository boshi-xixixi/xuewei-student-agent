"""DDL/待办契约。"""

import uuid
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field

from app.schemas.common import ORMModel

DdlStatus = Literal["pending", "completed", "postponed", "dismissed"]
DdlKind = Literal["assignment", "exam", "paper", "lab", "reading", "other"]
DdlHardness = Literal["hard", "soft"]


class DdlCreate(BaseModel):
    """手动创建 DDL；due_at 必须带时区，建议客户端传 UTC。"""

    course_id: uuid.UUID | None = None
    title: str = Field(min_length=1, max_length=300)
    description: str | None = None
    due_at: datetime | None = None
    kind: DdlKind = "assignment"
    hardness: DdlHardness = "soft"
    priority: Literal["low", "normal", "high"] = "normal"
    source: Literal["manual", "notice", "minutes", "material"] = "manual"
    evidence: str | None = None
    extra: dict[str, Any] = Field(default_factory=dict)


class DdlUpdate(BaseModel):
    """编辑 DDL；不允许通过修改 source 伪造来源。"""

    course_id: uuid.UUID | None = None
    title: str | None = Field(default=None, min_length=1, max_length=300)
    description: str | None = None
    due_at: datetime | None = None
    kind: DdlKind | None = None
    hardness: DdlHardness | None = None
    priority: Literal["low", "normal", "high"] | None = None
    status: DdlStatus | None = None


class PostponeRequest(BaseModel):
    """延期到新时间，保留 postponed_to 与状态供画像分析。"""

    due_at: datetime
    reason: str | None = Field(default=None, max_length=300)


class DdlOut(ORMModel):
    """DDL 输出及由服务端计算的展示字段。"""

    id: uuid.UUID
    course_id: uuid.UUID | None
    course_name: str | None = None
    title: str
    description: str | None
    due_at: datetime | None
    kind: str
    hardness: str
    status: str
    priority: str
    source: str
    source_id: uuid.UUID | None
    evidence: str | None
    extra: dict[str, Any]
    completed_at: datetime | None
    postponed_to: datetime | None
    created_at: datetime
    remaining_seconds: int | None = None
    remaining_text: str | None = None
    is_overdue: bool = False
    urgency: Literal["overdue", "within_1h", "within_24h", "within_72h", "normal", "none"] = "none"
