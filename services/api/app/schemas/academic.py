"""校历、课程与课次的 API 契约。"""

import uuid
from datetime import date, datetime, time
from typing import Any, Literal

from pydantic import BaseModel, Field, model_validator

from app.schemas.common import ORMModel

WeekType = Literal["all", "odd", "even"]
OverrideAction = Literal["cancel", "move", "add"]


class SemesterCreate(BaseModel):
    """创建学期；start_date 必须是第一周周一。"""

    name: str = Field(min_length=1, max_length=120)
    start_date: date
    end_date: date
    total_weeks: int | None = Field(default=None, ge=1, le=40)
    is_current: bool = False
    period_schedule: dict[str, Any] = Field(default_factory=dict)

    @model_validator(mode="after")
    def validate_dates(self):
        """校验学期先后顺序和周一锚点，避免教学周整体错位。"""
        if self.start_date.weekday() != 0:
            raise ValueError("start_date 必须是第一周的周一")
        if self.end_date < self.start_date:
            raise ValueError("end_date 不能早于 start_date")
        return self


class SemesterUpdate(BaseModel):
    """修改学期；未传字段保持不变。"""

    name: str | None = Field(default=None, max_length=120)
    start_date: date | None = None
    end_date: date | None = None
    total_weeks: int | None = Field(default=None, ge=1, le=40)
    is_current: bool | None = None
    period_schedule: dict[str, Any] | None = None


class SemesterOut(ORMModel):
    """学期输出。"""

    id: uuid.UUID
    name: str
    start_date: date
    end_date: date
    total_weeks: int
    is_current: bool
    period_schedule: dict[str, Any]
    created_at: datetime


class HolidayCreate(BaseModel):
    """节假日或调休日；makeup 必须指定按星期几上课。"""

    date: date
    type: Literal["holiday", "makeup"]
    name: str | None = Field(default=None, max_length=120)
    makeup_weekday: int | None = Field(default=None, ge=1, le=7)

    @model_validator(mode="after")
    def validate_makeup(self):
        """调休日缺少对应星期时无法还原课表，直接拒绝。"""
        if self.type == "makeup" and self.makeup_weekday is None:
            raise ValueError("makeup 类型必须填写 makeup_weekday（1=周一，7=周日）")
        return self


class HolidayOut(HolidayCreate, ORMModel):
    """节假日输出。"""

    id: uuid.UUID
    semester_id: uuid.UUID


class CourseCreate(BaseModel):
    """创建课程。"""

    semester_id: uuid.UUID
    name: str = Field(min_length=1, max_length=160)
    teacher: str | None = Field(default=None, max_length=120)
    room: str | None = Field(default=None, max_length=120)
    color: str = Field(default="#2F5BEA", pattern="^#[0-9A-Fa-f]{6}$")
    recording_enabled: bool = False


class CourseUpdate(BaseModel):
    """修改课程基础信息。"""

    name: str | None = Field(default=None, max_length=160)
    teacher: str | None = Field(default=None, max_length=120)
    room: str | None = Field(default=None, max_length=120)
    color: str | None = Field(default=None, pattern="^#[0-9A-Fa-f]{6}$")
    recording_enabled: bool | None = None
    archived: bool | None = None


class CourseOut(ORMModel):
    """课程输出。"""

    id: uuid.UUID
    semester_id: uuid.UUID
    name: str
    teacher: str | None
    room: str | None
    color: str
    recording_enabled: bool
    archived: bool


class SessionCreate(BaseModel):
    """新增一个周课次；时间可省略，此时按学期节次表解析。"""

    course_id: uuid.UUID | None = None
    weekday: int = Field(ge=1, le=7)
    period_start: int = Field(ge=1, le=20)
    period_end: int = Field(ge=1, le=20)
    start_time: time | None = None
    end_time: time | None = None
    week_type: WeekType = "all"
    valid_from_week: int = Field(default=1, ge=1, le=40)
    valid_to_week: int | None = Field(default=None, ge=1, le=40)
    week_numbers: list[int] | None = Field(default=None, max_length=40)
    room_override: str | None = Field(default=None, max_length=120)

    @model_validator(mode="after")
    def validate_periods_and_weeks(self):
        """校验连堂顺序、周范围和显式时间顺序。"""
        if self.period_end < self.period_start:
            raise ValueError("period_end 不能小于 period_start")
        if self.valid_to_week is not None and self.valid_to_week < self.valid_from_week:
            raise ValueError("valid_to_week 不能小于 valid_from_week")
        if self.start_time and self.end_time and self.end_time <= self.start_time:
            raise ValueError("end_time 必须晚于 start_time")
        return self


