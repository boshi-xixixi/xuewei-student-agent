"""新学业数据的搜索、导出与永久注销集成测试。"""

import base64

from sqlalchemy import select

from app.models.question import Question, QuestionMedia
from app.models.study import FocusSession
from app.models.user import User
from tests.conftest import TestSessionFactory, auth_headers, create_test_user, login


async def test_new_data_search_export_and_permanent_delete(client):
    """新模块数据可搜索和导出；永久注销后级联删除且图片对象入队。"""
    email = "new-modules-delete@example.com"
    await create_test_user(email)
    headers = auth_headers(await login(client, email))

    created = await client.post(
        "/api/v1/questions",
        headers=headers,
        json={"stem": "唯一关键词傅里叶级数测试题", "answer": "略"},
    )
    assert created.status_code == 201, created.text
    question_id = created.json()["id"]
    uploaded = await client.post(
        f"/api/v1/questions/{question_id}/media",
        headers=headers,
        files={
            "file": (
                "q.png",
                base64.b64decode(
                    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk"
                    "+A8AAQUBAScY42YAAAAASUVORK5CYII="
                ),
                "image/png",
            )
        },
    )
    assert uploaded.status_code == 201, uploaded.text

    focus = await client.post(
        "/api/v1/focus/sessions",
        headers=headers,
        json={"client_session_id": "account-focus-0001", "planned_minutes": 25},
    )
    assert focus.status_code == 201, focus.text

    search = await client.get("/api/v1/search?q=傅里叶&type=question", headers=headers)
    assert search.status_code == 200, search.text
    assert search.json()["meta"]["total"] == 1

    exported = await client.post("/api/v1/account/export", headers=headers)
    assert exported.status_code == 200, exported.text
    data = exported.json()
    assert "questions" in data
    assert len(data["questions"]) == 1
    assert "focus_sessions" in data
    assert len(data["focus_sessions"]) == 1
    assert "password_hash" not in exported.text

    deleted = await client.post(
        "/api/v1/account/delete-permanently",
        headers=headers,
        json={"password": "test12345", "confirmation": "PERMANENT_DELETE"},
    )
    assert deleted.status_code == 204, deleted.text

    async with TestSessionFactory() as session:
        user = await session.scalar(select(User).where(User.email == email))
        assert user is None
        questions = list(await session.scalars(select(Question)))
        media = list(await session.scalars(select(QuestionMedia)))
        focuses = list(await session.scalars(select(FocusSession)))
        assert questions == []
        assert media == []
        assert focuses == []
