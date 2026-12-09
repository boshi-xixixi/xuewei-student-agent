"""全局搜索、批量已读、导出和注销测试。"""

from tests.conftest import auth_headers, create_test_user, login


async def test_search_isolated_and_batch_read_idempotent(client, db):
    """搜索只返回本人数据；批量已读第二次为 0，且不影响他人通知。"""
    await create_test_user("search-a@example.com")
    await create_test_user("search-b@example.com")
    headers_a = auth_headers(await login(client, "search-a@example.com"))
    await login(client, "search-b@example.com")

    from sqlalchemy import select

    from app.models.ddl import Ddl
    from app.models.notification import Notification
    from app.models.user import User

    user_a = await db.scalar(select(User).where(User.email == "search-a@example.com"))
    user_b = await db.scalar(select(User).where(User.email == "search-b@example.com"))
    ddl_a = Ddl(user_id=user_a.id, title="偏导数作业", status="pending")
    ddl_b = Ddl(user_id=user_b.id, title="别人的偏导数作业", status="pending")
    db.add_all([ddl_a, ddl_b])
    await db.flush()
    db.add(
        Notification(
            user_id=user_a.id,
            type="ddl_24h",
            title="偏导数提醒",
            body="你的偏导数作业明天截止",
            dedupe_key="search-notification-1",
            payload={"ddl_id": str(ddl_a.id)},
        )
    )
    await db.commit()
    ids = [str(ddl_a.id)]

    result = await client.get("/api/v1/search?q=偏导数&type=ddl", headers=headers_a)
    assert result.status_code == 200, result.text
    assert result.json()["meta"]["total"] == 1
    assert result.json()["items"][0]["title"] == "偏导数作业"

    notification_result = await client.get(
        "/api/v1/search?q=偏导数&type=notification", headers=headers_a
    )
    assert notification_result.status_code == 200, notification_result.text
    assert notification_result.json()["meta"]["total"] == 1
    item = notification_result.json()["items"][0]
    assert item["type"] == "notification"
    assert item["route"].startswith(f"/todos?ddl={ddl_a.id}")

    first = await client.post(
        "/api/v1/notifications/read-batch", headers=headers_a, json={"all": True}
    )
    assert first.status_code == 200
    assert first.json()["updated_count"] == 1
    second = await client.post(
        "/api/v1/notifications/read-batch", headers=headers_a, json={"all": True}
    )
    assert second.status_code == 200
    assert second.json()["updated_count"] == 0
    # 指定不存在/他人 UUID 也不能更新他人通知。
    other = await client.post(
        "/api/v1/notifications/read-batch", headers=headers_a, json={"ids": ids}
    )
    assert other.status_code == 200
    assert other.json()["updated_count"] == 0


async def test_export_deactivate_and_reactivate_account(client, db):
    """导出不含敏感字段；停用只撤销访问，不删除数据，随后可凭密码恢复。"""
    from sqlalchemy import select

    from app.models.user import User

    await create_test_user("deactivate-me@example.com")
    headers = auth_headers(await login(client, "deactivate-me@example.com"))
    exported = await client.post("/api/v1/account/export", headers=headers)
    assert exported.status_code == 200, exported.text
    assert "password_hash" not in exported.text
    assert "refresh_jti" not in exported.text
    assert exported.json()["manifest"]["binary_included"] is False

    bad = await client.request(
        "DELETE",
        "/api/v1/account",
        headers=headers,
        json={"password": "wrong-password", "confirmation": "DELETE"},
    )
    assert bad.status_code == 401
    deactivated = await client.request(
        "DELETE",
        "/api/v1/account",
        headers=headers,
        json={"password": "test12345", "confirmation": "DELETE", "reason": "暂时不用"},
    )
    assert deactivated.status_code == 200, deactivated.text
    assert deactivated.json()["status"] == "deactivated"
    assert deactivated.json()["data_retained"] is True
    me = await client.get("/api/v1/users/me", headers=headers)
    assert me.status_code in {401, 403}

    user = await db.scalar(select(User).where(User.email == "deactivate-me@example.com"))
    assert user is not None
    assert user.status == "deactivated"
    assert user.deactivated_at is not None
    assert user.deactivation_reason == "暂时不用"

    denied_login = await client.post(
        "/api/v1/auth/login",
        json={"email": "deactivate-me@example.com", "password": "test12345"},
    )
    assert denied_login.status_code == 403

    reactivated = await client.post(
        "/api/v1/account/reactivate",
        json={"email": "deactivate-me@example.com", "password": "test12345"},
    )
    assert reactivated.status_code == 200, reactivated.text
    assert reactivated.json()["status"] == "active"
    login_again = await client.post(
        "/api/v1/auth/login",
        json={"email": "deactivate-me@example.com", "password": "test12345"},
    )
    assert login_again.status_code == 200
