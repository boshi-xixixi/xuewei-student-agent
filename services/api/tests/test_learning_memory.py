"""可控学习记忆的保存、隔离、兼容更新与问答注入测试。"""

from unittest.mock import AsyncMock, patch

from app.modules.auth.learning_memory import format_learning_memory
from tests.conftest import auth_headers, create_test_user, login


async def test_learning_memory_defaults_and_round_trip(client):
    """新用户默认关闭；保存后可再次读取，其他账号不可见。"""
    await create_test_user("memory@example.com")
    await create_test_user("memory-other@example.com")
    headers = auth_headers(await login(client, "memory@example.com"))
    other_headers = auth_headers(await login(client, "memory-other@example.com"))

    initial = await client.get("/api/v1/users/me/learning-memory", headers=headers)
    assert initial.status_code == 200
    assert initial.json() == {"enabled": False, "items": []}

    saved = await client.put(
        "/api/v1/users/me/learning-memory",
        headers=headers,
        json={
            "enabled": True,
            "items": [
                "  解释错题时先给一步提示，再给完整答案  ",
                "每天最多安排两个 25 分钟专注任务",
                "每天最多安排两个 25 分钟专注任务",
            ],
        },
    )
    assert saved.status_code == 200, saved.text
    assert saved.json()["enabled"] is True
    assert len(saved.json()["items"]) == 2

    fetched = await client.get("/api/v1/users/me/learning-memory", headers=headers)
    assert fetched.json() == saved.json()
    other = await client.get("/api/v1/users/me/learning-memory", headers=other_headers)
    assert other.json() == {"enabled": False, "items": []}

    cleared = await client.put(
        "/api/v1/users/me/learning-memory",
        headers=headers,
        json={"enabled": False, "items": []},
    )
    assert cleared.status_code == 200
    assert cleared.json() == {"enabled": False, "items": []}


async def test_learning_memory_validation_and_preferences_merge(client):
    """拒绝空项、超长和超量；提醒偏好更新不能覆盖专用记忆。"""
    await create_test_user("memory-validation@example.com")
    headers = auth_headers(await login(client, "memory-validation@example.com"))
    endpoint = "/api/v1/users/me/learning-memory"

    empty_item = await client.put(
        endpoint, headers=headers, json={"enabled": True, "items": ["   "]}
    )
    assert empty_item.status_code == 422
    too_long = await client.put(
        endpoint, headers=headers, json={"enabled": True, "items": ["学" * 121]}
    )
    assert too_long.status_code == 422
    too_many = await client.put(
        endpoint,
        headers=headers,
        json={"enabled": True, "items": [f"偏好 {index}" for index in range(21)]},
    )
    assert too_many.status_code == 422

    saved = await client.put(
        endpoint,
        headers=headers,
        json={"enabled": True, "items": ["先列今天最重要的一件事"]},
    )
    assert saved.status_code == 200

    updated = await client.patch(
        "/api/v1/users/me",
        headers=headers,
        json={
            "preferences": {
                "daily_briefing": False,
                "learning_memory": {"enabled": False, "items": ["非法覆盖"]},
            }
        },
    )
    assert updated.status_code == 200, updated.text
    assert updated.json()["preferences"]["daily_briefing"] is False

    fetched = await client.get(endpoint, headers=headers)
    assert fetched.json()["enabled"] is True
    assert fetched.json()["items"] == ["先列今天最重要的一件事"]


async def test_enabled_memory_is_injected_but_not_as_source(client):
    """开启时偏好进入提示词，只能作为表达偏好，不能伪造校园来源。"""
    await create_test_user("memory-prompt@example.com")
    headers = auth_headers(await login(client, "memory-prompt@example.com"))
    memory_text = "讲概率题时先用生活中的例子"
    saved = await client.put(
        "/api/v1/users/me/learning-memory",
        headers=headers,
        json={"enabled": True, "items": [memory_text]},
    )
    assert saved.status_code == 200

    ai = AsyncMock(return_value={"answer": "可以，先看一个例子。", "source_refs": []})
    with patch("app.modules.ai.assistant.chat_json", new=ai):
        response = await client.post(
            "/api/v1/assistant/chat",
            headers=headers,
            json={"question": "帮我讲讲这道题", "history": []},
        )
    assert response.status_code == 200, response.text
    prompt = ai.await_args.args[1]
    assert "【用户明确保存的学习偏好】" in prompt
    assert memory_text in prompt
    assert "不是课程、待办、通知或纪要事实" in prompt
    assert response.json()["sources"] == []


async def test_disabled_memory_never_enters_prompt(client):
    """关闭后即使条目仍保留，也不能发送给模型。"""
    await create_test_user("memory-disabled@example.com")
    headers = auth_headers(await login(client, "memory-disabled@example.com"))
    secret_like_preference = "只在晚上学习"
    saved = await client.put(
        "/api/v1/users/me/learning-memory",
        headers=headers,
        json={"enabled": False, "items": [secret_like_preference]},
    )
    assert saved.status_code == 200

    ai = AsyncMock(return_value={"answer": "好的。", "source_refs": []})
    with patch("app.modules.ai.assistant.chat_json", new=ai):
        response = await client.post(
            "/api/v1/assistant/chat",
            headers=headers,
            json={"question": "帮我安排一下", "history": []},
        )
    assert response.status_code == 200
    prompt = ai.await_args.args[1]
    assert "【用户明确保存的学习偏好】" not in prompt
    assert secret_like_preference not in prompt


def test_format_learning_memory_handles_legacy_shape():
    """旧账号或损坏 JSON 不应导致问答失败。"""

    class _User:
        preferences = {"learning_memory": {"enabled": True, "items": ["有效偏好", 3, ""]}}

    block = format_learning_memory(_User())
    assert "有效偏好" in block
    assert format_learning_memory(type("EmptyUser", (), {"preferences": None})()) == ""
