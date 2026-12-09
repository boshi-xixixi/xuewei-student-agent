"""子任务、学习计划、今晚建议与专注会话契约。"""

import uuid
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field, model_validator

from app.schemas.common import ORMModel


class SubtaskCreate(BaseModel):
    """创建子任务；预计耗时用于今晚排序。"""

    title: str = Field(min_length=1, max_length=300)
    position: int = Field(default=0, ge=0, le=10000)
    estimated_minutes: int | None = Field(default=None, ge=1, le=600)
    evidence: str | None = Field(default=None, max_length=2000)


class SubtaskUpdate(BaseModel):
    """局部更新子任务，不允许修改所属 DDL 或用户。"""

    title: str | None = Field(default=None, min_length=1, max_length=300)
    status: Literal["pending", "completed", "dismissed"] | None = None
    position: int | None = Field(default=None, ge=0, le=10000)
    estimated_minutes: int | None = Field(default=None, ge=1, le=600)


class SubtaskOut(ORMModel):
    """子任务及实际专注秒数。"""

    id: uuid.UUID
    ddl_id: uuid.UUID
    title: str
    status: str
    position: int
    estimated_minutes: int | None
    actual_seconds: int
    completed_at: datetime | None
    source: str
    evidence: str | None
    created_at: datetime


class ReorderSubtasksRequest(BaseModel):
    """按给定 ID 顺序批量重排；服务端会校验全部 ID 属于该 DDL。"""

    ordered_ids: list[uuid.UUID] = Field(min_length=1, max_length=200)


class AITaskBreakdownRequest(BaseModel):
    """请求 AI 拆解 DDL；只返回候选，不直接写正式任务。"""

    max_items: int = Field(default=5, ge=2, le=8)
    use_course_context: bool = True


class AITaskCandidate(BaseModel):
    """AI 生成的子任务候选及依据。"""

    title: str
    estimated_minutes: int = Field(ge=1, le=600)
    evidence: str


class AITaskBreakdownResponse(BaseModel):
    """候选列表；用户确认后才调用批量创建接口。"""

    ddl_id: uuid.UUID
    candidates: list[AITaskCandidate]
    model: str | None = None


class ConfirmAICandidatesRequest(BaseModel):
    """确认一条或多条 AI 候选；evidence 随正式子任务保存。"""

    candidates: list[AITaskCandidate] = Field(min_length=1, max_length=8)


class TonightRequest(BaseModel):
    """今晚建议的可用时间和最大任务数。"""

    available_minutes: int = Field(default=120, ge=15, le=600)
    limit: int = Field(default=8, ge=1, le=20)
    at: datetime | None = None


class TonightItem(BaseModel):
    """一个可解释的排序候选，score 仅用于展示和调试。"""

    ddl_id: uuid.UUID
    subtask_id: uuid.UUID | None = None
    title: str
    course_id: uuid.UUID | None = None
    due_at: datetime | None = None
    estimated_minutes: int
    score: int
    reasons: list[str] = Field(default_factory=list)


class TonightResponse(BaseModel):
    """确定性今晚排序结果。"""

    date: date
    available_minutes: int
    items: list[TonightItem]
    deferred_count: int = 0
    rule_version: str = "tonight-v1"


class PlanItemCreate(BaseModel):
    """计划项可引用已有 DDL/子任务，也可保存纯标题快照。"""

    ddl_id: uuid.UUID | None = None
    subtask_id: uuid.UUID | None = None
    title: str | None = Field(default=None, max_length=300)
    estimated_minutes: int = Field(default=25, ge=1, le=600)


class PlanCreate(BaseModel):
    """创建学习计划；可从今晚建议生成 draft。"""

    plan_date: date | None = None
    title: str = Field(default="今晚学习计划", min_length=1, max_length=200)
    available_minutes: int = Field(default=120, ge=15, le=600)
    items: list[PlanItemCreate] = Field(default_factory=list, max_length=30)


class PlanItemUpdate(BaseModel):
    """更新计划项状态或预计耗时。"""

    status: Literal["pending", "in_progress", "completed", "skipped"] | None = None
    estimated_minutes: int | None = Field(default=None, ge=1, le=600)
    position: int | None = Field(default=None, ge=0, le=10000)


class PlanItemOut(ORMModel):
    """计划项输出。"""

    id: uuid.UUID
    plan_id: uuid.UUID
    ddl_id: uuid.UUID | None
    subtask_id: uuid.UUID | None
    title: str
    position: int
    estimated_minutes: int
    actual_seconds: int
    status: str
    score: int
    reasons: list[str]
    started_at: datetime | None
    completed_at: datetime | None


class PlanOut(ORMModel):
    """计划及有序条目。"""

    id: uuid.UUID
    plan_date: date
    title: str
    status: str
    available_minutes: int
    confirmed_at: datetime | None
    completed_at: datetime | None
    items: list[PlanItemOut] = Field(default_factory=list)
    created_at: datetime


class FocusStartRequest(BaseModel):
    """开始专注；client_session_id 用于幂等重试。"""

    client_session_id: str = Field(min_length=8, max_length=120)
    planned_minutes: int = Field(default=25, ge=1, le=180)
    ddl_id: uuid.UUID | None = None
    subtask_id: uuid.UUID | None = None
    plan_item_id: uuid.UUID | None = None
    course_id: uuid.UUID | None = None
    started_at: datetime | None = None


class FocusPauseRequest(BaseModel):
    """暂停时间；离线补传可显式指定发生时间。"""

    at: datetime | None = None


class FocusResumeRequest(BaseModel):
    """恢复时间。"""

    at: datetime | None = None


class FocusEndRequest(BaseModel):
    """结束或放弃；结束时可补报中断次数。"""

    at: datetime | None = None
    interruptions: int | None = Field(default=None, ge=0, le=1000)
    abandoned: bool = False
    client_end_id: str | None = Field(default=None, max_length=120)


class FocusOut(ORMModel):
    """专注会话输出；暂停中的 focus_seconds 为最近一次结算值。"""

    id: uuid.UUID
    client_session_id: str
    ddl_id: uuid.UUID | None
    subtask_id: uuid.UUID | None
    plan_item_id: uuid.UUID | None
    course_id: uuid.UUID | None
    status: str
    planned_minutes: int
    focus_seconds: int
    interruptions: int
    started_at: datetime
    # 进行中片段的起点；Web 刷新后据此恢复计时，暂停/结束时为 None。
    last_resumed_at: datetime | None = None
    paused_at: datetime | None
    ended_at: datetime | None
    created_at: datetime


class FocusStatsOut(BaseModel):
    """今日/本周专注汇总。"""

    period: Literal["today", "week"]
    start_date: date
    end_date: date
    session_count: int
    completed_count: int
    focus_seconds: int
    interruptions: int


class FocusListOut(BaseModel):
    """分页专注记录与汇总。"""

    items: list[FocusOut]
    total: int
    page: int
    page_size: int

    @model_validator(mode="after")
    def validate_total(self):
        """保证分页总数不为负数。"""
        self.total = max(0, self.total)
        return self
