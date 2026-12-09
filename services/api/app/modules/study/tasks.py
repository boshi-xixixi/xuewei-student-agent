"""DDL 子任务业务与 AI 候选确认。"""

from sqlalchemy import select

from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.study import TaskSubtask
from app.schemas.study import SubtaskCreate, SubtaskUpdate


async def list_subtasks(db, user_id, ddl_id) -> list[TaskSubtask]:
    """按位置返回 DDL 子任务；DDL 本身由调用方先校验归属。"""
    rows = await db.scalars(
        select(TaskSubtask)
        .where(TaskSubtask.user_id == user_id, TaskSubtask.ddl_id == ddl_id)
        .order_by(TaskSubtask.position, TaskSubtask.created_at)
    )
    return list(rows)


async def create_subtask(
    db, user_id, ddl_id, data: SubtaskCreate, *, source: str = "manual"
) -> TaskSubtask:
    """创建子任务，AI 来源仅在用户确认候选后使用。"""
    values = data.model_dump()
    subtask = TaskSubtask(user_id=user_id, ddl_id=ddl_id, source=source, **values)
    db.add(subtask)
    await db.commit()
    await db.refresh(subtask)
    return subtask


async def update_subtask(db, user_id, subtask_id, data: SubtaskUpdate) -> TaskSubtask:
    """更新子任务状态；完成时间只在首次完成时写入。"""
    subtask = await get_owned_or_404(db, TaskSubtask, subtask_id, user_id)
    values = data.model_dump(exclude_unset=True)
    new_status = values.get("status")
    if new_status == "completed" and subtask.status != "completed":
        subtask.completed_at = now_utc()
    elif new_status and new_status != "completed":
        subtask.completed_at = None
    for field, value in values.items():
        setattr(subtask, field, value)
    await db.commit()
    await db.refresh(subtask)
    return subtask


async def delete_subtask(db, user_id, subtask_id) -> None:
    """删除本人子任务；历史计划项保留标题快照。"""
    subtask = await get_owned_or_404(db, TaskSubtask, subtask_id, user_id)
    await db.delete(subtask)
    await db.commit()


async def reorder_subtasks(db, user_id, ddl_id, ordered_ids) -> list[TaskSubtask]:
    """按客户端给定顺序重排，拒绝缺失或属于其他 DDL 的 ID。"""
    rows = await list_subtasks(db, user_id, ddl_id)
    by_id = {row.id: row for row in rows}
    if len(ordered_ids) != len(set(ordered_ids)) or set(ordered_ids) != set(by_id):
        raise AppError("SUBTASK_ORDER_INVALID", "排序列表必须包含该 DDL 的全部子任务", 400)
    for position, subtask_id in enumerate(ordered_ids):
        by_id[subtask_id].position = position
    await db.commit()
    return [by_id[item_id] for item_id in ordered_ids]
