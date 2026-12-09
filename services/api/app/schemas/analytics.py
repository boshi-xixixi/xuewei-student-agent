"""埋点上报契约。"""

from datetime import datetime
from typing import Any

from pydantic import BaseModel, Field


class AnalyticsEventInput(BaseModel):
    """单条事件；props 不放正文、密码、令牌或音频内容。"""

    name: str = Field(min_length=2, max_length=80, pattern="^[a-z][a-z0-9_]+$")
    props: dict[str, Any] = Field(default_factory=dict)
    platform: str = Field(default="unknown", max_length=20)
    app_version: str | None = Field(default=None, max_length=40)
    session_id: str | None = Field(default=None, max_length=100)
    ts: datetime | None = None


class AnalyticsBatchRequest(BaseModel):
    """最多 100 条一批，客户端建议满 20 条或 30 秒发送。"""

    events: list[AnalyticsEventInput] = Field(min_length=1, max_length=100)


class AnalyticsBatchResult(BaseModel):
    """接收结果；accepted 可能小于提交数（例如非法时间被忽略）。"""

    accepted: int
