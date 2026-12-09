"""实验分流与管理端统计契约。"""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field

ExperimentSource = Literal["auto", "manual", "default"]


class ExperimentConfigOut(BaseModel):
    """移动端实验配置；Web 使用下方仅含 a/b 的窄类型。"""

    key: str
    enabled: bool
    variant: Literal["a", "b", "b_marker"]
    source: ExperimentSource
    manual_override: bool = False


class WebExperimentConfigOut(BaseModel):
    """Web 首页只支持两种布局，避免把移动端马克笔分组暴露给 Web。"""

    key: str
    enabled: bool
    variant: Literal["a", "b"]
    source: ExperimentSource
    manual_override: bool = False


class ExperimentChoiceUpdate(BaseModel):
    """手动预览请求；服务层按具体实验返回稳定的 EXPERIMENT_VARIANT_INVALID。"""

    variant: str | None = None


class WebExperimentChoiceUpdate(BaseModel):
    """Web 手动预览请求；与移动端共用业务校验和错误码。"""

    variant: str | None = None


class ExperimentAdminOut(BaseModel):
    """实验定义与实时配置。"""

    key: str
    name: str
    description: str
    enabled: bool
    traffic_percent: int
    variants: list[str]
    updated_at: datetime


class ExperimentAdminUpdate(BaseModel):
    """管理员只能调整启停和流量；实验变体由代码版本提供。"""

    enabled: bool | None = None
    traffic_percent: int | None = Field(default=None, ge=0, le=100)


class ExperimentVariantStats(BaseModel):
    """单个分组在统计窗口内的真实人数与转化。"""

    variant: str
    assigned_users: int
    exposed_users: int
    converted_users: int
    conversion_rate: float | None = None


class ExperimentStatsOut(BaseModel):
    """实验统计；样本不足时不给显著性或优胜结论。"""

    key: str
    window_days: int
    conversions: list[str]
    totals: list[ExperimentVariantStats]
    note: str
