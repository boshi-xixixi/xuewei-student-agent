"""维护模式与错误看板的权限、拦截和脱敏测试。"""

from tests.conftest import auth_headers, create_test_user, login


async def test_maintenance_blocks_student_but_not_admin_or_health(client):
    """开启后学生业务请求 503；管理员、健康检查和公开状态仍可用，关闭后恢复。"""
    await create_test_user("ops-admin@example.com", role="admin")
    await create_test_user("ops-student@example.com")
    admin_headers = auth_headers(await login(client, "ops-admin@example.com"))
    student_headers = auth_headers(await login(client, "ops-student@example.com"))

    initial = await client.get("/api/v1/ops/maintenance")
    assert initial.status_code == 200
    assert initial.json()["enabled"] is False

    enabled = await client.put(
        "/api/admin/maintenance",
        headers=admin_headers,
        json={"enabled": True, "message": "  正在 升级，请稍候。 "},
    )
    assert enabled.status_code == 200, enabled.text
    assert enabled.json()["message"] == "正在 升级，请稍候。"

    blocked = await client.get("/api/v1/today", headers=student_headers)
    assert blocked.status_code == 503
    assert blocked.json()["error"]["code"] == "MAINTENANCE_MODE"
    assert blocked.headers["retry-after"] == "300"

    public = await client.get("/api/v1/ops/maintenance")
    assert public.status_code == 200
    assert public.json()["enabled"] is True
    assert (await client.get("/healthz")).status_code == 200
    assert (await client.get("/api/admin/overview", headers=admin_headers)).status_code == 200
    assert (await client.get("/api/v1/users/me", headers=student_headers)).status_code == 200
    assert (
        await client.patch(
            "/api/v1/users/me/profile",
            headers=student_headers,
            json={"display_name": "维护期间不应保存"},
        )
    ).status_code == 503

    forbidden = await client.put(
        "/api/admin/maintenance",
        headers=student_headers,
        json={"enabled": False, "message": "学生不能关闭"},
    )
    assert forbidden.status_code == 403

    disabled = await client.put(
        "/api/admin/maintenance",
        headers=admin_headers,
        json={"enabled": False, "message": "维护已结束"},
    )
    assert disabled.status_code == 200
    assert (await client.get("/api/v1/today", headers=student_headers)).status_code == 200


async def test_client_error_is_sanitized_and_listed(client):
    """学生可上报错误但不能读管理日志；路径查询串不会入库。"""
    await create_test_user("ops-error-admin@example.com", role="admin")
    await create_test_user("ops-error-student@example.com")
    admin_headers = auth_headers(await login(client, "ops-error-admin@example.com"))
    student_headers = auth_headers(await login(client, "ops-error-student@example.com"))

    report = await client.post(
        "/api/v1/ops/client-errors",
        headers=student_headers,
        json={
            "message": "Cannot read properties of undefined",
            "path": "/today?secretQuery=should-not-store#fragment",
            "code": "WEB_RUNTIME_ERROR",
            "status_code": 500,
            "request_id": "req-test-1",
        },
    )
    assert report.status_code == 202, report.text

    forbidden = await client.get("/api/admin/errors", headers=student_headers)
    assert forbidden.status_code == 403

    summary = await client.get("/api/admin/errors/summary?days=7", headers=admin_headers)
    assert summary.status_code == 200, summary.text
    assert summary.json()["client_errors"] == 1
    assert summary.json()["total"] == 1

    listing = await client.get("/api/admin/errors?days=7&source=client", headers=admin_headers)
    assert listing.status_code == 200
    item = listing.json()["items"][0]
    assert item["path"] == "/today"
    assert item["request_id"] == "req-test-1"
    assert "secretQuery" not in str(item)
