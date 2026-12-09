"""今日流聚合契约。"""

import uuid
from datetime import date

from pydantic import BaseModel, Field

from app.schemas.academic import CourseOccurrence
from app.schemas.ddl import DdlOut


class TodayBriefing(BaseModel):
    """早间简报占位；文案由规则生成或 LLM 表述，确定性字段不变。"""

    highlight_notification_id: str | None = None
    title: str
    text: str
    generated_by: str = "rule"


class RecordingSuggestion(BaseModel):
    """是否建议客户端展示录音入口；不代表服务端会自动开始录音。"""

    show_quick_entry: bool = False
    auto_record_preference: bool = False
    course_id: uuid.UUID | None = None
    session_id: uuid.UUID | None = None
    reason: str = "无进行中的可录音课程"
    consent_required: bool = True


class TonightPlanSummary(BaseModel):
    """今日页展示的轻量计划摘要，不改变今日单一主路径。"""

    plan_id: uuid.UUID
    status: str
    total_items: int
    completed_items: int
    next_title: str | None = None
    estimated_minutes: int = 0


class TodayResponse(BaseModel):
    """学生端首屏一次拿齐：教学周、提醒、课程、待办与待确认通知数。"""

    date: date
    weekday: int
    teaching_week: int | None
    week_type: str | None
    setup_required: bool
    holiday_name: str | None = None
    briefing: TodayBriefing | None
    highlights: list[dict] = Field(default_factory=list)
    courses: list[CourseOccurrence]
    todos: list[DdlOut]
    pending_notice_count: int = 0
    unread_notification_count: int = 0
    recording_suggestion: RecordingSuggestion = Field(
        default_factory=RecordingSuggestion,
        description="读取 auto_record 偏好后的录音入口建议；每次开始录音仍需用户确认授权",
    )
    tonight_plan: TonightPlanSummary | None = None
