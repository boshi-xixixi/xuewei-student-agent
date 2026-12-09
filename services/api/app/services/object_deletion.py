"""可靠对象删除队列：先持久化对象键，再由接口或 Worker 尝试删除。"""

from sqlalchemy import select

from app.core.time import now_utc
from app.models.legal import PendingObjectDeletion
from app.services.storage import get_storage


async def enqueue_object_deletions(db, object_keys, user_id=None, *, commit: bool = False) -> int:
    """把去重后的对象键写入待删除表；可与业务删除在同一事务提交。"""
    unique_keys = {key for key in object_keys if key}
    if not unique_keys:
        return 0
    existing = set(
        await db.scalars(
            select(PendingObjectDeletion.object_key).where(
                PendingObjectDeletion.object_key.in_(unique_keys)
            )
        )
    )
    for key in sorted(unique_keys - existing):
        db.add(PendingObjectDeletion(object_key=key, user_id=user_id, status="pending"))
    if commit:
        await db.commit()
    return len(unique_keys - existing)


async def process_pending_object_deletions(db, limit: int = 100) -> dict:
    """重试待删除对象；成功才移除记录，失败保留错误并累计次数。"""
    rows = list(
        await db.scalars(
            select(PendingObjectDeletion)
            .where(PendingObjectDeletion.status.in_(["pending", "failed"]))
            .order_by(PendingObjectDeletion.created_at)
            .limit(limit)
        )
    )
    storage = get_storage()
    deleted = 0
    failed = 0
    for row in rows:
        row.attempts += 1
        row.last_attempt_at = now_utc()
        try:
            await storage.delete_file(row.object_key)
            await db.delete(row)
            deleted += 1
        except Exception as exc:  # 单个对象失败不能阻断整批清理
            row.status = "failed"
            row.last_error = str(exc)[:500]
            failed += 1
        await db.commit()
    return {"processed": len(rows), "deleted": deleted, "failed": failed}
