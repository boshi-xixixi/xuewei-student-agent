"""今日聚合、通知频控与管理端测试。"""

from tests.conftest import auth_headers, create_test_user, login


async def test_today_setup_required_and_admin_create_user(client):
    """未导入校历时今日页给出 setup_required；管理员可发号并查看概览。"""
    await create_test_user("admin@example.com", role="admin")
    admin_headers = auth_headers(await login(client, "admin@example.com"))
    overview = await client.get("/api/admin/overview", headers=admin_headers)
    assert overview.status_code == 200
    assert "adoption_rate" in overview.json()

    created = await client.post(
        "/api/admin/users",
        headers=admin_headers,
        json={
            "email": "invited@example.com",
            "password": "student123",
            "display_name": "新同学",
            "daily_recording_minutes": 60,
        },
    )
    assert created.status_code == 201, created.text
    assert created.json()["daily_recording_minutes"] == 60

    student_headers = auth_headers(await login(client, "invited@example.com", "student123"))
    today = await client.get("/api/v1/today", headers=student_headers)
    assert today.status_code == 200
    assert today.json()["setup_required"] is True
    assert today.json()["courses"] == []


async def test_notification_daily_limit_and_action_rate(client, db):
    """未配置推送时通知进入应用内；执行动作后采纳率可统计。"""
    await create_test_user()
    headers = auth_headers(await login(client))
    # 直接通过数据库和规则服务构造多条通知，验证去重键。
    from sqlalchemy import select

    from app.models.user import User
    from app.modules.notification.service import create_notification

    user = await db.scalar(select(User).where(User.email == "student@example.com"))
    first, created, sent = await create_notification(
        db,
        user,
        type="ddl_warn",
        title="该交作业了",
        body="第三章习题还剩 1 小时",
        dedupe_key="ddl:1",
        priority=90,
        channel="push",
    )
    duplicate, _, _ = await create_notification(
        db,
        user,
        type="ddl_warn",
        title="重复提醒",
        body="不应新增",
        dedupe_key="ddl:1",
        priority=90,
        channel="push",
    )
    assert first.id == duplicate.id
    assert sent is False  # 测试环境未配置厂商推送

    notifications = await client.get("/api/v1/notifications", headers=headers)
    assert len(notifications.json()) == 1
    notification_id = notifications.json()[0]["id"]
    actioned = await client.post(f"/api/v1/notifications/{notification_id}/action", headers=headers)
    assert actioned.status_code == 200
    assert actioned.json()["actioned_at"] is not None

    events = await client.post(
        "/api/v1/analytics/events",
        headers=headers,
        json={"events": [{"name": "app_open", "platform": "ios", "props": {"source": "icon"}}]},
    )
    assert events.status_code == 202
    assert events.json()["accepted"] == 1


