"""学习计划创建、确认、状态流转与实际用时汇总。"""

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import local_today, now_utc
from app.models.ddl import Ddl
from app.models.study import StudyPlan, StudyPlanItem, TaskSubtask
from app.schemas.study import PlanCreate, PlanItemUpdate


async def serialize_plan(db: AsyncSession, plan: StudyPlan) -> StudyPlan:
    """加载计划项并按位置排序，返回带 items 的 ORM 对象。"""
    items = list(
        await db.scalars(
            select(StudyPlanItem)
            .where(StudyPlanItem.plan_id == plan.id, StudyPlanItem.user_id == plan.user_id)
            .order_by(StudyPlanItem.position, StudyPlanItem.created_at)
        )
    )
    plan.items = items
    return plan


async def get_plan(db, user_id, plan_id) -> StudyPlan:
    """读取本人计划及条目；他人计划统一 404。"""
    plan = await get_owned_or_404(db, StudyPlan, plan_id, user_id)
    return await serialize_plan(db, plan)


async def create_plan(db, user_id, data: PlanCreate) -> StudyPlan:
    """创建计划并校验所有关联任务归属，标题优先使用用户输入或真实任务标题。"""
    plan = StudyPlan(
        user_id=user_id,
        plan_date=data.plan_date or local_today(),
        title=data.title,
        available_minutes=data.available_minutes,
        status="draft",
    )
    db.add(plan)
    await db.flush()
    for position, item in enumerate(data.items):
        title = item.title
        if item.subtask_id:
            subtask = await get_owned_or_404(db, TaskSubtask, item.subtask_id, user_id)
            if item.ddl_id and subtask.ddl_id != item.ddl_id:
                raise AppError("PLAN_ITEM_MISMATCH", "子任务不属于指定 DDL", 400)
            title = title or subtask.title
        if item.ddl_id:
            ddl = await get_owned_or_404(db, Ddl, item.ddl_id, user_id)
            title = title or ddl.title
        if not title:
            raise AppError("PLAN_ITEM_TITLE_REQUIRED", "未关联任务时必须填写标题", 400)
        db.add(
            StudyPlanItem(
                plan_id=plan.id,
                user_id=user_id,
                ddl_id=item.ddl_id,
                subtask_id=item.subtask_id,
                title=title,
                position=position,
                estimated_minutes=item.estimated_minutes,
            )
        )
    await db.commit()
    return await get_plan(db, user_id, plan.id)


async def list_plans(db, user_id, plan_date=None, status=None, limit=30) -> list[StudyPlan]:
    """按日期和状态列出计划，最多返回 100 条。"""
    stmt = select(StudyPlan).where(StudyPlan.user_id == user_id)
    if plan_date:
        stmt = stmt.where(StudyPlan.plan_date == plan_date)
    if status:
        stmt = stmt.where(StudyPlan.status == status)
    rows = await db.scalars(
        stmt.order_by(StudyPlan.plan_date.desc(), StudyPlan.created_at.desc()).limit(
            min(limit, 100)
        )
    )
    return [await serialize_plan(db, plan) for plan in rows]


async def confirm_plan(db, user_id, plan_id) -> StudyPlan:
    """确认计划；重复确认幂等，已完成/归档计划不可重新打开。"""
    plan = await get_owned_or_404(db, StudyPlan, plan_id, user_id)
    if plan.status == "draft":
        plan.status = "confirmed"
        plan.confirmed_at = now_utc()
        await db.commit()
    elif plan.status not in {"confirmed", "completed"}:
        raise AppError("PLAN_STATUS_INVALID", "当前计划状态不能确认", 409)
    return await get_plan(db, user_id, plan_id)


async def update_plan_item(db, user_id, plan_id, item_id, data: PlanItemUpdate) -> StudyPlanItem:
    """更新计划项并同步计划终态；只记录计划完成，不自动完成关联 DDL。"""
    plan = await get_owned_or_404(db, StudyPlan, plan_id, user_id)
    item = await get_owned_or_404(db, StudyPlanItem, item_id, user_id)
    if item.plan_id != plan_id:
        raise AppError("PLAN_ITEM_NOT_FOUND", "计划项不属于该计划", 404)
    values = data.model_dump(exclude_unset=True)
    status = values.get("status")
    if status == "in_progress":
        item.started_at = item.started_at or now_utc()
    if status == "completed" and item.status != "completed":
        item.completed_at = now_utc()
    elif status and status != "completed":
        item.completed_at = None
    for field, value in values.items():
        setattr(item, field, value)
    await db.flush()

    # 以全部计划项的最新状态为准：完成/跳过都算已处置，重新打开任一项会撤销计划完成态。
    items = list(await db.scalars(select(StudyPlanItem).where(StudyPlanItem.plan_id == plan_id)))
    all_settled = bool(items) and all(item.status in {"completed", "skipped"} for item in items)
    if plan.status in {"confirmed", "in_progress", "completed"}:
        if all_settled:
            if plan.status != "completed":
                plan.status = "completed"
                plan.completed_at = now_utc()
        elif plan.status == "completed" or status in {"pending", "in_progress"}:
            plan.status = "in_progress"
            plan.completed_at = None
    await db.commit()
    await db.refresh(item)
    return item


async def add_focus_seconds(db, session) -> None:
    """把一次专注实际秒数回写到子任务和计划项；由 FocusSession 幂等标记保护。"""
    if session.usage_recorded:
        return
    if session.subtask_id:
        await db.execute(
            update(TaskSubtask)
            .where(TaskSubtask.id == session.subtask_id, TaskSubtask.user_id == session.user_id)
            .values(actual_seconds=TaskSubtask.actual_seconds + session.focus_seconds)
        )
    if session.plan_item_id:
        await db.execute(
            update(StudyPlanItem)
            .where(
                StudyPlanItem.id == session.plan_item_id,
                StudyPlanItem.user_id == session.user_id,
            )
            .values(actual_seconds=StudyPlanItem.actual_seconds + session.focus_seconds)
        )
    session.usage_recorded = True
