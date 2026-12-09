"""课程资料、解析分块与课程问答的 API 契约。"""

import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field

from app.schemas.assistant import AssistantHistoryMessage
from app.schemas.common import ORMModel


class MaterialOut(ORMModel):
    """资料元数据与解析状态；不暴露对象键和向量。"""

    id: uuid.UUID
    course_id: uuid.UUID
    original_name: str
    content_type: str
    size_bytes: int
    parse_status: Literal["uploaded", "parsing", "ready", "failed"] = "uploaded"
    parse_error: str | None = None
    page_count: int = 0
    chunk_count: int = 0
    parsed_at: datetime | None = None
    embedding_model: str | None = None
    created_at: datetime


class MaterialChunkOut(ORMModel):
    """供校对和检索结果展示的课件分块。"""

    id: uuid.UUID
    material_id: uuid.UUID
    chunk_index: int
    content: str
    page_start: int
    page_end: int
    heading: str | None = None
    token_count: int = 0
    created_at: datetime


class MaterialSearchHit(BaseModel):
    """带资料名称、页码和相关度的检索片段。"""

    chunk_id: uuid.UUID
    course_id: uuid.UUID
    material_id: uuid.UUID
    material_name: str
    content: str
    page_start: int
    page_end: int
    heading: str | None = None
    score: float = Field(ge=0.0, le=1.0)
    match_type: Literal["vector", "keyword"] = "vector"


class CourseQARequest(BaseModel):
    """课程问答请求；material_ids 为空时检索当前课程的全部资料。"""

    question: str = Field(min_length=2, max_length=500)
    history: list[AssistantHistoryMessage] = Field(default_factory=list, max_length=6)
    material_ids: list[uuid.UUID] = Field(default_factory=list, max_length=20)


class CourseQASource(BaseModel):
    """课程问答的一条原文依据，字段与助手来源保持兼容。"""

    type: Literal["material"] = "material"
    id: str
    title: str
    detail: str | None = None
    course_id: str
    material_id: str
    material_name: str
    page_start: int
    page_end: int
    quote: str
    chunk_id: str
    score: float | None = None


class CourseQAResponse(BaseModel):
    """严格基于课件片段生成的回答及已校验来源。"""

    answer: str
    sources: list[CourseQASource] = Field(default_factory=list)
    model: str
    scope: str = "仅依据本课程已解析课件中的相关片段回答"
