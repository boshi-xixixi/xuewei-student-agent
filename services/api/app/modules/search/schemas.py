"""全局搜索响应契约。"""

import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel


class SearchResultOut(BaseModel):
    """一条跨模块搜索结果；不同类型使用相同的基础字段和可选定位字段。"""

    type: Literal[
        "course",
        "material",
        "notice",
        "notification",
        "ddl",
        "minute",
        "exam",
        "review_card",
        "question",
        "file_job",
    ]
    id: uuid.UUID
    title: str
    summary: str
    route: str
    course_id: uuid.UUID | None = None
    material_id: uuid.UUID | None = None
    recording_id: uuid.UUID | None = None
    page_start: int | None = None
    page_end: int | None = None
    updated_at: datetime
