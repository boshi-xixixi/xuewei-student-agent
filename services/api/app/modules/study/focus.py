"""专注会话状态机与按本地周统计。"""

from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import day_bounds, local_today, now_utc
from app.models.academic import Course
from app.models.ddl import Ddl
from app.models.study import FocusSession, StudyPlanItem, TaskSubtask
from app.modules.study.plans import add_focus_seconds

MAX_SESSION_SECONDS = 6 * 3600


async def _validate_links(db, user_id, data) -> None:
    """校验专注关联资源均属于当前用户，且子任务/计划项匹配。"""
    if data.ddl_id:
        await get_owned_or_404(db, Ddl, data.ddl_id, user_id)
    if data.course_id:
        await get_owned_or_404(db, Course, data.course_id, user_id)
    if data.subtask_id:
        subtask = await get_owned_or_404(db, TaskSubtask, data.subtask_id, user_id)
        if data.ddl_id and subtask.ddl_id != data.ddl_id:
            raise AppError("FOCUS_LINK_MISMATCH", "子任务不属于指定 DDL", 400)
    if data.plan_item_id:
        item = await get_owned_or_404(db, StudyPlanItem, data.plan_item_id, user_id)
        if data.subtask_id and item.subtask_id != data.subtask_id:
            raise AppError("FOCUS_LINK_MISMATCH", "计划项与子任务不一致", 400)
        if data.ddl_id and item.ddl_id and item.ddl_id != data.ddl_id:
            raise AppError("FOCUS_LINK_MISMATCH", "计划项与 DDL 不一致", 400)


async def start_focus(db, user_id, data) -> FocusSession:
    """开始专注；相同 client_session_id 重试时返回已有会话。"""
    existing = await db.scalar(
        select(FocusSession).where(
            FocusSession.user_id == user_id,
            FocusSession.client_session_id == data.client_session_id,
        )
    )
    if existing is not None:
        return existing
    await _validate_links(db, user_id, data)
    started_at = data.started_at or now_utc()
    if started_at.tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "started_at 必须包含时区", 422)
    current = now_utc()
    if started_at > current + timedelta(minutes=5) or started_at < current - timedelta(days=1):
        raise AppError("FOCUS_TIME_INVALID", "开始时间超出允许的补传范围", 400)
    session = FocusSession(
        user_id=user_id,
        client_session_id=data.client_session_id,
        ddl_id=data.ddl_id,
        subtask_id=data.subtask_id,
        plan_item_id=data.plan_item_id,
        course_id=data.course_id,
        planned_minutes=data.planned_minutes,
        started_at=started_at,
        last_resumed_at=started_at,
        status="active",
    )
    db.add(session)
    try:
        await db.commit()
    except IntegrityError:
        await db.rollback()
        winner = await db.scalar(
            select(FocusSession).where(
                FocusSession.user_id == user_id,
                FocusSession.client_session_id == data.client_session_id,
            )
        )
        if winner is None:
            raise
        return winner
    await db.refresh(session)
    return session


async def _locked_session(db, user_id, session_id) -> FocusSession:
    """锁定本人专注会话，串行化开始之外的暂停、恢复和结束事件。"""
    session = await db.scalar(
        select(FocusSession)
        .where(FocusSession.id == session_id, FocusSession.user_id == user_id)
        .with_for_update()
    )
    if session is None:
        raise AppError("RESOURCE_NOT_FOUND", "资源不存在", 404)
    return session


async def pause_focus(db, user_id, session_id, at=None) -> FocusSession:
    """暂停并结算当前专注片段；重复暂停幂等返回，终态不可再暂停。"""
    session = await _locked_session(db, user_id, session_id)
    if session.status == "paused":
        return session
    if session.status in {"completed", "abandoned"}:
        raise AppError("FOCUS_STATUS_INVALID", "专注已结束，不能再暂停", 409)
    if session.status != "active" or session.last_resumed_at is None:
        raise AppError("FOCUS_STATUS_INVALID", "只有进行中的专注可以暂停", 409)
    current = at or now_utc()
    _validate_event_time(session.started_at, current)
    if current < session.last_resumed_at:
        raise AppError("FOCUS_EVENT_ORDER_INVALID", "暂停时间不能早于当前片段起点", 400)
    elapsed = max(0, int((current - session.last_resumed_at).total_seconds()))
    session.focus_seconds = min(MAX_SESSION_SECONDS, session.focus_seconds + elapsed)
    session.paused_at = current
    session.last_resumed_at = None
    session.status = "paused"
    await db.commit()
    await db.refresh(session)
    return session


