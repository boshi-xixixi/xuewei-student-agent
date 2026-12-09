"""考试安排、课程成绩与绩点汇总的 API 契约。"""

import uuid
from datetime import datetime
from decimal import Decimal
from typing import Any, Literal

from pydantic import BaseModel, Field, field_serializer

from app.schemas.common import ORMModel

ExamConfirmationStatus = Literal["pending", "confirmed"]
ExamStatus = Literal["scheduled", "completed", "cancelled"]
ExamSource = Literal["manual", "notice", "minutes", "material", "other"]
GradeType = Literal["final", "midterm", "retake", "makeup", "quiz", "other"]


class ExamCreate(BaseModel):
    """创建考试；学期可不传，由课程所属学期自动补齐。"""

    course_id: uuid.UUID
    semester_id: uuid.UUID | None = None
    ddl_id: uuid.UUID | None = None
    title: str = Field(min_length=1, max_length=300)
    start_at: datetime
    end_at: datetime | None = None
    location: str | None = Field(default=None, max_length=200)
    seat: str | None = Field(default=None, max_length=80)
    scope_text: str | None = None
    source: ExamSource = "manual"
    source_id: uuid.UUID | None = None
    evidence: str | None = None
    confirmation_status: ExamConfirmationStatus = "confirmed"
    status: ExamStatus = "scheduled"
    extra: dict[str, Any] = Field(default_factory=dict)


class ExamUpdate(BaseModel):
    """局部更新考试；source 作为来源证据不允许通过编辑接口改写。"""

    course_id: uuid.UUID | None = None
    semester_id: uuid.UUID | None = None
    ddl_id: uuid.UUID | None = None
    title: str | None = Field(default=None, min_length=1, max_length=300)
    start_at: datetime | None = None
    end_at: datetime | None = None
    location: str | None = Field(default=None, max_length=200)
    seat: str | None = Field(default=None, max_length=80)
    scope_text: str | None = None
    evidence: str | None = None
    confirmation_status: ExamConfirmationStatus | None = None
    status: ExamStatus | None = None
    extra: dict[str, Any] | None = None


class ExamOut(ORMModel):
    """考试详情输出，附带课程名方便列表直接展示。"""

    id: uuid.UUID
    course_id: uuid.UUID
    semester_id: uuid.UUID
    ddl_id: uuid.UUID | None
    title: str
    start_at: datetime
    end_at: datetime | None
    location: str | None
    seat: str | None
    scope_text: str | None
    source: str
    source_id: uuid.UUID | None
    evidence: str | None
    confirmation_status: str
    confirmed_at: datetime | None
    status: str
    extra: dict[str, Any]
    course_name: str | None = None
    created_at: datetime
    updated_at: datetime


class GradeCreate(BaseModel):
    """录入一条成绩；学分使用本次录入快照，同一课程可重复创建。"""

    course_id: uuid.UUID
    semester_id: uuid.UUID | None = None
    exam_id: uuid.UUID | None = None
    score: Decimal = Field(ge=0, le=100)
    credits: Decimal = Field(ge=0, le=30)
    grade_type: GradeType = "final"
    exam_batch: str | None = Field(default=None, max_length=120)
    is_passed: bool | None = None
    recorded_at: datetime | None = None
    remark: str | None = Field(default=None, max_length=500)


class GradeUpdate(BaseModel):
    """局部更新成绩；修改分数且未显式传 is_passed 时按默认及格线重算。"""

    course_id: uuid.UUID | None = None
    semester_id: uuid.UUID | None = None
    exam_id: uuid.UUID | None = None
    score: Decimal | None = Field(default=None, ge=0, le=100)
    credits: Decimal | None = Field(default=None, ge=0, le=30)
    grade_type: GradeType | None = None
    exam_batch: str | None = Field(default=None, max_length=120)
    is_passed: bool | None = None
    recorded_at: datetime | None = None
    remark: str | None = Field(default=None, max_length=500)


class GradeOut(ORMModel):
    """成绩输出；Decimal 统一转 float，便于前端直接解析为数字。"""

    id: uuid.UUID
    course_id: uuid.UUID
    semester_id: uuid.UUID
    exam_id: uuid.UUID | None
    score: Decimal
    credits: Decimal
    grade_type: str
    exam_batch: str | None
    is_passed: bool
    recorded_at: datetime
    remark: str | None
    course_name: str | None = None
    created_at: datetime
    updated_at: datetime

    @field_serializer("score", "credits")
    def serialize_decimal_as_number(self, value: Decimal) -> float:
        """把数据库精度值转换为 JSON 数字，避免前端收到字符串。"""
        return float(value)


class GpaBandOut(BaseModel):
    """单个分数段规则；min_score 为包含下限，按最高命中段计算。"""

    min_score: float
    gpa: float


class GradeSummaryOut(BaseModel):
    """学期或累计成绩汇总。

    固定口径：每条成绩记录都参与学分、加权均分和绩点计算；重修记录不会被
    自动去重或替换。earned_credits 只累计 is_passed=True 的记录。
    """

    semester_id: uuid.UUID | None = None
    has_data: bool
    record_count: int
    course_count: int
    attempted_credits: float
    earned_credits: float
    passed_records: int
    failed_records: int
    pass_rate: float | None
    weighted_average: float
    gpa: float
    scale: float
    rule_name: str
    rule_version: str
    rule_warning: str
    pass_score: float
    score_bands: list[GpaBandOut]
    record_policy: Literal["all_records"] = "all_records"
    record_policy_description: str = (
        "所有成绩记录均计入汇总，包括同一课程的重修记录，不去重、不自动取最高分。"
    )
