"""复习卡来源、队列、评分幂等和知识点统计测试。"""

from tests.conftest import auth_headers, create_test_user, login


async def test_review_cards_queue_schedule_and_idempotency(client):
    """草稿不入队；确认卡评分后间隔变化，重复 client_review_id 不重复计数。"""
    await create_test_user("review-owner@example.com")
    await create_test_user("review-other@example.com")
    headers = auth_headers(await login(client, "review-owner@example.com"))
    other_headers = auth_headers(await login(client, "review-other@example.com"))

    draft = await client.post(
        "/api/v1/review/cards",
        headers=headers,
        json={
            "question": "傅里叶级数的狄利克雷条件是什么？",
            "answer": "依据课件回答：分段光滑且第一类间断点有限。",
            "knowledge_points": ["傅里叶级数"],
            "status": "draft",
        },
    )
    assert draft.status_code == 201, draft.text
    card_id = draft.json()["id"]
    queue = await client.get("/api/v1/review/queue/today", headers=headers)
    assert queue.json()["total_due"] == 0

    confirmed = await client.patch(
        f"/api/v1/review/cards/{card_id}", headers=headers, json={"status": "confirmed"}
    )
    assert confirmed.status_code == 200
    queue = await client.get("/api/v1/review/queue/today", headers=headers)
    assert queue.json()["total_due"] == 1

    denied = await client.get(f"/api/v1/review/cards/{card_id}", headers=other_headers)
    assert denied.status_code == 404

    payload = {"rating": 5, "client_review_id": "review-submit-0001"}
    first = await client.post(
        f"/api/v1/review/cards/{card_id}/reviews", headers=headers, json=payload
    )
    assert first.status_code == 200, first.text
    assert first.json()["interval_before"] == 0
    assert first.json()["interval_after"] == 2
    duplicate = await client.post(
        f"/api/v1/review/cards/{card_id}/reviews", headers=headers, json=payload
    )
    assert duplicate.status_code == 200
    assert duplicate.json()["id"] == first.json()["id"]

    second = await client.post(
        f"/api/v1/review/cards/{card_id}/reviews",
        headers=headers,
        json={"rating": 3, "client_review_id": "review-submit-0002"},
    )
    assert second.status_code == 200
    assert second.json()["interval_before"] == 2
    assert second.json()["interval_after"] == 3

    stats = await client.get("/api/v1/review/stats/knowledge", headers=headers)
    assert stats.status_code == 200, stats.text
    item = next(row for row in stats.json() if row["key"] == "傅里叶级数")
    assert item["review_count"] == 2
    assert item["correct_count"] == 2
    assert item["accuracy"] == 1.0

    logs = await client.get(f"/api/v1/review/cards/{card_id}/reviews", headers=headers)
    assert len(logs.json()) == 2


async def test_review_client_id_cannot_reuse_across_cards(client):
    """同一 client_review_id 用于另一张卡时返回 409，不写第二条日志。"""
    await create_test_user("review-conflict@example.com")
    headers = auth_headers(await login(client, "review-conflict@example.com"))
    card_ids = []
    for index in range(2):
        response = await client.post(
            "/api/v1/review/cards",
            headers=headers,
            json={"question": f"卡片 {index}", "answer": f"答案 {index}"},
        )
        assert response.status_code == 201
        card_ids.append(response.json()["id"])
    payload = {"rating": 4, "client_review_id": "review-conflict-0001"}
    first = await client.post(
        f"/api/v1/review/cards/{card_ids[0]}/reviews", headers=headers, json=payload
    )
    assert first.status_code == 200
    conflict = await client.post(
        f"/api/v1/review/cards/{card_ids[1]}/reviews", headers=headers, json=payload
    )
    assert conflict.status_code == 409
    assert conflict.json()["error"]["code"] == "REVIEW_CLIENT_ID_CONFLICT"


async def test_question_add_to_review_reuses_source(client):
    """同一题目重复加入复习卡时复用原卡片，不创建重复来源。"""
    await create_test_user("review-question@example.com")
    headers = auth_headers(await login(client, "review-question@example.com"))
    question = await client.post(
        "/api/v1/questions",
        headers=headers,
        json={"stem": "求导数：x^2", "answer": "2x", "tags": ["高数"]},
    )
    question_id = question.json()["id"]
    first = await client.post(
        f"/api/v1/questions/{question_id}/review-card", headers=headers, json={}
    )
    assert first.status_code == 200, first.text
    second = await client.post(
        f"/api/v1/questions/{question_id}/review-card", headers=headers, json={}
    )
    assert second.json()["duplicated"] is True
    assert second.json()["card_id"] == first.json()["card_id"]
    detail = await client.get(f"/api/v1/review/cards/{first.json()['card_id']}", headers=headers)
    assert detail.json()["source_type"] == "question"
    assert detail.json()["source_id"] == question_id
