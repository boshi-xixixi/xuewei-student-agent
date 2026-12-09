"""通用响应模型与分页结构。"""

from typing import TypeVar

from pydantic import BaseModel, Field

T = TypeVar("T")


class PageMeta(BaseModel):
    """分页元信息。"""

    page: int = Field(ge=1)
    page_size: int = Field(ge=1, le=100)
    total: int = Field(ge=0)


class Page[T](BaseModel):
    """统一分页响应；列表接口避免直接返回裸数组。"""

    items: list[T]
    meta: PageMeta


class OkResponse[T](BaseModel):
    """简单成功响应，用于无返回内容的操作。"""

    ok: bool = True
    data: T | None = None