async def test_admin_reset_student_password_and_audit_filters(client):
    """验证重置对象限制、旧会话失效、新密码可用及审计日志组合筛选。"""
    await create_test_user("admin@example.com", role="admin")
    await create_test_user("admin2@example.com", role="admin")
    await create_test_user("student@example.com", role="student")

    admin_token = await login(client, "admin@example.com")
    admin_headers = auth_headers(admin_token)
    admin_me = await client.get("/api/v1/users/me", headers=admin_headers)
    admin_id = admin_me.json()["id"]
    other_admin_token = await login(client, "admin2@example.com")
    other_admin_me = await client.get("/api/v1/users/me", headers=auth_headers(other_admin_token))
    other_admin_id = other_admin_me.json()["id"]

    student_login = await client.post(
        "/api/v1/auth/login",
        json={"email": "student@example.com", "password": "test12345"},
    )
    student_tokens = student_login.json()
    student_id = student_tokens["user"]["id"]
    student_headers = auth_headers(student_tokens["access_token"])

    self_reset = await client.post(
        f"/api/admin/users/{admin_id}/reset-password",
        headers=admin_headers,
        json={"new_password": "newpass123"},
    )
    assert self_reset.status_code == 400
    assert self_reset.json()["error"]["code"] == "CANNOT_RESET_SELF"

    other_admin_reset = await client.post(
        f"/api/admin/users/{other_admin_id}/reset-password",
        headers=admin_headers,
        json={"new_password": "newpass123"},
    )
    assert other_admin_reset.status_code == 400
    assert other_admin_reset.json()["error"]["code"] == "CANNOT_RESET_ADMIN_PASSWORD"

    weak_reset = await client.post(
        f"/api/admin/users/{student_id}/reset-password",
        headers=admin_headers,
        json={"new_password": "onlyletters"},
    )
    assert weak_reset.status_code == 422

    detail = await client.get(f"/api/admin/users/{student_id}", headers=admin_headers)
    assert detail.status_code == 200, detail.text
    assert detail.json()["material_count"] == 0
    assert detail.json()["open_feedback_count"] == 0
    assert detail.json()["recording_count"] == 0

    reset = await client.post(
        f"/api/admin/users/{student_id}/reset-password",
        headers=admin_headers,
        json={"new_password": "newpass123"},
    )
    assert reset.status_code == 200, reset.text
    assert reset.json() == {"success": True}

    old_access = await client.get("/api/v1/users/me", headers=student_headers)
    assert old_access.status_code == 401
    old_refresh = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": student_tokens["refresh_token"]}
    )
    assert old_refresh.status_code == 401
    new_login = await client.post(
        "/api/v1/auth/login",
        json={"email": "student@example.com", "password": "newpass123"},
    )
    assert new_login.status_code == 200, new_login.text

    logs = await client.get(
        "/api/admin/audit-logs",
        headers=admin_headers,
        params={
            "page": 1,
            "page_size": 20,
            "action": "user.reset_password",
            "target_type": "user",
            "target_id": student_id,
            "admin_id": admin_id,
        },
    )
    assert logs.status_code == 200, logs.text
    body = logs.json()
    assert body["meta"]["total"] == 1
    assert len(body["items"]) == 1
    item = body["items"][0]
    assert item["admin_id"] == admin_id
    assert item["action"] == "user.reset_password"
    assert item["target_type"] == "user"
    assert item["target_id"] == student_id
    assert item["meta"] == {"sessions_revoked": True}
    assert "newpass123" not in str(item)
    assert "password_hash" not in str(item)
    assert "request_ip" in item
    assert item["created_at"]


async def test_morning_briefing_only_skips_explicit_false_preference(client, db):
    """验证 daily_briefing=false 跳过本人，未设置偏好的用户仍按原规则生成。"""
    from datetime import time

    from sqlalchemy import select

    from app.core.time import combine_local, local_today
    from app.models.ddl import Ddl
    from app.models.notification import Notification, Rule
    from app.models.user import User
    from app.modules.notification.scheduler import send_morning_briefings

    await create_test_user("off@example.com")
    await create_test_user("unset@example.com")
    users = list((await db.scalars(select(User))).all())
    off_user = next(user for user in users if user.email == "off@example.com")
    unset_user = next(user for user in users if user.email == "unset@example.com")
    off_user.preferences = {"daily_briefing": False}
    db.add(
        Rule(
            name="早间简报",
            trigger_type="morning_briefing",
            condition={},
            action="create_briefing",
            channel="inapp",
            priority=50,
            cooldown_min=0,
            quiet_override=False,
            enabled=True,
        )
    )
    due_at = combine_local(local_today(), time(hour=23, minute=59))
    for user in (off_user, unset_user):
        db.add(
            Ddl(
                user_id=user.id,
                title="今日待办",
                due_at=due_at,
                status="pending",
            )
        )
    await db.commit()

    created_count = await send_morning_briefings(db)
    assert created_count == 1
    notifications = list(
        await db.scalars(select(Notification).where(Notification.type == "morning_briefing"))
    )
    assert len(notifications) == 1
    assert notifications[0].user_id == unset_user.id


async def test_auto_record_preference_and_recording_suggestion(client):
    """auto_record 会返回到今日建议；只有进行中且允许录音的课程才展示快捷入口。"""
    import uuid
    from types import SimpleNamespace

    from app.modules.today.service import _build_recording_suggestion

    await create_test_user("auto-record@example.com")
    headers = auth_headers(await login(client, "auto-record@example.com"))
    updated = await client.patch(
        "/api/v1/users/me", headers=headers, json={"preferences": {"auto_record": True}}
    )
    assert updated.status_code == 200, updated.text
    today = await client.get("/api/v1/today", headers=headers)
    assert today.status_code == 200
    suggestion = today.json()["recording_suggestion"]
    assert suggestion["auto_record_preference"] is True
    assert suggestion["show_quick_entry"] is False
    assert suggestion["consent_required"] is True

    ongoing = SimpleNamespace(
        status="ongoing",
        recording_enabled=True,
        course_id=uuid.uuid4(),
        session_id=uuid.uuid4(),
    )
    visible = _build_recording_suggestion([ongoing], True)
    assert visible.show_quick_entry is True
    assert visible.course_id == ongoing.course_id
    hidden = _build_recording_suggestion([ongoing], False)
    assert hidden.show_quick_entry is False


