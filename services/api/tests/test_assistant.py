"""学委问答接口与来源校验测试，不访问真实模型。"""

from unittest.mock import AsyncMock, patch

from app.core.config import settings
from tests.conftest import auth_headers, create_test_user, login


async def test_chat_requires_login(client):
    """未登录用户不能读取校园上下文或调用模型。"""
    response = await client.post(
        "/api/v1/assistant/chat",
        json={"question": "我今天有什么课？", "history": []},
    )
    assert response.status_code == 401


async def test_chat_returns_validated_sources(client):
    """模型只能引用上下文中的真实 ref，伪造来源必须被剔除。"""
    user = await create_test_user()
    token = await login(client)
    fake_result = {
        "answer": "你今天没有课，可以先处理待办。",
        "source_refs": ["ddl:fake", f"notice:{user.id}"],
    }
    with patch(
        "app.modules.ai.assistant.chat_json",
        new=AsyncMock(return_value=fake_result),
    ):
        response = await client.post(
            "/api/v1/assistant/chat",
            headers=auth_headers(token),
            json={"question": "我今天该做什么？", "history": []},
        )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["answer"] == fake_result["answer"]
    # 不存在的 ddl 和 notice 均不能作为来源；本用例没有真实业务记录。
    assert body["sources"] == []
    assert body["model"] == settings.ark_llm_model


async def test_chat_rejects_empty_model_answer(client):
    """模型返回空答案时直接报上游格式错误，不展示空白气泡。"""
    await create_test_user()
    token = await login(client)
    with patch(
        "app.modules.ai.assistant.chat_json",
        new=AsyncMock(return_value={"answer": "  ", "source_refs": []}),
    ):
        response = await client.post(
            "/api/v1/assistant/chat",
            headers=auth_headers(token),
            json={"question": "帮我安排一下今天", "history": []},
        )
    assert response.status_code == 502
    assert response.json()["error"]["code"] == "AI_INVALID_RESPONSE"


async def test_chat_validates_question_length(client):
    """过短问题不进入模型调用，避免无意义消耗。"""
    await create_test_user()
    token = await login(client)
    response = await client.post(
        "/api/v1/assistant/chat",
        headers=auth_headers(token),
        json={"question": "?"},
    )
    assert response.status_code == 422
