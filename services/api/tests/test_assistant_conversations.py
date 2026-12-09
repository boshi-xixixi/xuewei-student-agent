"""AI 会话持久化、归属隔离、历史续聊和 SSE 事件测试。"""

from unittest.mock import AsyncMock, patch

from app.schemas.assistant import AssistantChatResponse, AssistantSource
from tests.conftest import auth_headers, create_test_user, login


async def test_conversation_crud_is_private_and_saves_sources(client):
    """本人可创建、查看、删除会话；他人访问统一 404，来源快照随消息恢复。"""
    await create_test_user("conversation-a@example.com")
    await create_test_user("conversation-b@example.com")
    headers = auth_headers(await login(client, "conversation-a@example.com"))
    other_headers = auth_headers(await login(client, "conversation-b@example.com"))

    created = await client.post(
        "/api/v1/assistant/conversations", headers=headers, json={"title": "高数复习"}
    )
    assert created.status_code == 201, created.text
    conversation_id = created.json()["id"]
    denied = await client.get(
        f"/api/v1/assistant/conversations/{conversation_id}", headers=other_headers
    )
    assert denied.status_code == 404

    source = AssistantSource(
        type="ddl",
        id="ddl-evidence",
        title="偏导数作业",
        detail="明天截止",
        quote="明天交第三章习题",
        course_id="00000000-0000-0000-0000-000000000003",
        recording_id="00000000-0000-0000-0000-000000000002",
    )
    result = AssistantChatResponse(
        answer="先完成偏导数作业。",
        sources=[source],
        model="test-model",
    )
    with patch(
        "app.modules.assistant.router.chat",
        new=AsyncMock(return_value=result),
    ) as mocked_chat:
        chatted = await client.post(
            "/api/v1/assistant/chat",
            headers=headers,
            json={
                "question": "先做什么？",
                "conversation_id": conversation_id,
                "auto_create_conversation": True,
            },
        )
    assert chatted.status_code == 200, chatted.text
    assert chatted.json()["conversation_id"] == conversation_id
    # 已显式传会话且未传 history 时，从数据库恢复最近问答；首轮为空。
    assert mocked_chat.await_args.kwargs["history"] == []

    detail = await client.get(f"/api/v1/assistant/conversations/{conversation_id}", headers=headers)
    assert detail.status_code == 200
    messages = detail.json()["messages"]
    assert [item["role"] for item in messages] == ["user", "assistant"]
    assert messages[1]["sources"][0]["quote"] == "明天交第三章习题"
    assert messages[1]["sources"][0]["course_id"].endswith("0003")
    assert messages[1]["sources"][0]["recording_id"].endswith("0002")

    with patch(
        "app.modules.assistant.router.chat",
        new=AsyncMock(return_value=AssistantChatResponse(answer="继续复习。", model="test")),
    ) as second_chat:
        await client.post(
            "/api/v1/assistant/chat",
            headers=headers,
            json={"question": "继续", "conversation_id": conversation_id},
        )
    history = second_chat.await_args.kwargs["history"]
    assert history[-2]["role"] == "user"
    assert history[-1]["content"] == "先完成偏导数作业。"

    listing = await client.get("/api/v1/assistant/conversations", headers=headers)
    assert len(listing.json()) == 1
    deleted = await client.delete(
        f"/api/v1/assistant/conversations/{conversation_id}", headers=headers
    )
    assert deleted.status_code == 204
    missing = await client.get(
        f"/api/v1/assistant/conversations/{conversation_id}", headers=headers
    )
    assert missing.status_code == 404


async def test_chat_auto_creates_conversation(client):
    """auto_create_conversation=true 时首轮自动建会话，响应返回 ID。"""
    await create_test_user("auto-conversation@example.com")
    headers = auth_headers(await login(client, "auto-conversation@example.com"))
    with patch(
        "app.modules.assistant.router.chat",
        new=AsyncMock(return_value=AssistantChatResponse(answer="可以这样安排。", model="test")),
    ):
        response = await client.post(
            "/api/v1/assistant/chat",
            headers=headers,
            json={"question": "今天怎么安排？", "auto_create_conversation": True},
        )
    assert response.status_code == 200, response.text
    conversation_id = response.json()["conversation_id"]
    assert conversation_id
    detail = await client.get(f"/api/v1/assistant/conversations/{conversation_id}", headers=headers)
    assert detail.status_code == 200
    assert detail.json()["title"] == "今天怎么安排？"


async def test_stream_emits_meta_delta_done_and_persists(client):
    """SSE 输出真实增量文本事件，done 后可在会话详情中恢复回答。"""
    await create_test_user("stream@example.com")
    headers = auth_headers(await login(client, "stream@example.com"))

    async def fake_stream(db, user, data, history):
        """模拟上游增量与最终来源校验结果，不访问外部模型。"""
        yield "delta", "你好"
        yield "delta", "，同学"
        yield "done", AssistantChatResponse(answer="你好，同学", model="test-stream")

    with patch("app.modules.ai.stream.stream_chat", new=fake_stream):
        # 路由在事件生成器内部导入 stream_chat，因此这里 patch 原模块即可。
        async with client.stream(
            "POST",
            "/api/v1/assistant/chat/stream",
            headers=headers,
            json={"question": "你好吗？", "auto_create_conversation": True},
        ) as response:
            assert response.status_code == 200
            assert response.headers["content-type"].startswith("text/event-stream")
            body = "".join([chunk async for chunk in response.aiter_text()])

    assert "event: meta" in body
    assert "event: delta" in body
    assert body.count("event: delta") == 2
    assert '"text": "你好"' in body
    assert "event: done" in body
    assert "event: error" not in body
    done_data = body.split("event: done\ndata: ", 1)[1].split("\n\n", 1)[0]
    import json

    conversation_id = json.loads(done_data)["conversation_id"]
    assert conversation_id
    detail = await client.get(f"/api/v1/assistant/conversations/{conversation_id}", headers=headers)
    assert detail.status_code == 200
    assert detail.json()["messages"][-1]["content"] == "你好，同学"
