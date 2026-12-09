"""邮箱验证码与 Web Push 订阅的离线测试。"""

import hashlib
import hmac
import json
import time
import uuid
from unittest.mock import AsyncMock

from app.core.config import settings
from tests.conftest import auth_headers, create_test_user, login


async def test_password_reset_and_email_verification(client):
    """开发环境返回调试码；重置后旧密码失效，验证码不能重复使用。"""
    await create_test_user("email-flow@example.com")
    forgot = await client.post(
        "/api/v1/auth/forgot-password", json={"email": "email-flow@example.com"}
    )
    assert forgot.status_code == 200, forgot.text
    code = forgot.json()["debug_code"]
    assert code and len(code) == 6

    reset = await client.post(
        "/api/v1/auth/reset-password",
        json={"email": "email-flow@example.com", "code": code, "password": "Newpass123"},
    )
    assert reset.status_code == 204, reset.text
    reused = await client.post(
        "/api/v1/auth/reset-password",
        json={"email": "email-flow@example.com", "code": code, "password": "Another123"},
    )
    assert reused.status_code == 400

    old_login = await client.post(
        "/api/v1/auth/login",
        json={"email": "email-flow@example.com", "password": "test12345"},
    )
    assert old_login.status_code == 401
    new_login = await client.post(
        "/api/v1/auth/login",
        json={"email": "email-flow@example.com", "password": "Newpass123"},
    )
    assert new_login.status_code == 200

    headers = auth_headers(new_login.json()["access_token"])
    sent = await client.post("/api/v1/auth/verify-email", headers=headers)
    verify_code = sent.json()["debug_code"]
    confirmed = await client.post(
        "/api/v1/auth/verify-email/confirm", headers=headers, json={"code": verify_code}
    )
    assert confirmed.status_code == 200
    assert confirmed.json()["verified"] is True
    status = await client.get("/api/v1/users/me/email-status", headers=headers)
    assert status.json()["verified"] is True


async def test_forgot_password_does_not_reveal_missing_email(client):
    """不存在的邮箱也返回统一文案，且不产生调试码。"""
    response = await client.post(
        "/api/v1/auth/forgot-password", json={"email": "missing@example.com"}
    )
    assert response.status_code == 200
    assert response.json()["debug_code"] is None


async def test_webpush_subscription_and_receipt_signature(client, db, monkeypatch):
    """订阅按用户保存；错误签名拒绝，正确回执只更新本人通知状态。"""
    user = await create_test_user("push-web@example.com")
    headers = auth_headers(await login(client, "push-web@example.com"))
    monkeypatch.setattr(
        "app.modules.notification.webpush.validate_push_endpoint",
        AsyncMock(return_value=None),
    )
    endpoint = f"https://push.example.com/{uuid.uuid4().hex}"
    subscribe = await client.post(
        "/api/v1/push/web/subscribe",
        headers=headers,
        json={
            "endpoint": endpoint,
            "keys": {"p256dh": "x" * 80, "auth": "y" * 24},
        },
    )
    assert subscribe.status_code == 204, subscribe.text

    from app.models.notification import Notification

    notification = Notification(
        user_id=user.id,
        type="ddl_24h",
        title="测试",
        body="测试",
        dedupe_key=f"test-{uuid.uuid4()}",
        status="sent",
    )
    db.add(notification)
    await db.commit()

    monkeypatch.setattr(settings, "jpush_receipt_secret", "receipt-test-secret")
    body = json.dumps({"notification_id": str(notification.id), "event": "delivered"}).encode()
    timestamp = str(int(time.time()))
    signature = hmac.new(
        b"receipt-test-secret",
        timestamp.encode() + b"." + body,
        hashlib.sha256,
    ).hexdigest()
    denied = await client.post(
        "/api/v1/push/receipts/jpush",
        content=body,
        headers={
            "Content-Type": "application/json",
            "X-Timestamp": timestamp,
            "X-Signature": "bad",
        },
    )
    assert denied.status_code == 401
    accepted = await client.post(
        "/api/v1/push/receipts/jpush",
        content=body,
        headers={
            "Content-Type": "application/json",
            "X-Timestamp": timestamp,
            "X-Signature": signature,
        },
    )
    assert accepted.status_code == 200, accepted.text
    await db.refresh(notification)
    assert notification.status == "delivered"
    assert notification.delivered_at is not None

    # 厂商回执没有业务 notification_id 时，也可凭 msg_id 关联。
    notification.provider_message_id = "jpush-msg-123"
    notification.status = "sent"
    notification.delivered_at = None
    await db.commit()
    provider_body = json.dumps({"msg_id": "jpush-msg-123", "event": "arrived"}).encode()
    provider_signature = hmac.new(
        b"receipt-test-secret",
        timestamp.encode() + b"." + provider_body,
        hashlib.sha256,
    ).hexdigest()
    provider_receipt = await client.post(
        "/api/v1/push/receipts/jpush",
        content=provider_body,
        headers={
            "Content-Type": "application/json",
            "X-Timestamp": timestamp,
            "X-Signature": provider_signature,
        },
    )
    assert provider_receipt.status_code == 200, provider_receipt.text
    assert provider_receipt.json()["updated"] == 1
    await db.refresh(notification)
    assert notification.status == "delivered"

    # 极光官方文档的默认回调鉴权是 Basic appKey:masterSecret。
    monkeypatch.setattr(settings, "jpush_app_key", "test-app-key")
    monkeypatch.setattr(settings, "jpush_master_secret", "test-master-secret")
    basic_body = json.dumps({"msg_id": "jpush-msg-123", "type": "show"}).encode()
    import base64

    basic = base64.b64encode(b"test-app-key:test-master-secret").decode()
    basic_receipt = await client.post(
        "/api/v1/push/receipts/jpush",
        content=basic_body,
        headers={"Content-Type": "application/json", "Authorization": f"Basic {basic}"},
    )
    assert basic_receipt.status_code == 200, basic_receipt.text

    unsubscribe = await client.post(
        "/api/v1/push/web/unsubscribe",
        headers=headers,
        json={"endpoint": endpoint, "keys": {"p256dh": "x" * 80, "auth": "y" * 24}},
    )
    assert unsubscribe.status_code == 204
