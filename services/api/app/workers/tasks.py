"""可重试的后台任务。外部 AI 失败由 ARQ 重试；业务校验错误不重复执行。"""

import uuid
from datetime import timedelta

import structlog
from arq import cron
from sqlalchemy import select

from app.core.database import SessionFactory
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.account import WebPushSubscription
from app.models.notification import Notification
from app.models.recording import Recording
from app.models.user import DeviceToken
from app.modules.recording import service as recording_service
from app.services.push import send_notification_push

logger = structlog.get_logger(__name__)


async def generate_minute_task(ctx, recording_id: str, user_id: str) -> dict:
    """异步生成纪要；结果写入 minutes，客户端轮询录音或纪要接口。"""
    async with SessionFactory() as db:
        try:
            recording = await db.get(Recording, uuid.UUID(recording_id))
            if recording is None:
                return {"status": "rejected", "code": "RECORDING_NOT_FOUND"}
            await recording_service.ensure_ai_processing_consent(db, recording)
            minute = await recording_service.generate_minute(
                db, uuid.UUID(user_id), uuid.UUID(recording_id)
            )
            return {"status": minute.status, "minute_id": str(minute.id)}
        except AppError as exc:
            if exc.status_code < 500:
                logger.info("minute_task_rejected", recording_id=recording_id, code=exc.code)
                return {"status": "rejected", "code": exc.code}
            raise


async def parse_material_task(ctx, material_id: str, user_id: str) -> dict:
    """解析课件并建立向量索引；无文本、格式不支持等业务失败不反复重试。"""
    from app.modules.material.service import parse_material

    async with SessionFactory() as db:
        try:
            material = await parse_material(db, uuid.UUID(material_id), uuid.UUID(user_id))
            return {"status": material.parse_status, "chunk_count": material.chunk_count}
        except AppError as exc:
            if exc.status_code < 500:
                logger.info("material_parse_rejected", material_id=material_id, code=exc.code)
                return {"status": "rejected", "code": exc.code}
            raise


async def transcribe_audio_task(
    ctx, recording_id: str, user_id: str, force: bool = False, auto_minute: bool = False
) -> dict:
    """课后 ASR 任务；成功后按用户选择串联纪要，供应商临时故障由 ARQ 重试。"""
    from app.modules.recording.batch_asr import run_transcription
    from app.services.queue import enqueue_job

    async with SessionFactory() as db:
        try:
            recording = await db.get(Recording, uuid.UUID(recording_id))
            if recording is None or str(recording.user_id) != user_id:
                return {"status": "rejected", "code": "RECORDING_NOT_FOUND"}
            await recording_service.ensure_ai_processing_consent(db, recording)
            recording = await run_transcription(
                db, uuid.UUID(recording_id), uuid.UUID(user_id), force=force
            )
            if auto_minute and recording.asr_status == "completed" and recording.purpose == "class":
                await enqueue_job("generate_minute_task", recording_id, user_id)
            return {"status": recording.asr_status, "recording_id": recording_id}
        except AppError as exc:
            if exc.status_code < 500:
                logger.info("asr_task_rejected", recording_id=recording_id, code=exc.code)
                return {"status": "rejected", "code": exc.code}
            raise


async def send_push_task(ctx, notification_id: str) -> dict:
    """向该用户全部有效设备发送应用外推送，并更新通知状态。"""
    async with SessionFactory() as db:
        notification = await db.get(Notification, uuid.UUID(notification_id))
        if notification is None or notification.status in {"delivered", "failed"}:
            return {"status": "ignored"}
        devices = list(
            await db.scalars(
                select(DeviceToken).where(
                    DeviceToken.user_id == notification.user_id, DeviceToken.active.is_(True)
                )
            )
        )
        subscriptions = list(
            await db.scalars(
                select(WebPushSubscription).where(
                    WebPushSubscription.user_id == notification.user_id
                )
            )
        )
        app_result = await send_notification_push(notification, devices)
        web_result = {"status": "skipped", "error": None}
        if subscriptions:
            from app.modules.notification.webpush import send_web_push

            web_result = await send_web_push(db, notification, subscriptions)
        # 任一通道受理即标记 sent；厂商“已受理”不等于 delivered。
        if app_result.get("provider_message_id"):
            notification.provider_message_id = app_result["provider_message_id"]
        if app_result["status"] == "sent" or web_result["status"] == "sent":
            notification.status = "sent"
            notification.sent_at = now_utc()
        elif app_result["status"] == "skipped" and web_result["status"] == "skipped":
            notification.status = "skipped"
        else:
            notification.status = "failed"
        errors = [item.get("error") for item in (app_result, web_result) if item.get("error")]
        if errors:
            notification.push_error = " | ".join(errors)[:500]
        await db.commit()
        return {"app": app_result, "web": web_result, "status": notification.status}


async def scan_reminders_task(ctx) -> dict:
    """每分钟扫描确定性提醒，并补偿仍处于 queued 的推送任务。"""
    from app.modules.notification.scheduler import scan_and_notify

    async with SessionFactory() as db:
        counts = await scan_and_notify(db)
        from app.modules.notification.scheduler import scan_review_and_weekly_notifications

        counts.update(await scan_review_and_weekly_notifications(db))
        stale = list(
            await db.scalars(
                select(Notification).where(
                    Notification.status == "queued",
                    Notification.channel == "push",
                    Notification.created_at <= now_utc() - timedelta(minutes=2),
                )
            )
        )
    for notification in stale:
        await send_push_task(ctx, str(notification.id))
    counts["push_requeued"] = len(stale)
    logger.info("reminder_scan_completed", **counts)
    return counts


async def morning_briefing_task(ctx) -> dict:
    """每天本地 07:30 为有课或有待办的用户生成今日简报。"""
    from app.modules.notification.scheduler import send_morning_briefings

    async with SessionFactory() as db:
        count = await send_morning_briefings(db)
    return {"created": count}


async def cleanup_audio_task(ctx) -> dict:
    """清理过期音频与文件工具结果；数据库文字/任务元数据按各自策略保留。"""
    from app.workers.file_tasks import cleanup_expired_file_jobs
    from app.workers.main import cleanup_expired_audio

    async with SessionFactory() as db:
        count = await cleanup_expired_audio(db)
        file_result = await cleanup_expired_file_jobs()
    return {"audio": count, "files": file_result}


# 所有 cron 都按 Asia/Shanghai 解释，避免服务器 UTC 导致深夜推送。
CRON_JOBS = [
    cron(scan_reminders_task, minute=set(range(60)), unique=True, timeout=120),
    cron(morning_briefing_task, hour=7, minute=30, unique=True, timeout=300),
    cron(cleanup_audio_task, hour=3, minute=20, unique=True, timeout=600),
]
