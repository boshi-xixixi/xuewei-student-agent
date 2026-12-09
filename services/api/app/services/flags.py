"""系统功能开关读取；缺少记录时使用安全默认值。"""

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.notification import SystemFlag

# 与初始化命令保持一致；registration 默认关闭，其余默认开启。
_DEFAULT_ENABLED = {
    "registration_enabled": False,
    "recording_enabled": True,
    "realtime_transcription_enabled": True,
    "batch_transcription_enabled": True,
    "material_parsing_enabled": True,
    "course_qa_enabled": True,
    "minutes_enabled": True,
    "push_enabled": True,
    "timetable_ai_enabled": True,
    "notice_ai_enabled": True,
}


async def is_enabled(db: AsyncSession, key: str) -> bool:
    """读取单个开关；数据库无记录时回退到代码中的安全默认值。"""
    flag = await db.scalar(select(SystemFlag).where(SystemFlag.key == key))
    if flag is None:
        return _DEFAULT_ENABLED.get(key, False)
    return flag.enabled


async def require_enabled(db: AsyncSession, key: str, error_code: str, message: str) -> None:
    """功能关闭时抛出 403，供 API 和后台任务统一止血。"""
    from app.core.errors import AppError

    if not await is_enabled(db, key):
        raise AppError(error_code, message, 403)
