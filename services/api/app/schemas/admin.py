"""管理端数据契约。"""

import uuid
from datetime import date, datetime
from typing import Any

from pydantic import BaseModel, Field, field_validator

from app.schemas.auth import UserOut, ensure_strong_password
from app.schemas.common import ORMModel


class AdminUserUpdate(BaseModel):
    """管理员修改账号状态、角色和配额。"""

    status: str | None = Field(default=None, pattern="^(active|disabled|deactivated)$")
    deactivation_reason: str | None = Field(default=None, max_length=300)
    role: str | None = Field(default=None, pattern="^(student|admin)$")
    display_name: str | None = Field(default=None, max_length=80)
    daily_recording_minutes: int | None = Field(default=None, ge=0, le=1440)
    daily_push_limit: int | None = Field(default=None, ge=0, le=20)
    quiet_start: str | None = Field(default=None, pattern="^([01]\\d|2[0-3]):[0-5]\\d$")
    quiet_end: str | None = Field(default=None, pattern="^([01]\\d|2[0-3]):[0-5]\\d$")


class AdminUserListItem(UserOut):
    """用户列表项，附今日用量与统计。"""

    today_realtime_seconds: int = 0
    today_batch_seconds: int = 0
    recording_count: int = 0


class AdminUserDetail(AdminUserListItem):
    """用户详情，在列表用量基础上补充课件与待处理反馈数量。"""

    material_count: int = 0
    open_feedback_count: int = 0


class ResetUserPasswordRequest(BaseModel):
    """管理员重置学生密码；响应和审计日志均不得记录明文或哈希。"""

    new_password: str = Field(min_length=8, max_length=128)

    @field_validator("new_password")
    @classmethod
    def validate_new_password_strength(cls, value: str) -> str:
        """复用账号密码强度规则，避免管理员设置弱密码。"""
        return ensure_strong_password(value)


class ResetUserPasswordResult(BaseModel):
    """重置成功的简洁响应。"""

    success: bool = True


class AdminAuditLogOut(ORMModel):
    """管理员审计日志输出；meta 由写入方保证不含敏感凭证。"""

    id: uuid.UUID
    admin_id: uuid.UUID
    action: str
    target_type: str | None
    target_id: str | None
    meta: dict[str, Any]
    request_ip: str | None
    created_at: datetime


class UsageSummary(BaseModel):
    """全局或单人用量总览。"""

    start_date: date
    end_date: date
    realtime_seconds: int
    batch_seconds: int
    llm_input_tokens: int
    llm_output_tokens: int
    asr_cost_estimate: float
    llm_cost_estimate: float


class OverviewMetrics(BaseModel):
    """管理端首屏指标；采纳率优先于 DAU。"""

    active_users_today: int
    active_users_7d: int
    notify_receive: int
    notify_action: int
    adoption_rate: float
    recording_minutes_today: float
    quota_exhausted_users: int
    open_feedback: int
    anomalies: list[dict[str, Any]]


class FlagOut(BaseModel):
    """全局开关。"""

    key: str
    enabled: bool
    description: str | None
    message: str | None = None
    updated_at: datetime


class FlagUpdate(BaseModel):
    """修改全局开关。"""

    enabled: bool


class MaintenanceOut(BaseModel):
    """维护模式状态和学生可见公告。"""

    enabled: bool
    message: str
    updated_at: datetime | None = None


class MaintenancePublicOut(BaseModel):
    """无需登录即可读取的维护状态，不包含管理员更新时间。"""

    enabled: bool
    message: str


class MaintenanceUpdate(BaseModel):
    """更新维护状态；公告长度受限，学生端按纯文本展示。"""

    enabled: bool
    message: str = Field(min_length=1, max_length=500)

    @field_validator("message")
    @classmethod
    def normalize_message(cls, value: str) -> str:
        """折叠多余空白，避免公告撑开学生端布局。"""
        normalized = " ".join(value.split())
        if not normalized:
            raise ValueError("维护公告不能为空")
        return normalized


class ErrorLogOut(ORMModel):
    """脱敏后的单条错误记录。"""

    id: uuid.UUID
    source: str
    status_code: int
    code: str
    method: str | None
    path: str
    error_type: str | None
    message: str
    request_id: str | None
    platform: str
    user_id: uuid.UUID | None
    created_at: datetime


class ErrorStatusCount(BaseModel):
    """按 HTTP 状态码聚合的错误数。"""

    status_code: int
    count: int


class ErrorPathCount(BaseModel):
    """按路径聚合的错误数，不含查询参数。"""

    path: str
    count: int


class ErrorDailyCount(BaseModel):
    """每日服务端与前端错误数。"""

    date: str
    server: int
    client: int


class ErrorSummaryOut(BaseModel):
    """错误看板聚合数据。"""

    window_days: int
    total: int
    server_errors: int
    client_errors: int
    status_counts: list[ErrorStatusCount]
    top_paths: list[ErrorPathCount]
    daily: list[ErrorDailyCount]


class ClientErrorReport(BaseModel):
    """Web 前端错误上报；禁止提交堆栈、请求体或用户正文。"""

    message: str = Field(min_length=1, max_length=500)
    path: str = Field(default="/", max_length=300)
    code: str = Field(default="WEB_RUNTIME_ERROR", max_length=80)
    status_code: int = Field(default=500, ge=400, le=599)
    request_id: str | None = Field(default=None, max_length=64)
    platform: str = Field(default="web-student", max_length=30)

    @field_validator("path")
    @classmethod
    def path_without_query(cls, value: str) -> str:
        """只保留 URL 路径，避免查询串里的搜索词或待办标题进入日志。"""
        return value.split("?", 1)[0].split("#", 1)[0] or "/"


class ExperimentAdminOut(BaseModel):
    """实验定义与配置，供管理端列表和编辑使用。"""

    key: str
    name: str
    description: str
    enabled: bool
    traffic_percent: int
    variants: list[str]
    updated_at: datetime


class ExperimentAdminUpdate(BaseModel):
    """管理员调整实验状态和流量。"""

    enabled: bool | None = None
    traffic_percent: int | None = Field(default=None, ge=0, le=100)


class ExperimentVariantStatsOut(BaseModel):
    """单个变体的分组、曝光和转化人数。"""

    variant: str
    assigned_users: int
    exposed_users: int
    converted_users: int
    conversion_rate: float | None = None


class ExperimentStatsOut(BaseModel):
    """近 N 日实验统计；不提供显著性或优胜结论。"""

    key: str
    window_days: int
    conversions: list[str]
    totals: list[ExperimentVariantStatsOut]
    note: str


class AdminEventOut(BaseModel):
    """事件浏览记录。"""

    id: int
    user_id: uuid.UUID | None
    name: str
    props: dict[str, Any]
    platform: str
    app_version: str | None
    session_id: str | None
    ts: datetime


class FeedbackAdminUpdate(BaseModel):
    """处理用户反馈。"""

    status: str = Field(pattern="^(open|processing|resolved|closed)$")
    admin_note: str | None = None
