"""维护状态与错误日志的脱敏写入、聚合查询。"""

from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.time import now_utc
from app.models.notification import SystemFlag
from app.models.ops import ErrorLog

MAINTENANCE_KEY = "maintenance_enabled"
DEFAULT_MAINTENANCE_MESSAGE = "学委正在进行短暂维护，已保存的学习数据不受影响，请稍后再试。"


_MAINTENANCE_CACHE: tuple[float, bool, str] | None = None
_MAINTENANCE_TTL_SECONDS = 5.0


def invalidate_maintenance_cache() -> None:
    """管理员更新后清空当前进程缓存；其他进程最多等待短 TTL。"""
    global _MAINTENANCE_CACHE
    _MAINTENANCE_CACHE = None


async def get_maintenance(db: AsyncSession, use_cache: bool = False) -> tuple[bool, str]:
    """读取维护开关和公告；中间件使用短缓存，管理端读取最新值。"""
    import time

    global _MAINTENANCE_CACHE
    now = time.monotonic()
    if use_cache and _MAINTENANCE_CACHE and _MAINTENANCE_CACHE[0] > now:
        return _MAINTENANCE_CACHE[1], _MAINTENANCE_CACHE[2]
    flag = await db.scalar(select(SystemFlag).where(SystemFlag.key == MAINTENANCE_KEY))
    result = (
        (False, DEFAULT_MAINTENANCE_MESSAGE)
        if flag is None
        else (flag.enabled, flag.message or DEFAULT_MAINTENANCE_MESSAGE)
    )
    if use_cache:
        _MAINTENANCE_CACHE = (now + _MAINTENANCE_TTL_SECONDS, *result)
    return result


async def record_error(
    db: AsyncSession,
    *,
    source: str,
    path: str,
    message: str,
    status_code: int = 500,
    code: str = "INTERNAL_ERROR",
    method: str | None = None,
    error_type: str | None = None,
    request_id: str | None = None,
    platform: str = "server",
    user_id=None,
) -> None:
    """写入一条错误元数据；调用方使用独立会话，不能影响原业务事务。"""
    safe_path = (path or "/")[:300]
    safe_message = " ".join((message or "")[:500].split())
    db.add(
        ErrorLog(
            source=source,
            path=safe_path,
            message=safe_message,
            status_code=status_code,
            code=code[:80],
            method=(method or None) and method[:10],
            error_type=(error_type or None) and error_type[:120],
            request_id=(request_id or None) and request_id[:64],
            platform=platform[:30],
            user_id=user_id,
        )
    )
    await db.commit()


async def error_summary(db: AsyncSession, days: int) -> dict:
    """按天、来源、状态和路径聚合错误，只返回排障元数据。"""
    since = now_utc() - timedelta(days=days)
    base = select(ErrorLog).where(ErrorLog.created_at >= since)
    total = await db.scalar(select(func.count()).select_from(base.subquery())) or 0
    server = (
        await db.scalar(
            select(func.count(ErrorLog.id)).where(
                ErrorLog.created_at >= since, ErrorLog.source == "server"
            )
        )
        or 0
    )
    client = total - server
    status_rows = await db.execute(
        select(ErrorLog.status_code, func.count(ErrorLog.id))
        .where(ErrorLog.created_at >= since)
        .group_by(ErrorLog.status_code)
        .order_by(func.count(ErrorLog.id).desc())
        .limit(8)
    )
    path_rows = await db.execute(
        select(ErrorLog.path, func.count(ErrorLog.id))
        .where(ErrorLog.created_at >= since)
        .group_by(ErrorLog.path)
        .order_by(func.count(ErrorLog.id).desc())
        .limit(8)
    )
    day_rows = await db.execute(
        select(func.date(ErrorLog.created_at), ErrorLog.source, func.count(ErrorLog.id))
        .where(ErrorLog.created_at >= since)
        .group_by(func.date(ErrorLog.created_at), ErrorLog.source)
        .order_by(func.date(ErrorLog.created_at))
    )
    daily: dict[str, dict] = {}
    for day, source, count in day_rows.all():
        key = day.isoformat() if hasattr(day, "isoformat") else str(day)
        item = daily.setdefault(key, {"date": key, "server": 0, "client": 0})
        item[source if source in {"server", "client"} else "server"] += count
    return {
        "window_days": days,
        "total": total,
        "server_errors": server,
        "client_errors": client,
        "status_counts": [{"status_code": code, "count": count} for code, count in status_rows],
        "top_paths": [{"path": path, "count": count} for path, count in path_rows],
        "daily": list(daily.values()),
    }
