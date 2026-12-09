"""DDL 业务与确定性的紧急程度计算。"""

from datetime import datetime

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.academic import Course
from app.models.ddl import Ddl
from app.schemas.ddl import DdlCreate, DdlOut


async def create_ddl(db: AsyncSession, user_id, data: DdlCreate) -> Ddl:
    """创建待办；关联课程必须属于当前用户。"""
    if data.course_id:
        await get_owned_or_404(db, Course, data.course_id, user_id)
    payload = data.model_dump()
    if payload.get("due_at") and payload["due_at"].tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "due_at 必须包含时区")
    ddl = Ddl(user_id=user_id, **payload)
    db.add(ddl)
    await db.commit()
    await db.refresh(ddl)
    return ddl


async def list_ddls(
    db: AsyncSession,
    user_id,
    status: str | None = "pending",
    course_id=None,
    due_before: datetime | None = None,
    due_after: datetime | None = None,
    limit: int = 100,
) -> list[Ddl]:
    """按状态、课程和截止时间筛选；所有条件都与 user_id 同时使用。"""
    stmt = select(Ddl).where(Ddl.user_id == user_id)
    if status and status != "all":
        stmt = stmt.where(Ddl.status == status)
    if course_id:
        stmt = stmt.where(Ddl.course_id == course_id)
    if due_before:
        stmt = stmt.where(Ddl.due_at <= due_before)
    if due_after:
        stmt = stmt.where(Ddl.due_at >= due_after)
    stmt = stmt.order_by(Ddl.due_at.is_(None), Ddl.due_at, Ddl.created_at).limit(limit)
    return list(await db.scalars(stmt))


async def get_ddl(db: AsyncSession, user_id, ddl_id) -> Ddl:
    """读取本人单条待办；他人或不存在统一由归属校验返回 404。"""
    return await get_owned_or_404(db, Ddl, ddl_id, user_id)


async def update_ddl(db: AsyncSession, user_id, ddl_id, data) -> Ddl:
    """局部更新待办，并同步完成时间。"""
    ddl = await get_owned_or_404(db, Ddl, ddl_id, user_id)
    values = data.model_dump(exclude_unset=True)
    if "course_id" in values and values["course_id"]:
        await get_owned_or_404(db, Course, values["course_id"], user_id)
    if "due_at" in values and values["due_at"] and values["due_at"].tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "due_at 必须包含时区")
    status = values.get("status")
    if status == "completed" and ddl.status != "completed":
        ddl.completed_at = now_utc()
    elif status and status != "completed":
        ddl.completed_at = None
    for field, value in values.items():
        setattr(ddl, field, value)
    await db.commit()
    await db.refresh(ddl)
    return ddl


async def complete_ddl(db: AsyncSession, user_id, ddl_id) -> Ddl:
    """标记完成，重复调用保持幂等。"""
    ddl = await get_owned_or_404(db, Ddl, ddl_id, user_id)
    if ddl.status != "completed":
        ddl.status = "completed"
        ddl.completed_at = now_utc()
        await db.commit()
        await db.refresh(ddl)
    return ddl


async def postpone_ddl(
    db: AsyncSession, user_id, ddl_id, due_at: datetime, reason: str | None
) -> Ddl:
    """延期并记录原截止时间到 extra，供拖延倾向分析。"""
    if due_at.tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "due_at 必须包含时区")
    ddl = await get_owned_or_404(db, Ddl, ddl_id, user_id)
    ddl.extra = {
        **(ddl.extra or {}),
        "previous_due_at": ddl.due_at.isoformat() if ddl.due_at else None,
    }
    ddl.postponed_to = due_at
    ddl.due_at = due_at
    ddl.status = "pending"
    if reason:
        ddl.extra["postpone_reason"] = reason
    await db.commit()
    await db.refresh(ddl)
    return ddl


async def delete_ddl(db: AsyncSession, user_id, ddl_id) -> None:
    """删除手动创建的待办；通知生成的记录建议用 dismiss 保留审计痕迹。"""
    ddl = await get_owned_or_404(db, Ddl, ddl_id, user_id)
    await db.delete(ddl)
    await db.commit()


async def serialize_ddls(
    db: AsyncSession, user_id, ddls: list[Ddl], at: datetime | None = None
) -> list[DdlOut]:
    """批量补充课程名、剩余秒数和紧急程度，避免 N+1 查询。"""
    course_ids = {item.course_id for item in ddls if item.course_id}
    course_names: dict = {}
    if course_ids:
        courses = await db.scalars(
            select(Course).where(Course.user_id == user_id, Course.id.in_(course_ids))
        )
        course_names = {course.id: course.name for course in courses}
    current = at or now_utc()
    result = []
    for ddl in ddls:
        remaining = int((ddl.due_at - current).total_seconds()) if ddl.due_at else None
        urgency = calculate_urgency(ddl, remaining)
        remaining_text = None
        if ddl.status == "completed":
            remaining_text = "已完成"
        elif ddl.status == "postponed":
            remaining_text = "已延期"
        elif ddl.status == "dismissed":
            remaining_text = "已忽略"
        elif ddl.due_at:
            remaining_text = _remaining_text(remaining or 0)
        result.append(
            DdlOut(
                **{
                    field: getattr(ddl, field)
                    for field in DdlOut.model_fields
                    if hasattr(ddl, field)
                },
                course_name=course_names.get(ddl.course_id),
                remaining_seconds=remaining,
                remaining_text=remaining_text,
                is_overdue=bool(
                    ddl.due_at
                    and remaining is not None
                    and remaining < 0
                    and ddl.status == "pending"
                ),
                urgency=urgency,
            )
        )
    return result


def calculate_urgency(ddl: Ddl, remaining: int | None) -> str:
    """按剩余时间和完成状态计算 urgency；硬 DDL 最后一小时才可穿透夜间静音。"""
    if ddl.status != "pending" or remaining is None:
        return "none"
    if remaining < 0:
        return "overdue"
    if remaining <= 3600:
        return "within_1h"
    if remaining <= 86400:
        return "within_24h"
    if remaining <= 259200:
        return "within_72h"
    return "normal"


def _remaining_text(seconds: int) -> str:
    """把秒数转成中文展示文案，不依赖 LLM。"""
    if seconds <= 0:
        return "已截止"
    minutes = max(1, seconds // 60)
    if minutes < 60:
        return f"还剩 {minutes} 分钟"
    hours = minutes // 60
    if hours < 24:
        return f"还剩 {hours} 小时"
    return f"还剩 {hours // 24} 天"
