"""规则、通知中心、反馈与设备令牌契约。"""

import uuid
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field

from app.schemas.common import ORMModel


class NotificationReadBatchRequest(BaseModel):
    """按 ID 批量已读；all=true 时忽略 ids。"""

    ids: list[uuid.UUID] = Field(default_factory=list, max_length=200)
    all: bool = False


class NotificationReadBatchResult(BaseModel):
    """本次实际从未读变为已读的数量。"""

    updated_count: int


class DeviceTokenRequest(BaseModel):
    """注册厂商推送设备令牌。"""

    platform: Literal["ios", "android"]
    token: str = Field(min_length=10, max_length=512)


class NotificationOut(ORMModel):
    """一条提醒或今日流卡片。"""

    id: uuid.UUID
    type: str
    title: str
    body: str
    payload: dict[str, Any]
    channel: str
    priority: int
    status: str
    sent_at: datetime | None
    read_at: datetime | None
    actioned_at: datetime | None
    dismissed_at: datetime | None
    feedback: str | None
    created_at: datetime


class NotificationFeedback(BaseModel):
    """有用/没用反馈，用于计算采纳率和调整规则。"""

    feedback: Literal["useful", "useless"]


class RuleOut(ORMModel):
    """用户可见的提醒规则。"""

    id: uuid.UUID
    name: str
    trigger_type: str
    condition: dict[str, Any]
    action: str
    channel: str
    priority: int
    cooldown_min: int
    quiet_override: bool
    enabled: bool


class RuleUpdate(BaseModel):
    """用户只能调整自己规则的开关、渠道、优先级和冷却。"""

    enabled: bool | None = None
    channel: Literal["push", "inapp", "silent"] | None = None
    cooldown_min: int | None = Field(default=None, ge=0, le=10080)


class FeedbackCreate(BaseModel):
    """提交产品反馈。"""

    content: str = Field(min_length=2, max_length=5000)
    page: str | None = Field(default=None, max_length=80)
    contact: str | None = Field(default=None, max_length=200)


class FeedbackOut(ORMModel):
    """反馈输出。"""

    id: uuid.UUID
    content: str
    page: str | None
    contact: str | None
    status: str
    admin_note: str | None
    created_at: datetime
