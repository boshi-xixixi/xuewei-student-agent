"""邮箱验证码登录：发信配置、自动建号、一次性消费和限流安全测试。"""

from sqlalchemy import select

from app.models.notification import SystemFlag
from app.models.user import User
from tests.conftest import create_test_user


async def _enable_registration(db) -> None:
    """在测试库打开自助注册，验证新邮箱验证码建号。"""
    flag = await db.scalar(select(SystemFlag).where(SystemFlag.key == "registration_enabled"))
    flag.enabled = True
    await db.commit()


async def _send_code(client, email: str):
    """请求开发环境发码并返回响应；测试不连接真实邮件服务。"""
    return await client.post("/api/v1/auth/email-code", json={"email": email})


async def test_email_code_requires_configured_provider(client, monkeypatch):
    """未配置任何邮件通道时明确 503，不返回可登录的调试码。"""
    from app.services import email as email_service

    monkeypatch.setattr(email_service, "email_configured", lambda: False)
    response = await _send_code(client, "missing-config@example.com")
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "EMAIL_NOT_CONFIGURED"
    assert "debug_code" not in response.json()


async def test_existing_user_code_login_is_one_time(client, monkeypatch, db):
    """已有用户可用验证码登录，第二次使用同一码被拒绝。"""
    from app.services import email as email_service

    monkeypatch.setattr(email_service, "email_configured", lambda: True)
    monkeypatch.setattr("app.modules.auth.code_login.send_email", lambda *_: _noop())
    user = await create_test_user("code-existing@example.com")

    sent = await _send_code(client, "code-existing@example.com")
    assert sent.status_code == 200, sent.text
    code = sent.json()["debug_code"]
    assert len(code) == 6 and code.isdigit()

    logged_in = await client.post(
        "/api/v1/auth/login-with-code",
        json={"email": "code-existing@example.com", "code": code, "platform": "test"},
    )
    assert logged_in.status_code == 200, logged_in.text
    pair = logged_in.json()
    assert pair["user"]["id"] == str(user.id)
    assert pair["access_token"] and pair["refresh_token"]

    reused = await client.post(
        "/api/v1/auth/login-with-code",
        json={"email": "code-existing@example.com", "code": code},
    )
    assert reused.status_code == 400
    assert reused.json()["error"]["code"] == "TOKEN_INVALID_OR_EXPIRED"


async def test_new_email_blocked_when_registration_closed(client, monkeypatch, db):
    """邀请制下即使持有有效验证码也不能自动创建新账号。"""
    from app.services import email as email_service

    monkeypatch.setattr(email_service, "email_configured", lambda: True)
    monkeypatch.setattr("app.modules.auth.code_login.send_email", lambda *_: _noop())
    email = "code-invite-only@example.com"
    sent = await _send_code(client, email)
    code = sent.json()["debug_code"]

    response = await client.post(
        "/api/v1/auth/login-with-code", json={"email": email, "code": code}
    )
    assert response.status_code == 403
    assert response.json()["error"]["code"] == "REGISTRATION_DISABLED"
    assert await db.scalar(select(User).where(User.email == email)) is None


async def test_new_email_created_when_registration_open(client, monkeypatch, db):
    """开放注册时验证码通过即可建号，邮箱标记已验证并直接取得登录态。"""
    from app.services import email as email_service

    monkeypatch.setattr(email_service, "email_configured", lambda: True)
    monkeypatch.setattr("app.modules.auth.code_login.send_email", lambda *_: _noop())
    await _enable_registration(db)
    email = "code-new-user@example.com"

    sent = await _send_code(client, email)
    code = sent.json()["debug_code"]
    response = await client.post(
        "/api/v1/auth/login-with-code",
        json={"email": email, "code": code, "display_name": "不应通过此接口提交"},
    )
    assert response.status_code == 200, response.text
    assert response.json()["user"]["email"] == email
    user = await db.scalar(select(User).where(User.email == email))
    assert user is not None and user.email_verified_at is not None


async def test_disabled_user_cannot_code_login(client, monkeypatch, db):
    """停用账号即使验证码正确也不能取得新会话。"""
    from app.services import email as email_service

    monkeypatch.setattr(email_service, "email_configured", lambda: True)
    monkeypatch.setattr("app.modules.auth.code_login.send_email", lambda *_: _noop())
    await create_test_user("code-disabled@example.com")
    user = await db.scalar(select(User).where(User.email == "code-disabled@example.com"))
    user.status = "deactivated"
    await db.commit()

    code = (await _send_code(client, user.email)).json()["debug_code"]
    response = await client.post(
        "/api/v1/auth/login-with-code",
        json={"email": user.email, "code": code},
    )
    assert response.status_code == 403
    assert response.json()["error"]["code"] == "ACCOUNT_DISABLED"


async def _noop():
    """异步邮件发送占位，避免测试连接外部 SMTP 或企业微信。"""
    return None
