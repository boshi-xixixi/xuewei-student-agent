"""错题收藏、图片 OCR、删除清理与加入复习卡测试。"""

import base64
from unittest.mock import AsyncMock

from sqlalchemy import select

from app.models.legal import PendingObjectDeletion
from tests.conftest import TestSessionFactory, auth_headers, create_test_user, login

# 1x1 透明 PNG，仅用于验证上传和下载，不用于真实 OCR。
PNG_BYTES = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
)


async def test_question_crud_image_ocr_and_delete(client, monkeypatch):
    """题目归属、图片受控访问、OCR 候选与删除对象入队均正确。"""
    await create_test_user("question-owner@example.com")
    await create_test_user("question-other@example.com")
    headers = auth_headers(await login(client, "question-owner@example.com"))
    other_headers = auth_headers(await login(client, "question-other@example.com"))

    created = await client.post(
        "/api/v1/questions",
        headers=headers,
        json={
            "question_type": "wrong",
            "stem": "求极限 lim(x→0) sin(x)/x",
            "answer": "1",
            "tags": ["高数", "极限", "高数"],
            "knowledge_points": ["等价无穷小"],
        },
    )
    assert created.status_code == 201, created.text
    question = created.json()
    question_id = question["id"]
    assert question["tags"] == ["高数", "极限"]

    denied = await client.get(f"/api/v1/questions/{question_id}", headers=other_headers)
    assert denied.status_code == 404

    uploaded = await client.post(
        f"/api/v1/questions/{question_id}/media",
        headers=headers,
        files={"file": ("question.png", PNG_BYTES, "image/png")},
    )
    assert uploaded.status_code == 201, uploaded.text
    media_id = uploaded.json()["id"]
    downloaded = await client.get(
        f"/api/v1/questions/{question_id}/media/{media_id}/download", headers=headers
    )
    assert downloaded.status_code == 200
    assert downloaded.content == PNG_BYTES
    other_download = await client.get(
        f"/api/v1/questions/{question_id}/media/{media_id}/download", headers=other_headers
    )
    assert other_download.status_code == 404

    monkeypatch.setattr(
        "app.modules.material.ocr.recognize_image_ocr",
        AsyncMock(return_value=[{"page": 1, "text": "图片中的题干", "heading": None}]),
    )
    ocr = await client.post(
        f"/api/v1/questions/{question_id}/media/{media_id}/ocr", headers=headers
    )
    assert ocr.status_code == 200, ocr.text
    assert ocr.json()["text"] == "图片中的题干"
    # OCR 只生成候选，不自动覆盖正式题干。
    detail = await client.get(f"/api/v1/questions/{question_id}", headers=headers)
    assert detail.json()["stem"].startswith("求极限")
    assert detail.json()["media"][0]["ocr_text"] == "图片中的题干"

    filtered = await client.get("/api/v1/questions?question_type=wrong&tag=高数", headers=headers)
    assert filtered.status_code == 200
    assert filtered.json()["total"] == 1

    deleted = await client.delete(f"/api/v1/questions/{question_id}", headers=headers)
    assert deleted.status_code == 204
    async with TestSessionFactory() as session:
        pending = list(
            await session.scalars(
                select(PendingObjectDeletion).where(PendingObjectDeletion.user_id is not None)
            )
        )
        assert any("questions/" in item.object_key for item in pending)
