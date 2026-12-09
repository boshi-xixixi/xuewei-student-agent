"""错题/好题收藏契约。"""

import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field, field_validator

from app.schemas.common import ORMModel


class QuestionMediaOut(ORMModel):
    """题目图片元数据和受控下载地址。"""

    id: uuid.UUID
    position: int
    content_type: str
    size_bytes: int
    ocr_text: str | None = None
    download_url: str | None = None


class QuestionCreate(BaseModel):
    """创建题目；图片可先上传，也可创建后补充。"""

    course_id: uuid.UUID | None = None
    question_type: Literal["wrong", "good"] = "wrong"
    stem: str = Field(default="", max_length=20000)
    answer: str | None = Field(default=None, max_length=20000)
    analysis: str | None = Field(default=None, max_length=20000)
    source_exam: str | None = Field(default=None, max_length=200)
    tags: list[str] = Field(default_factory=list, max_length=20)
    knowledge_points: list[str] = Field(default_factory=list, max_length=20)
    is_favorite: bool = False

    @field_validator("tags", "knowledge_points")
    @classmethod
    def normalize_tags(cls, values):
        """去除空白和重复标签，避免筛选条件被同义空值污染。"""
        result = []
        for value in values:
            text = value.strip()[:40]
            if text and text not in result:
                result.append(text)
        return result


class QuestionUpdate(BaseModel):
    """局部更新题目内容。"""

    course_id: uuid.UUID | None = None
    question_type: Literal["wrong", "good"] | None = None
    stem: str | None = Field(default=None, max_length=20000)
    answer: str | None = Field(default=None, max_length=20000)
    analysis: str | None = Field(default=None, max_length=20000)
    source_exam: str | None = Field(default=None, max_length=200)
    tags: list[str] | None = Field(default=None, max_length=20)
    knowledge_points: list[str] | None = Field(default=None, max_length=20)
    is_favorite: bool | None = None


class QuestionOut(ORMModel):
    """题目详情、图片和时间。"""

    id: uuid.UUID
    course_id: uuid.UUID | None
    question_type: str
    stem: str
    answer: str | None
    analysis: str | None
    source_exam: str | None
    tags: list[str]
    knowledge_points: list[str]
    is_favorite: bool
    ocr_status: str
    media: list[QuestionMediaOut] = Field(default_factory=list)
    created_at: datetime
    updated_at: datetime


class QuestionListOut(BaseModel):
    """分页题目列表。"""

    items: list[QuestionOut]
    total: int
    page: int
    page_size: int


class OCRCandidateOut(BaseModel):
    """OCR 候选文本；必须由用户确认后才写回正式题干。"""

    media_id: uuid.UUID
    text: str
    page_count: int = 1
    status: str = "candidate"


class AddToReviewRequest(BaseModel):
    """把题目加入复习卡，可只选择部分题干/答案。"""

    question: str | None = Field(default=None, max_length=4000)
    answer: str | None = Field(default=None, max_length=8000)
    tags: list[str] = Field(default_factory=list, max_length=20)


class AddToReviewResult(BaseModel):
    """加入复习卡后的卡片标识；重复 source 时返回已有卡片。"""

    card_id: uuid.UUID
    duplicated: bool = False
