"""全局搜索 HTTP 接口。"""

from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Query

from app.core.database import get_db
from app.core.deps import CurrentUser, PageParams
from app.core.errors import AppError
from app.core.responses import Page, PageMeta
from app.modules.search import service
from app.modules.search.schemas import SearchResultOut

router = APIRouter(prefix="/search", tags=["全局搜索"])


@router.get(
    "", response_model=Page[SearchResultOut], summary="搜索本人课程、资料、通知、待办和纪要"
)
async def global_search(
    user: CurrentUser,
    page: PageParams,
    q: Annotated[str, Query(min_length=2, max_length=100)],
    type: Literal[
        "all",
        "course",
        "material",
        "notice",
        "notification",
        "ddl",
        "minute",
        "exam",
        "review_card",
        "question",
        "file_job",
    ] = "all",
    db=Depends(get_db),
):
    """关键词至少 2 个字符；所有结果强制按当前用户过滤。"""
    keyword = q.strip()
    if len(keyword) < 2:
        raise AppError("SEARCH_QUERY_TOO_SHORT", "搜索关键词至少 2 个字符", 422)
    items, total = await service.search_all(db, user.id, keyword, type, page.page_size, page.offset)
    return Page(
        items=items,
        meta=PageMeta(page=page.page, page_size=page.page_size, total=total),
    )
