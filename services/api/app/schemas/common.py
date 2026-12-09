"""Schema 公共基类。"""

from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict


class ORMModel(BaseModel):
    """允许 Pydantic 从 SQLAlchemy 对象读取字段。"""

    model_config = ConfigDict(from_attributes=True)


class TimestampOut(ORMModel):
    """通用创建/更新时间输出。"""

    created_at: datetime
    updated_at: datetime


class IdOut(ORMModel):
    """只返回资源 ID 的响应。"""

    id: UUID