async def resume_focus(db, user_id, session_id, at=None) -> FocusSession:
    """从暂停恢复；重复恢复幂等返回。"""
    session = await _locked_session(db, user_id, session_id)
    if session.status == "active":
        return session
    if session.status in {"completed", "abandoned"}:
        raise AppError("FOCUS_STATUS_INVALID", "专注已结束，不能恢复", 409)
    if session.status != "paused":
        raise AppError("FOCUS_STATUS_INVALID", "只有已暂停的专注可以恢复", 409)
    current = at or now_utc()
    _validate_event_time(session.started_at, current)
    if session.paused_at is not None and current < session.paused_at:
        raise AppError("FOCUS_EVENT_ORDER_INVALID", "恢复时间不能早于暂停时间", 400)
    if session.paused_at is not None:
        session.paused_total_seconds += max(0, int((current - session.paused_at).total_seconds()))
    session.last_resumed_at = current
    session.paused_at = None
    session.status = "active"
    await db.commit()
    await db.refresh(session)
    return session


async def end_focus(db, user_id, session_id, data) -> FocusSession:
    """结束或放弃专注；重复结束返回原记录，用时只回写一次。"""
    # 行锁让并发结束串行化；后一个事务能看到已结束状态和 usage_recorded。
    session = await _locked_session(db, user_id, session_id)
    if session.status in {"completed", "abandoned"}:
        return session
    current = data.at or now_utc()
    _validate_event_time(session.started_at, current)
    if session.status == "active" and session.last_resumed_at and current < session.last_resumed_at:
        raise AppError("FOCUS_EVENT_ORDER_INVALID", "结束时间不能早于当前专注片段起点", 400)
    if session.status == "active" and session.last_resumed_at is not None:
        elapsed = max(0, int((current - session.last_resumed_at).total_seconds()))
        session.focus_seconds += elapsed
    session.focus_seconds = min(MAX_SESSION_SECONDS, session.focus_seconds)
    session.ended_at = current
    session.last_resumed_at = None
    session.paused_at = None
    session.status = "abandoned" if data.abandoned else "completed"
    if data.interruptions is not None:
        session.interruptions = data.interruptions
    await add_focus_seconds(db, session)
    await db.commit()
    await db.refresh(session)
    return session


def _validate_event_time(started_at, event_at) -> None:
    """拒绝无时区、早于开始或明显晚于当前时间的事件。"""
    if event_at.tzinfo is None or started_at.tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "专注时间必须包含时区", 422)
    if event_at < started_at or event_at > now_utc() + timedelta(minutes=5):
        raise AppError("FOCUS_TIME_INVALID", "专注事件时间不合法", 400)


async def list_focus(
    db, user_id, *, day=None, page=1, page_size=20
) -> tuple[list[FocusSession], int]:
    """按开始时间倒序返回专注记录和总数。"""
    conditions = [FocusSession.user_id == user_id]
    if day:
        start, end = day_bounds(day)
        conditions.extend([FocusSession.started_at >= start, FocusSession.started_at < end])
    total = await db.scalar(select(func.count(FocusSession.id)).where(*conditions)) or 0
    rows = await db.scalars(
        select(FocusSession)
        .where(*conditions)
        .order_by(FocusSession.started_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    )
    return list(rows), total


async def focus_stats(db, user_id, period: str) -> dict:
    """聚合今天或本周一至今的专注秒数；周界使用校园时区。"""
    today = local_today()
    start_date = today if period == "today" else today - timedelta(days=today.isoweekday() - 1)
    start, end = day_bounds(start_date)
    if period == "week":
        end = start + timedelta(days=7)
    rows = list(
        await db.scalars(
            select(FocusSession).where(
                FocusSession.user_id == user_id,
                FocusSession.started_at >= start,
                FocusSession.started_at < end,
                FocusSession.status.in_(["completed", "abandoned"]),
            )
        )
    )
    return {
        "period": period,
        "start_date": start_date,
        "end_date": today if period == "today" else start_date + timedelta(days=6),
        "session_count": len(rows),
        "completed_count": sum(row.status == "completed" for row in rows),
        "focus_seconds": sum(row.focus_seconds for row in rows),
        "interruptions": sum(row.interruptions for row in rows),
    }
