"""复习卡与间隔复习契约。"""

import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field, field_validator

from app.schemas.common import ORMModel

ReviewStatus = Literal["draft", "confirmed", "archived"]
ReviewSource = Literal["manual", "material_chunk", "minute", "question"]


class ReviewCardCreate(BaseModel):
    """创建复习卡；手动卡默认确认，AI 候选可先保存为 draft。"""

    course_id: uuid.UUID | None = None
    question: str = Field(min_length=1, max_length=4000)
    answer: str = Field(min_length=1, max_length=8000)
    tags: list[str] = Field(default_factory=list, max_length=20)
    knowledge_points: list[str] = Field(default_factory=list, max_length=20)
    source_type: ReviewSource = "manual"
    source_id: uuid.UUID | None = None
    source_material_id: uuid.UUID | None = None
    evidence: str | None = Field(default=None, max_length=8000)
    page_start: int | None = Field(default=None, ge=1)
    page_end: int | None = Field(default=None, ge=1)
    status: ReviewStatus = "confirmed"

    @field_validator("tags", "knowledge_points")
    @classmethod
    def normalize_tags(cls, values):
        """清理空白和重复标签。"""
        result = []
        for value in values:
            text = value.strip()[:40]
            if text and text not in result:
                result.append(text)
        return result


class ReviewCardUpdate(BaseModel):
    """更新卡片内容、标签或状态；复习进度只能通过评分接口变化。"""

    question: str | None = Field(default=None, min_length=1, max_length=4000)
    answer: str | None = Field(default=None, min_length=1, max_length=8000)
    tags: list[str] | None = Field(default=None, max_length=20)
    knowledge_points: list[str] | None = Field(default=None, max_length=20)
    status: ReviewStatus | None = None


class ReviewCardOut(ORMModel):
    """卡片及当前间隔状态。"""

    id: uuid.UUID
    course_id: uuid.UUID | None
    question: str
    answer: str
    tags: list[str]
    knowledge_points: list[str]
    source_type: str
    source_id: uuid.UUID | None
    source_material_id: uuid.UUID | None
    evidence: str | None
    page_start: int | None
    page_end: int | None
    status: str
    next_review_at: datetime
    interval_days: int
    ease_factor: float
    repetitions: int
    correct_streak: int
    lapses: int
    last_reviewed_at: datetime | None
    created_at: datetime
    updated_at: datetime


class ReviewSubmitRequest(BaseModel):
    """提交一次评分；rating 1=忘记、3=记住、5=熟练。"""

    rating: int = Field(ge=1, le=5)
    client_review_id: str = Field(min_length=8, max_length=120)
    reviewed_at: datetime | None = None
    time_spent_sec: int | None = Field(default=None, ge=0, le=86400)


class ReviewLogOut(ORMModel):
    """复习记录。"""

    id: uuid.UUID
    card_id: uuid.UUID
    rating: int
    reviewed_at: datetime
    interval_before: int
    interval_after: int
    time_spent_sec: int | None


class ReviewQueueOut(BaseModel):
    """今日待复习队列与数量。"""

    items: list[ReviewCardOut]
    total_due: int


class KnowledgeStatOut(BaseModel):
    """按课程或知识点聚合的掌握度，仅用于安排复习。"""

    key: str
    course_id: uuid.UUID | None = None
    card_count: int
    due_count: int
    review_count: int
    correct_count: int
    accuracy: float | None = None


class AICardCandidate(BaseModel):
    """带证据的 AI 卡片候选。"""

    question: str
    answer: str
    evidence: str
    page_start: int | None = None
    page_end: int | None = None


class AICardCandidatesResponse(BaseModel):
    """AI 候选列表，不直接进入正式队列。"""

    source_type: str
    source_id: uuid.UUID
    candidates: list[AICardCandidate]
    model: str | None = None
