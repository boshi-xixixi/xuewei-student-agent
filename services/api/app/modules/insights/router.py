"""学习周报 HTTP 接口。"""

from datetime import date

from fastapi import APIRouter, Depends, Query
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.time import now_utc
from app.modules.insights.weekly import build_weekly_report
from app.modules.insights.weekly_goals import (
    normalize_week_start,
    read_week_goals,
    serialize_week_goals,
    write_week_goals,
)
from app.schemas.insights import WeeklyGoalsOut, WeeklyGoalsSave, WeeklyReportOut

router = APIRouter(prefix="/insights", tags=["学习复盘"])


@router.get("/weekly", response_model=WeeklyReportOut, summary="指定周学习复盘")
async def weekly_report(
    user: CurrentUser,
    week_start: date | None = Query(default=None, description="周内任意日期；自动归一化到周一"),
    db=Depends(get_db),
):
    """返回本人该周确定性聚合；不传周时使用本周。"""
    return await build_weekly_report(db, user.id, week_start)


@router.get("/weekly/goals", response_model=WeeklyGoalsOut, summary="读取某周目标与真实进度")
async def get_weekly_goals(
    user: CurrentUser,
    week_start: date | None = Query(default=None, description="周内任意日期"),
    db: AsyncSession = Depends(get_db),
):
    """目标与周报使用同一个归一化周区间，避免跨周错位。"""
    monday = normalize_week_start(week_start)
    report = await build_weekly_report(db, user.id, monday)
    stored = read_week_goals(user.preferences, monday)
    return serialize_week_goals(stored, report)


@router.put("/weekly/goals", response_model=WeeklyGoalsOut, summary="保存、确认或更新周目标")
async def save_weekly_goals(
    data: WeeklyGoalsSave,
    user: CurrentUser,
    week_start: date | None = Query(default=None, description="周内任意日期"),
    db: AsyncSession = Depends(get_db),
):
    """整份保存目标；确认时间只在首次确认时写入，重复保存不覆盖。"""
    monday = normalize_week_start(week_start)
    stored = read_week_goals(user.preferences, monday)
    previous_confirmed = stored.get("confirmed_at") if stored else None
    confirmed_at = previous_confirmed
    if data.confirmed and not confirmed_at:
        confirmed_at = now_utc().isoformat()
    goals = [item.model_dump() for item in data.goals]
    user.preferences = write_week_goals(
        user.preferences,
        monday,
        goals,
        confirmed_at,
        data.reflection,
    )
    await db.commit()
    report = await build_weekly_report(db, user.id, monday)
    saved = read_week_goals(user.preferences, monday)
    return serialize_week_goals(saved, report)
