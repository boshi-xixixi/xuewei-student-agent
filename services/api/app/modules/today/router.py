"""今日流路由。"""

from fastapi import APIRouter, Depends

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.modules.today.service import get_today
from app.schemas.today import TodayResponse

router = APIRouter(prefix="/today", tags=["今日流"])


@router.get("", response_model=TodayResponse, summary="获取今日聚合页")
async def today(user: CurrentUser, db=Depends(get_db)):
    """一次返回教学周、课程、待办、提醒和待确认数量；首屏只需调用这一个接口。"""
    return await get_today(db, user)
