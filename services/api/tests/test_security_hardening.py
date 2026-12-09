"""安全加固专项：错误脱敏、验证码锁定、Web Push SSRF 与安全响应头。"""

from unittest.mock import AsyncMock

from app.core.config import settings
from app.core.ratelimit import _memory_windows
from app.modules.notification.webpush import validate_push_endpoint
from tests.conftest import auth_headers, create_test_user, login


async def test_validation_error_does_not_echo_password(client):
    """注册密码不符合规则时，响应不得回显密码或完整输入对象。"""
    response = await client.post(
        "/api/v1/auth/register",
        json={"email": "bad-password@example.com", "password": "short"},
    )
    assert response.status_code == 422
    text = response.text
    assert '"input"' not in text
    assert "short" not in response.json()["error"]["details"][0].values()
    details = response.json()["error"]["details"]
    assert details[0]["field"] == "body.password"
    assert "input" not in details[0]
    assert response.headers["x-content-type-options"] == "nosniff"
    assert response.headers["cache-control"] == "no-store"
    assert response.headers["x-frame-options"] == "DENY"


async def test_email_code_locks_after_five_failures(client, db, monkeypatch):
    """同一用途连续输错 5 次后验证码作废，正确码也不能再使用。"""
    monkeypatch.setattr(settings, "rate_limit_enabled", True)
    # 本用例只验证验证码失败锁定，不测试发送接口本身的 IP/邮箱频率限制。
    monkeypatch.setattr("app.modules.auth.router.check_rate_limit", AsyncMock())
    monkeypatch.setattr("app.modules.auth.router.check_email_rate_limit", AsyncMock())
    _memory_windows.clear()
    await create_test_user("code-lock@example.com")
    forgot = await client.post(
        "/api/v1/auth/forgot-password", json={"email": "code-lock@example.com"}
    )
    code = forgot.json()["debug_code"]
    assert code

    wrong_code = "000000" if code != "000000" else "111111"
    # 直接调用重置接口；SMTP 在测试环境不会阻止生成 debug_code。
    for attempt in range(5):
        response = await client.post(
            "/api/v1/auth/reset-password",
            json={
                "email": "code-lock@example.com",
                "code": wrong_code,
                "password": "newPassword123",
            },
        )
        if attempt < 4:
            assert response.status_code == 400, response.text
        else:
            assert response.status_code == 429, response.text
    locked = await client.post(
        "/api/v1/auth/reset-password",
        json={
            "email": "code-lock@example.com",
            "code": code,
            "password": "newPassword123",
        },
    )
    assert locked.status_code == 400
    assert locked.json()["error"]["code"] == "TOKEN_INVALID_OR_EXPIRED"


async def test_webpush_rejects_private_and_non_https_endpoints():
    """内网 IP、HTTP、非 443 和带凭据 URL 均在订阅前拒绝。"""
    for endpoint in (
        "http://push.example.com/abc",
        "https://127.0.0.1/abc",
        "https://10.0.0.8/abc",
        "https://192.168.1.4/abc",
        "https://push.example.com:8443/abc",
        "https://user:pass@push.example.com/abc",
    ):
        try:
            await validate_push_endpoint(endpoint)
        except Exception as exc:
            assert getattr(exc, "status_code", None) == 400, endpoint
        else:
            raise AssertionError(f"不安全的 endpoint 未被拒绝：{endpoint}")


async def test_readyz_hides_dependency_checks(client):
    """就绪检查只返回汇总，不因代理转发头把公网请求误判为本机。"""
    response = await client.get("/readyz")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert "checks" not in response.json()


async def test_cross_user_course_and_material_access(client):
    """他人课程、课件、课次和 AI 会话均不能通过 UUID 直接读取。"""
    from datetime import date

    from app.models.academic import Course, Semester
    from tests.conftest import TestSessionFactory

    owner = await create_test_user("owner-resource@example.com")
    await create_test_user("other-resource@example.com")
    other_headers = auth_headers(await login(client, "other-resource@example.com"))
    async with TestSessionFactory() as session:
        semester = Semester(
            user_id=owner.id,
            name="测试学期",
            start_date=date(2026, 9, 1),
            end_date=date(2027, 1, 15),
            total_weeks=20,
        )
        session.add(semester)
        await session.flush()
        course = Course(user_id=owner.id, semester_id=semester.id, name="高等数学")
        session.add(course)
        await session.commit()
        course_id = course.id

    materials = await client.get(f"/api/v1/courses/{course_id}/materials", headers=other_headers)
    assert materials.status_code == 404
    qa = await client.post(
        f"/api/v1/courses/{course_id}/qa",
        headers=other_headers,
        json={"question": "第三章讲什么"},
    )
    assert qa.status_code == 404
    update = await client.patch(
        f"/api/v1/courses/{course_id}", headers=other_headers, json={"name": "越权修改"}
    )
    assert update.status_code == 404
    delete = await client.delete(f"/api/v1/courses/{course_id}", headers=other_headers)
    assert delete.status_code == 404
