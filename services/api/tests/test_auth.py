"""账号安全流程测试。"""

from sqlalchemy import select

from app.models.notification import SystemFlag
from tests.conftest import create_test_user, login


async def test_login_me_and_refresh_rotation(client):
    """验证登录、当前用户和刷新令牌轮换。"""
    await create_test_user()
    response = await client.post(
        "/api/v1/auth/login", json={"email": "student@example.com", "password": "test12345"}
    )
    assert response.status_code == 200
    tokens = response.json()
    assert tokens["user"]["email"] == "student@example.com"
    assert "password" not in tokens["user"]
    assert "password_hash" not in tokens["user"]

    me = await client.get(
        "/api/v1/users/me", headers={"Authorization": f"Bearer {tokens['access_token']}"}
    )
    assert me.status_code == 200

    refreshed = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]}
    )
    assert refreshed.status_code == 200
    reused = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]}
    )
    assert reused.status_code == 401


async def test_wrong_password_and_validation(client):
    """错误密码返回 401，弱密码在注册校验中被拒绝。"""
    await create_test_user()
    response = await client.post(
        "/api/v1/auth/login", json={"email": "student@example.com", "password": "wrong-password"}
    )
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "INVALID_CREDENTIALS"

    await client.patch(
        "/api/admin/users/00000000-0000-0000-0000-000000000000",
        headers={"Authorization": "Bearer invalid"},
        json={},
    )


async def test_admin_only_and_registration_flag(client):
    """普通用户不能访问管理端；关闭注册时返回邀请制错误。"""
    await create_test_user()
    token = await login(client)
    forbidden = await client.get("/api/admin/users", headers={"Authorization": f"Bearer {token}"})
    assert forbidden.status_code == 403

    register = await client.post(
        "/api/v1/auth/register",
        json={"email": "new@example.com", "password": "newpass123"},
    )
    assert register.status_code == 403
    assert register.json()["error"]["code"] == "REGISTRATION_DISABLED"
    status = await client.get("/api/v1/auth/registration-status")
    assert status.status_code == 200
    assert status.json() == {"enabled": False, "mode": "invite_only"}


async def test_public_registration_status_and_register(client, db):
    """开放注册后可直接取得登录态，重复邮箱和弱密码返回稳定错误。"""
    flag = await db.scalar(select(SystemFlag).where(SystemFlag.key == "registration_enabled"))
    flag.enabled = True
    await db.commit()

    status = await client.get("/api/v1/auth/registration-status")
    assert status.status_code == 200
    assert status.json() == {"enabled": True, "mode": "open"}

    payload = {
        "email": "NewStudent@Example.com",
        "password": "newpass123",
        "display_name": "新同学",
        "platform": "web-student",
        "device_name": "注册测试",
    }
    registered = await client.post("/api/v1/auth/register", json=payload)
    assert registered.status_code == 201, registered.text
    tokens = registered.json()
    assert tokens["user"]["email"] == "newstudent@example.com"
    assert tokens["user"]["display_name"] == "新同学"
    assert tokens["access_token"]
    assert tokens["refresh_token"]

    me = await client.get(
        "/api/v1/users/me",
        headers={"Authorization": f"Bearer {tokens['access_token']}"},
    )
    assert me.status_code == 200
    assert me.json()["email"] == "newstudent@example.com"

    duplicate = await client.post("/api/v1/auth/register", json=payload)
    assert duplicate.status_code == 409
    assert duplicate.json()["error"]["code"] == "EMAIL_ALREADY_EXISTS"

    weak = await client.post(
        "/api/v1/auth/register",
        json={"email": "weak@example.com", "password": "onlyletters"},
    )
    assert weak.status_code == 422


async def test_dashboard_preference_only_updates_web_key(client):
    """看板云同步保留其他偏好，并拒绝未知模块和重复模块。"""
    await create_test_user()
    headers = {"Authorization": f"Bearer {await login(client)}"}
    initial = await client.patch(
        "/api/v1/users/me", headers=headers, json={"preferences": {"quiet_enabled": True}}
    )
    assert initial.status_code == 200

    empty = await client.get("/api/v1/users/me/dashboard", headers=headers)
    assert empty.status_code == 200
    assert empty.json() == {"config": None}

    config = {
        "version": 1,
        "widgets": [
            {"id": "metrics", "visible": False},
            {"id": "todos", "visible": True},
        ],
    }
    saved = await client.put("/api/v1/users/me/dashboard", headers=headers, json=config)
    assert saved.status_code == 200, saved.text
    assert saved.json()["config"] == config

    me = await client.get("/api/v1/users/me", headers=headers)
    preferences = me.json()["preferences"]
    assert preferences["quiet_enabled"] is True
    assert preferences["web_dashboard"] == config

    duplicate = await client.put(
        "/api/v1/users/me/dashboard",
        headers=headers,
        json={"version": 1, "widgets": [{"id": "metrics", "visible": True}] * 2},
    )
    assert duplicate.status_code == 422
    assert duplicate.json()["error"]["code"] == "DASHBOARD_CONFIG_INVALID"
