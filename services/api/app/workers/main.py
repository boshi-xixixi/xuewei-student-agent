"""ARQ Worker 启动入口：uv run arq app.workers.main.WorkerSettings。"""

from datetime import timedelta

from arq.connections import RedisSettings
from sqlalchemy import and_, or_, select

from app.core.config import settings
from app.core.time import now_utc
from app.models.recording import Recording
from app.services.object_deletion import (
    enqueue_object_deletions,
    process_pending_object_deletions,
)
from app.workers.file_tasks import cleanup_expired_file_jobs, process_file_job
from app.workers.tasks import (
    CRON_JOBS,
    cleanup_audio_task,
    generate_minute_task,
    morning_briefing_task,
    parse_material_task,
    scan_reminders_task,
    send_push_task,
    transcribe_audio_task,
)


async def startup(ctx) -> None:
    """Worker 启动钩子；数据库会话按任务创建，避免跨事件循环复用。"""
    ctx["started_at"] = now_utc().isoformat()


async def shutdown(ctx) -> None:
    """Worker 停止钩子，当前无需持有共享连接。"""
    return None


async def cleanup_expired_audio(db) -> dict:
    """清除已到保留期的音频，并重试所有待删除对象；文字记录按政策保留。"""
    current_time = now_utc()
    legacy_cutoff = current_time - timedelta(days=settings.audio_retention_days)
    recordings = list(
        await db.scalars(
            select(Recording).where(
                Recording.audio_object_key.is_not(None),
                or_(
                    Recording.retention_expires_at <= current_time,
                    and_(
                        Recording.retention_expires_at.is_(None),
                        Recording.started_at <= legacy_cutoff,
                    ),
                ),
            )
        )
    )
    keys = []
    for recording in recordings:
        keys.append(recording.audio_object_key)
        recording.audio_object_key = None
    await enqueue_object_deletions(db, keys, commit=False)
    await db.commit()
    objects = await process_pending_object_deletions(db)
    return {"audio_cleared": len(recordings), **objects}


class WorkerSettings:
    """ARQ 配置；cron 使用校园本地时区，防止按 UTC 错时提醒。"""

    functions = [
        parse_material_task,
        transcribe_audio_task,
        generate_minute_task,
        send_push_task,
        scan_reminders_task,
        morning_briefing_task,
        cleanup_audio_task,
        process_file_job,
        cleanup_expired_file_jobs,
    ]
    cron_jobs = CRON_JOBS
    on_startup = startup
    on_shutdown = shutdown
    redis_settings = RedisSettings.from_dsn(settings.redis_url)
    timezone = __import__("zoneinfo").ZoneInfo(settings.app_timezone)
    # 单机小内存部署限制并发，避免多个转写/纪要/音频合并任务同时占用过多内存。
    max_jobs = 2
    job_timeout = 300
    max_tries = 3
    retry_jobs = True
