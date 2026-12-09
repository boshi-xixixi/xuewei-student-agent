"""课件解析、检索、课程问答引用和删除的离线测试。"""

import uuid

from sqlalchemy import func, select

from app.models.material import MaterialChunk
from app.modules.material import service as material_service
from tests.conftest import auth_headers, create_test_user, login
from tests.test_academic import create_course_with_session, setup_semester


async def _course(client, headers):
    """创建一门课程并返回课程契约。"""
    semester_id = await setup_semester(client, headers)
    course, _ = await create_course_with_session(client, headers, semester_id)
    return course


async def _upload_txt(
    client, headers, course_id, text="第三章：偏导数。偏导数是多元函数对一个变量的变化率。"
):
    """上传一份 UTF-8 文本课件并返回资料 ID。"""
    response = await client.post(
        f"/api/v1/courses/{course_id}/materials",
        headers=headers,
        files={"file": ("chapter3.txt", text.encode(), "text/plain")},
    )
    assert response.status_code == 201, response.text
    return response.json()["id"]


async def test_parse_and_qa_with_page_citations(client, db, monkeypatch):
    """TXT 解析后建立向量；QA 只接受真实 chunk ID 并返回资料名和页码。"""
    await create_test_user("rag@example.com")
    headers = auth_headers(await login(client, "rag@example.com"))
    course = await _course(client, headers)
    material_id = await _upload_txt(client, headers, course["id"])

    async def fake_embed(texts, user_id=None, db=None):
        """返回固定 1024 维测试向量，不调用外部服务。"""
        return [[1.0] + [0.0] * 1023 for _ in texts]

    monkeypatch.setattr(material_service, "embed_texts", fake_embed)
    parsed = await client.post(f"/api/v1/materials/{material_id}/parse?sync=true", headers=headers)
    assert parsed.status_code == 200, parsed.text
    assert parsed.json()["parse_status"] == "ready"
    assert parsed.json()["chunk_count"] >= 1

    chunks_response = await client.get(f"/api/v1/materials/{material_id}/chunks", headers=headers)
    assert chunks_response.status_code == 200
    chunks = chunks_response.json()
    assert chunks[0]["page_start"] == 1
    chunk_id = chunks[0]["id"]

    from app.modules.material import qa

    async def fake_chat_json(system_prompt, user_prompt, **kwargs):
        """模拟模型只引用本次真实片段，不访问方舟。"""
        assert chunk_id in user_prompt
        return {"answer": "第三章讲偏导数。", "source_chunk_ids": [chunk_id]}

    monkeypatch.setattr(qa, "chat_json", fake_chat_json)
    response = await client.post(
        f"/api/v1/courses/{course['id']}/qa",
        headers=headers,
        json={"question": "第三章讲了什么？"},
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["answer"] == "第三章讲偏导数。"
    source = body["sources"][0]
    assert source["type"] == "material"
    assert source["material_name"] == "chapter3.txt"
    assert source["course_id"] == course["id"]
    assert source["material_id"] == material_id
    assert source["page_start"] == 1
    assert "偏导数" in source["quote"]

    deleted = await client.delete(f"/api/v1/materials/{material_id}", headers=headers)
    assert deleted.status_code == 204
    count = await db.scalar(
        select(func.count(MaterialChunk.id)).where(
            MaterialChunk.material_id == uuid.UUID(material_id)
        )
    )
    assert count == 0


async def test_qa_without_evidence_does_not_call_model(client, monkeypatch):
    """没有已解析片段时直接回答无依据，不调用 LLM 编造课件内容。"""
    await create_test_user("rag-empty@example.com")
    headers = auth_headers(await login(client, "rag-empty@example.com"))
    course = await _course(client, headers)

    called = {"value": False}

    async def fail_chat(*args, **kwargs):
        """如果调用模型则立即失败，证明无依据分支被短路。"""
        called["value"] = True
        raise AssertionError("should not call LLM without evidence")

    from app.modules.material import qa

    monkeypatch.setattr(qa, "chat_json", fail_chat)
    response = await client.post(
        f"/api/v1/courses/{course['id']}/qa",
        headers=headers,
        json={"question": "课件里的考试范围是什么？"},
    )
    assert response.status_code == 200, response.text
    assert "没有找到" in response.json()["answer"]
    assert response.json()["sources"] == []
    assert called["value"] is False


async def test_pdf_without_text_requires_ocr(client, monkeypatch):
    """无文本层的 PDF 标记 OCR_REQUIRED，不生成空向量或假引用。"""
    await create_test_user("rag-scan@example.com")
    headers = auth_headers(await login(client, "rag-scan@example.com"))
    course = await _course(client, headers)
    response = await client.post(
        f"/api/v1/courses/{course['id']}/materials",
        headers=headers,
        files={"file": ("scan.pdf", b"%PDF-1.4\nnot-a-real-pdf", "application/pdf")},
    )
    assert response.status_code == 201, response.text
    material_id = response.json()["id"]
    parsed = await client.post(f"/api/v1/materials/{material_id}/parse?sync=true", headers=headers)
    assert parsed.status_code in {422, 400}
    detail = await client.get(f"/api/v1/courses/{course['id']}/materials", headers=headers)
    item = next(item for item in detail.json() if item["id"] == material_id)
    assert item["parse_status"] == "failed"
    assert item["parse_error"]