class SessionUpdate(BaseModel):
    """修改周课次模板，只影响之后生成的日程，不删除历史录音。"""

    weekday: int | None = Field(default=None, ge=1, le=7)
    period_start: int | None = Field(default=None, ge=1, le=20)
    period_end: int | None = Field(default=None, ge=1, le=20)
    start_time: time | None = None
    end_time: time | None = None
    week_type: WeekType | None = None
    valid_from_week: int | None = Field(default=None, ge=1, le=40)
    valid_to_week: int | None = Field(default=None, ge=1, le=40)
    week_numbers: list[int] | None = Field(default=None, max_length=40)
    room_override: str | None = Field(default=None, max_length=120)


class SessionOut(ORMModel):
    """周课次输出。"""

    id: uuid.UUID
    course_id: uuid.UUID
    weekday: int
    period_start: int
    period_end: int
    start_time: time | None
    end_time: time | None
    week_type: str
    valid_from_week: int
    valid_to_week: int | None
    week_numbers: list[int] | None = None
    room_override: str | None


class OverrideCreate(BaseModel):
    """单次调课。

    cancel：date 为原上课日；
    move：date 为原上课日，new_date/new_start_time/new_end_time 为新安排；
    add：new_date 为新增上课日，session_id 可空，但必须提供 course_id。
    """

    session_id: uuid.UUID | None = None
    course_id: uuid.UUID | None = None
    date: date
    action: OverrideAction
    new_date: date | None = None
    new_period_start: int | None = Field(default=None, ge=1, le=20)
    new_period_end: int | None = Field(default=None, ge=1, le=20)
    new_start_time: time | None = None
    new_end_time: time | None = None
    new_room: str | None = Field(default=None, max_length=120)
    reason: str | None = Field(default=None, max_length=500)

    @model_validator(mode="after")
    def validate_action_fields(self):
        """按操作类型校验必填字段，防止产生无法解释的调课记录。"""
        if self.action in {"cancel", "move"} and self.session_id is None:
            raise ValueError("cancel/move 必须提供 session_id")
        if self.action == "move" and self.new_date is None:
            raise ValueError("move 必须提供 new_date")
        if self.action == "add" and self.new_date is None:
            raise ValueError("add 必须提供 new_date")
        if (
            self.new_period_start is not None
            and self.new_period_end is not None
            and self.new_period_end < self.new_period_start
        ):
            raise ValueError("new_period_end 不能小于 new_period_start")
        if self.new_start_time and self.new_end_time and self.new_end_time <= self.new_start_time:
            raise ValueError("新下课时间必须晚于新上课时间")
        return self


class OverrideOut(ORMModel):
    """调课记录输出。"""

    id: uuid.UUID
    session_id: uuid.UUID | None
    course_id: uuid.UUID
    date: date
    action: str
    new_date: date | None
    new_period_start: int | None
    new_period_end: int | None
    new_start_time: time | None
    new_end_time: time | None
    new_room: str | None
    reason: str | None
    source_notice_id: uuid.UUID | None
    created_at: datetime


class OverrideResult(BaseModel):
    """调课操作结果及目标日的冲突；有冲突仍会保存，由用户确认。"""

    override: OverrideOut
    conflicts: list[dict[str, Any]]


class CourseOccurrence(BaseModel):
    """某一天实际发生的一节课，已合并节假日和单次调课。"""

    occurrence_key: str
    session_id: uuid.UUID | None
    override_id: uuid.UUID | None = None
    course_id: uuid.UUID
    course_name: str
    teacher: str | None
    room: str | None
    color: str
    weekday: int
    date: date
    period_start: int
    period_end: int
    start_time: time | None
    end_time: time | None
    status: Literal["scheduled", "ongoing", "ended", "cancelled", "moved"] = "scheduled"
    changed: bool = False
    change_note: str | None = None
    recording_enabled: bool = False


class DaySchedule(BaseModel):
    """单日课表及冲突检测结果。"""

    date: date
    weekday: int
    teaching_week: int | None
    week_type: Literal["odd", "even"] | None
    is_holiday: bool = False
    holiday_name: str | None = None
    effective_weekday: int
    setup_required: bool = False
    courses: list[CourseOccurrence]
    conflicts: list[dict[str, Any]]


class WeekSchedule(BaseModel):
    """某教学周的七天课表。"""

    week: int
    start_date: date
    end_date: date
    days: list[DaySchedule]


class BulkCourseInput(CourseCreate):
    """批量导入中的课程及其周课次。"""

    sessions: list[SessionCreate] = Field(default_factory=list)


class TimetableImportRequest(BaseModel):
    """OCR/Excel 校正后的批量课表；全部校验通过后一次写入。"""

    semester_id: uuid.UUID
    courses: list[BulkCourseInput] = Field(min_length=1, max_length=200)


class TimetableRecognizeResult(BaseModel):
    """图片识别出的课表候选；必须经用户校正后调用 import 接口才会写库。"""

    semester_id: uuid.UUID
    candidates: list[BulkCourseInput] = Field(default_factory=list)
    warnings: list[str] = Field(default_factory=list)
    model: str | None = None


class TimetableImportResult(BaseModel):
    """批量导入结果。"""

    course_count: int
    session_count: int
    courses: list[CourseOut]
