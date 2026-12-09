"""学习周报契约。"""

from datetime import date
from typing import Literal

from pydantic import BaseModel, Field, field_validator


class WeeklyDdlStats(BaseModel):
    """本周 DDL 完成、延期和逾期统计。"""

    completed: int = 0
    postponed: int = 0
    overdue: int = 0


class WeeklyFocusStats(BaseModel):
    """本周专注汇总。"""

    sessions: int = 0
    focus_seconds: int = 0
    interruptions: int = 0


class WeeklyReviewStats(BaseModel):
    """本周复习次数与评分正确率。"""

    reviews: int = 0
    correct: int = 0
    accuracy: float | None = None


class WeeklyQuestionStats(BaseModel):
    """本周新增错题与好题。"""

    wrong_added: int = 0
    good_added: int = 0


class WeeklyGradeStats(BaseModel):
    """本周录入成绩数量与最新加权均分。"""

    grades_recorded: int = 0
    latest_weighted_average: float | None = None


class WeeklyGoalItemIn(BaseModel):
    """用户确认的一项目标；量化指标由真实周报计算，自定义目标由本人勾选。"""

    id: str = Field(min_length=1, max_length=64)
    type: Literal["ddl_completed", "focus_minutes", "review_count", "custom"]
    title: str = Field(min_length=1, max_length=80)
    target: int = Field(default=1, ge=1, le=10000)
    done: bool = False

    @field_validator("title")
    @classmethod
    def normalize_title(cls, value: str) -> str:
        """标题只允许单行短文本，避免把聊天正文写进目标。"""
        text = " ".join(value.split())
        if not text:
            raise ValueError("目标标题不能为空")
        return text


class WeeklyGoalItemOut(WeeklyGoalItemIn):
    """目标及截至当前的真实进度。"""

    current: int = 0
    completed: bool = False
    progress: float = 0


class WeeklyGoalsSave(BaseModel):
    """保存一周目标；confirmed=false 可仅保存草稿。"""

    goals: list[WeeklyGoalItemIn] = Field(default_factory=list, max_length=6)
    confirmed: bool = False
    reflection: str = Field(default="", max_length=500)

    @field_validator("reflection")
    @classmethod
    def normalize_reflection(cls, value: str) -> str:
        """压缩复盘中的多余空白，保留学生自己的简短总结。"""
        return value.strip()


class WeeklyGoalsOut(BaseModel):
    """某周目标及完成汇总。"""

    week_start: date
    week_end: date
    confirmed_at: str | None = None
    reflection: str = ""
    goals: list[WeeklyGoalItemOut] = Field(default_factory=list)
    completed_count: int = 0
    total_count: int = 0


class WeeklyReportOut(BaseModel):
    """确定性周报；不包含排名、同学对比或模型虚构评价。"""

    week_start: date
    week_end: date
    timezone: str = "Asia/Shanghai"
    ddl: WeeklyDdlStats
    focus: WeeklyFocusStats
    review: WeeklyReviewStats
    questions: WeeklyQuestionStats
    grades: WeeklyGradeStats
    summary: str
