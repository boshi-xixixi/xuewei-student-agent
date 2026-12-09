"""厂商推送回执入口与状态更新。

支持极光文档所述 HTTP Basic（appKey:masterSecret），也保留共享密钥
HMAC-SHA256 供网关使用。具体回执事件字段仍需以极光提供的明细样例核对。
"""

import base64
import hashlib
import hmac
import uuid

from fastapi import APIRouter, Depends, Header, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.database import get_db
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.notification import Notification

router = APIRouter(prefix="/push/receipts", tags=["推送回执"])


def verify_receipt_signature(
    raw_body: bytes,
    timestamp: str | None,
    signature: str | None,
    authorization: str | None = None,
) -> None:
    """优先校验极光 HTTP Basic，其次校验网关 HMAC；都未配置时拒绝回调。"""
    if authorization and authorization.lower().startswith("basic "):
        if not settings.jpush_app_key or not settings.jpush_master_secret:
            raise AppError("RECEIPT_NOT_CONFIGURED", "极光回执鉴权尚未配置", 503)
        expected = base64.b64encode(
            f"{settings.jpush_app_key}:{settings.jpush_master_secret}".encode()
        ).decode("ascii")
        supplied = authorization.split(" ", 1)[1].strip()
        if not hmac.compare_digest(expected, supplied):
            raise AppError("RECEIPT_SIGNATURE_INVALID", "极光回执鉴权失败", 401)
        return

    if not settings.jpush_receipt_secret:
        raise AppError("RECEIPT_NOT_CONFIGURED", "推送回执尚未配置", 503)
    if not timestamp or not signature:
        raise AppError("RECEIPT_SIGNATURE_REQUIRED", "缺少回执签名头", 401)
    try:
        timestamp_value = int(timestamp)
    except ValueError as exc:
        raise AppError("RECEIPT_SIGNATURE_INVALID", "回执时间戳无效", 401) from exc
    if abs(int(now_utc().timestamp()) - timestamp_value) > 300:
        raise AppError("RECEIPT_TIMESTAMP_EXPIRED", "回执时间戳已过期", 401)
    expected = hmac.new(
        settings.jpush_receipt_secret.encode("utf-8"),
        timestamp.encode("ascii") + b"." + raw_body,
        hashlib.sha256,
    ).hexdigest()
    supplied = signature.removeprefix("sha256=")
    if not hmac.compare_digest(expected, supplied):
        raise AppError("RECEIPT_SIGNATURE_INVALID", "回执签名校验失败", 401)


@router.post("/jpush", summary="推送送达回执（需按实际厂商规则联调）")
async def jpush_receipt(
    request: Request,
    x_timestamp: str | None = Header(default=None, alias="X-Timestamp"),
    x_signature: str | None = Header(default=None, alias="X-Signature"),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
):
    """根据 notification_id/msgid 更新 delivered/failed；重复回执保持幂等。"""
    raw_body = await request.body()
    verify_receipt_signature(raw_body, x_timestamp, x_signature, authorization)
    try:
        payload = await request.json()
    except Exception as exc:
        raise AppError("RECEIPT_INVALID_JSON", "回执不是合法 JSON", 400) from exc
    events = payload.get("events") if isinstance(payload, dict) else None
    if not isinstance(events, list):
        events = [payload]
    updated = 0
    for event in events:
        if isinstance(event, dict) and await process_receipt(db, event):
            updated += 1
    return {"accepted": len(events), "updated": updated}


async def process_receipt(db: AsyncSession, event: dict) -> bool:
    """处理单条回执并返回是否改变状态；delivered_at 只在真正送达时写入。"""
    extras = event.get("extras") if isinstance(event.get("extras"), dict) else {}
    notification_id = event.get("notification_id") or extras.get("notification_id")
    provider_message_id = (
        event.get("msg_id") or event.get("message_id") or event.get("msgid") or extras.get("msg_id")
    )
    notification = None
    if notification_id:
        try:
            notification = await db.get(Notification, uuid.UUID(str(notification_id)))
        except ValueError:
            notification = None
    if notification is None and provider_message_id:
        from sqlalchemy import select

        notification = await db.scalar(
            select(Notification).where(Notification.provider_message_id == str(provider_message_id))
        )
    if notification is None:
        return False
    event_type = str(event.get("event") or event.get("status") or event.get("type") or "").lower()
    if event_type in {"delivered", "delivery", "arrived", "show", "display"}:
        notification.status = "delivered"
        if notification.delivered_at is None:
            notification.delivered_at = now_utc()
    elif event_type in {"failed", "failure", "undeliverable"}:
        notification.status = "failed"
        notification.push_error = str(event.get("reason") or "厂商回执失败")[:500]
    else:
        return False
    device_token = event.get("registration_id") or event.get("device_token")
    if device_token:
        from sqlalchemy import select

        from app.models.user import DeviceToken

        device = await db.scalar(
            select(DeviceToken).where(
                DeviceToken.user_id == notification.user_id,
                DeviceToken.token == str(device_token),
            )
        )
        if device is not None:
            notification.push_device_id = device.id
    await db.commit()
    return True