async def test_session_isolation_revoke_others_and_legacy_sid(client, db):
    """验证会话仅本人可见、撤销其他会话不影响当前 access，以及旧令牌无 sid 的兼容性。"""
    import jwt
    from sqlalchemy import select

    from app.core.config import settings
    from app.models.user import AuthSession, User

    await create_test_user()
    await create_test_user("other@example.com")
    first = await client.post(
        "/api/v1/auth/login",
        json={"email": "student@example.com", "password": "test12345"},
    )
    second = await client.post(
        "/api/v1/auth/login",
        json={"email": "student@example.com", "password": "test12345"},
    )
    other = await client.post(
        "/api/v1/auth/login",
        json={"email": "other@example.com", "password": "test12345"},
    )
    assert first.status_code == 200
    assert second.status_code == 200
    assert other.status_code == 200
    first_tokens = first.json()
    other_access = other.json()["access_token"]
    headers = auth_headers(first_tokens["access_token"])

    listed = await client.get("/api/v1/auth/sessions", headers=headers)
    assert listed.status_code == 200, listed.text
    sessions = listed.json()
    assert len(sessions) == 2
    assert sum(item["current"] for item in sessions) == 1
    current_id = next(item["id"] for item in sessions if item["current"])
    other_id = next(item["id"] for item in sessions if not item["current"])

    forbidden = await client.delete(
        f"/api/v1/auth/sessions/{current_id}", headers=auth_headers(other_access)
    )
    assert forbidden.status_code == 404
    missing = await client.delete(
        "/api/v1/auth/sessions/00000000-0000-0000-0000-000000000000", headers=headers
    )
    assert missing.status_code == 404

    revoked = await client.post("/api/v1/auth/sessions/revoke-others", headers=headers)
    assert revoked.status_code == 200, revoked.text
    assert revoked.json()["revoked_count"] == 1
    assert (await client.get("/api/v1/users/me", headers=headers)).status_code == 200
    revoked_session = await db.get(AuthSession, other_id)
    assert revoked_session.revoked_at is not None

    rotated = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": first_tokens["refresh_token"]}
    )
    assert rotated.status_code == 200, rotated.text
    rotated_access = rotated.json()["access_token"]
    rotated_payload = jwt.decode(
        rotated_access,
        settings.jwt_secret,
        algorithms=[settings.jwt_algorithm],
        issuer=settings.jwt_issuer,
        audience=settings.jwt_audience,
    )
    assert rotated_payload["sid"]

    old_payload = jwt.decode(
        first_tokens["access_token"],
        settings.jwt_secret,
        algorithms=[settings.jwt_algorithm],
        issuer=settings.jwt_issuer,
        audience=settings.jwt_audience,
    )
    old_payload.pop("sid")
    legacy_token = jwt.encode(old_payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)
    legacy_list = await client.get("/api/v1/auth/sessions", headers=auth_headers(legacy_token))
    assert legacy_list.status_code == 200
    assert all(item["current"] is False for item in legacy_list.json())

    rotated_headers = auth_headers(rotated_access)
    current_list = await client.get("/api/v1/auth/sessions", headers=rotated_headers)
    new_current_id = next(item["id"] for item in current_list.json() if item["current"])
    deleted = await client.delete(
        f"/api/v1/auth/sessions/{new_current_id}", headers=rotated_headers
    )
    assert deleted.status_code == 204
    assert (await client.get("/api/v1/users/me", headers=rotated_headers)).status_code == 200
    assert other_id != new_current_id

    # 撤销其他会话和当前会话均不应递增 token_version，否则当前 access 会立即失效。
    user = await db.scalar(select(User).where(User.email == "student@example.com"))
    assert user.token_version == 0
