"""学习技能的课程隔离、课件依据、结构化题目和无资料降级测试。"""

from unittest.mock import AsyncMock, patch

from app.modules.learning import skills
from tests.conftest import auth_headers, create_test_user, login
from tests.test_academic import create_course_with_session, setup_semester
from tests.test_material_rag import _upload_txt


async def _ready_course(
    client,
    headers,
    text="第三章：偏导数。偏导数是多元函数对一个变量的变化率。",
):
    """创建课程、上传并解析 TXT 课件，返回课程、资料和首个分块 ID。"""
    semester_id = await setup_semester(client, headers)
    course, _ = await create_course_with_session(client, headers, semester_id)
    material_id = await _upload_txt(client, headers, course["id"], text)

    async def fake_embed(texts, user_id=None, db=None):
        """使用固定向量，避免测试调用真实 Embedding 服务。"""
        return [[1.0] + [0.0] * 1023 for _ in texts]

    with patch("app.modules.material.service.embed_texts", new=fake_embed):
        parsed = await client.post(
            f"/api/v1/materials/{material_id}/parse?sync=true", headers=headers
        )
    assert parsed.status_code == 200, parsed.text
    chunks = await client.get(f"/api/v1/materials/{material_id}/chunks", headers=headers)
    chunk_id = chunks.json()[0]["id"]
    return course, material_id, chunk_id


async def test_skill_catalog_requires_login_and_lists_two_methods(client):
    """未登录不能读取技能；登录后返回首版两个内置学习方法。"""
    assert (await client.get("/api/v1/assistant/skills")).status_code == 401
    await create_test_user("skills-catalog@example.com")
    headers = auth_headers(await login(client, "skills-catalog@example.com"))
    response = await client.get("/api/v1/assistant/skills", headers=headers)
    assert response.status_code == 200, response.text
    items = response.json()
    assert [item["id"] for item in items] == ["quiz", "feynman"]
    assert all(item["requires_course"] is True for item in items)
    assert all(item["version"] for item in items)


async def test_quiz_filters_invalid_sources_and_returns_saveable_chunk(client):
    """伪造来源的题目被丢弃，真实题保留页码、资料和 chunk 关联。"""
    await create_test_user("skills-quiz@example.com")
    headers = auth_headers(await login(client, "skills-quiz@example.com"))
    course, material_id, chunk_id = await _ready_course(client, headers)

    fake_result = {
        "answer": "先不看答案，试着解释偏导数。",
        "title": "偏导数主动回忆",
        "instruction": "先口头回答，再翻开参考答案。",
        "source_refs": [f"material:{chunk_id}", "material:fake-chunk"],
        "questions": [
            {
                "prompt": "什么是偏导数？",
                "answer": "多元函数只对一个变量求导的变化率。",
                "explanation": "关键是固定其他变量。",
                "knowledge_point": "偏导数",
                "source_ref": f"material:{chunk_id}",
            },
            {
                "prompt": "伪造依据的题必须丢弃",
                "answer": "不应返回",
                "source_ref": "material:forged",
            },
        ],
        "feynman": None,
    }
    with patch.object(skills, "chat_json", new=AsyncMock(return_value=fake_result)):
        response = await client.post(
            "/api/v1/assistant/skills/chat",
            headers=headers,
            json={
                "skill_id": "quiz",
                "course_id": course["id"],
                "question": "测一测第三章",
                "question_count": 3,
            },
        )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["skill_id"] == "quiz"
    assert body["learning"]["title"] == "偏导数主动回忆"
    questions = body["learning"]["questions"]
    assert len(questions) == 1
    assert questions[0]["source_ref"] == f"material:{chunk_id}"
    assert questions[0]["answer"].startswith("多元函数")
    source = body["sources"][0]
    assert source["chunk_id"] == chunk_id
    assert source["material_id"] == material_id
    assert source["course_id"] == course["id"]
    assert source["page_start"] == 1

    # 前端确认后可直接用题目返回的 chunk 来源创建正式复习卡，不需要伪造资料 ID。
    saved = await client.post(
        "/api/v1/review/cards",
        headers=headers,
        json={
            "course_id": course["id"],
            "question": questions[0]["prompt"],
            "answer": questions[0]["answer"],
            "tags": ["课件自测"],
            "knowledge_points": ["偏导数"],
            "source_type": "material_chunk",
            "source_id": chunk_id,
            "status": "confirmed",
        },
    )
    assert saved.status_code == 201, saved.text
    assert saved.json()["source_material_id"] == material_id
    assert saved.json()["page_start"] == 1


async def test_feynman_returns_checks_and_rejects_cross_user_course(client):
    """费曼讲解返回检查问题；其他用户的课程统一 404，不能调用模型。"""
    owner = "skills-feynman-owner@example.com"
    await create_test_user(owner)
    owner_headers = auth_headers(await login(client, owner))
    course, _, chunk_id = await _ready_course(client, owner_headers)

    await create_test_user("skills-feynman-other@example.com")
    other_headers = auth_headers(await login(client, "skills-feynman-other@example.com"))
    called = AsyncMock()
    with patch.object(skills, "chat_json", new=called):
        denied = await client.post(
            "/api/v1/assistant/skills/chat",
            headers=other_headers,
            json={"skill_id": "feynman", "course_id": course["id"], "question": "讲讲偏导数"},
        )
        assert denied.status_code == 404
        called.assert_not_awaited()

    fake_result = {
        "answer": "偏导数就像先只观察一个方向的变化。",
        "title": "弄懂偏导数",
        "instruction": "先用自己的话回答下面的问题。",
        "source_refs": [f"material:{chunk_id}"],
        "questions": [],
        "feynman": {
            "concept": "偏导数",
            "checks": ["为什么求偏导时要固定其他变量？"],
            "follow_up_prompt": "请再举一个生活中的例子。",
        },
    }
    with patch.object(skills, "chat_json", new=AsyncMock(return_value=fake_result)):
        response = await client.post(
            "/api/v1/assistant/skills/chat",
            headers=owner_headers,
            json={"skill_id": "feynman", "course_id": course["id"], "question": "讲讲偏导数"},
        )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["learning"]["questions"] == []
    assert body["learning"]["feynman"]["concept"] == "偏导数"
    assert len(body["learning"]["feynman"]["checks"]) == 1


async def test_skill_without_ready_material_does_not_call_model(client):
    """课程没有已解析资料时明确 409，不允许模型凭空出题。"""
    await create_test_user("skills-empty@example.com")
    headers = auth_headers(await login(client, "skills-empty@example.com"))
    semester_id = await setup_semester(client, headers)
    course, _ = await create_course_with_session(client, headers, semester_id)
    called = AsyncMock()
    with patch.object(skills, "chat_json", new=called):
        response = await client.post(
            "/api/v1/assistant/skills/chat",
            headers=headers,
            json={"skill_id": "quiz", "course_id": course["id"], "question": "出题"},
        )
    assert response.status_code == 409
    assert response.json()["error"]["code"] == "LEARNING_MATERIAL_NOT_READY"
    called.assert_not_awaited()
