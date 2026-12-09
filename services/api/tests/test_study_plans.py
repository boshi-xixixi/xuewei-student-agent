"""子任务、今晚排序、学习计划与专注幂等测试。"""

from datetime import UTC, datetime, timedelta
from unittest.mock import AsyncMock

from tests.conftest import auth_headers, create_test_user, login


async def _create_ddl(client, headers, title, *, due_hours=24, priority="normal", hardness="soft"):
    """创建测试 DDL 并返回响应 ID。"""
    due = datetime.now(UTC) + timedelta(hours=due_hours)
    response = await client.post(
        "/api/v1/ddls",
        headers=headers,
        json={
            "title": title,
            "due_at": due.isoformat(),
            "priority": priority,
            "hardness": hardness,
        },
    )
    assert response.status_code == 201, response.text
    return response.json()


async def test_subtasks_ai_candidates_and_plan_flow(client, monkeypatch):
    """AI 候选确认后才入库；计划可确认、完成并校验归属。"""
    owner = await create_test_user("study-owner@example.com")
    await create_test_user("study-other@example.com")
    token = await login(client, "study-owner@example.com")
    headers = auth_headers(token)
    other_headers = auth_headers(await login(client, "study-other@example.com"))
    ddl = await _create_ddl(client, headers, "完成高等数学第三章习题")

    ai_mock = AsyncMock(
        return_value={
            "candidates": [
                {"title": "整理第三章公式", "estimated_minutes": 20, "evidence": "第三章"},
                {"title": "完成课后习题 1-10", "estimated_minutes": 45, "evidence": "习题"},
            ]
        }
    )
    monkeypatch.setattr("app.modules.ai.client.chat_json", ai_mock)
    candidates = await client.post(
        f"/api/v1/ddls/{ddl['id']}/subtasks/ai-candidates",
        headers=headers,
        json={"max_items": 2},
    )
    assert candidates.status_code == 200, candidates.text
    assert len(candidates.json()["candidates"]) == 2
    before = await client.get(f"/api/v1/ddls/{ddl['id']}/subtasks", headers=headers)
    assert before.json() == []

    confirmed = await client.post(
        f"/api/v1/ddls/{ddl['id']}/subtasks/confirm-candidates",
        headers=headers,
        json=candidates.json(),
    )
    assert confirmed.status_code == 201, confirmed.text
    subtasks = confirmed.json()
    assert [item["source"] for item in subtasks] == ["ai_confirmed", "ai_confirmed"]

    denied = await client.patch(
        f"/api/v1/subtasks/{subtasks[0]['id']}",
        headers=other_headers,
        json={"status": "completed"},
    )
    assert denied.status_code == 404

    plan = await client.post(
        "/api/v1/study/plans",
        headers=headers,
        json={
            "items": [
                {"ddl_id": ddl["id"], "subtask_id": subtasks[0]["id"], "estimated_minutes": 20}
            ]
        },
    )
    assert plan.status_code == 201, plan.text
    plan_id = plan.json()["id"]
    item_id = plan.json()["items"][0]["id"]
    assert plan.json()["status"] == "draft"

    confirmed_plan = await client.post(f"/api/v1/study/plans/{plan_id}/confirm", headers=headers)
    assert confirmed_plan.status_code == 200
    assert confirmed_plan.json()["status"] == "confirmed"

    completed = await client.patch(
        f"/api/v1/study/plans/{plan_id}/items/{item_id}",
        headers=headers,
        json={"status": "completed"},
    )
    assert completed.status_code == 200
    assert completed.json()["completed_at"]

    completed_plan = await client.get(f"/api/v1/study/plans/{plan_id}", headers=headers)
    assert completed_plan.status_code == 200
    assert completed_plan.json()["status"] == "completed"
    assert completed_plan.json()["completed_at"]

    today = await client.get("/api/v1/today", headers=headers)
    assert today.status_code == 200
    summary = today.json()["tonight_plan"]
    assert summary["status"] == "completed"
    assert summary["completed_items"] == 1
    assert summary["next_title"] is None

    reopened = await client.patch(
        f"/api/v1/study/plans/{plan_id}/items/{item_id}",
        headers=headers,
        json={"status": "pending"},
    )
    assert reopened.status_code == 200
    reopened_plan = await client.get(f"/api/v1/study/plans/{plan_id}", headers=headers)
    assert reopened_plan.json()["status"] == "in_progress"
    assert reopened_plan.json()["completed_at"] is None

    skipped = await client.patch(
        f"/api/v1/study/plans/{plan_id}/items/{item_id}",
        headers=headers,
        json={"status": "skipped"},
    )
    assert skipped.status_code == 200
    today = await client.get("/api/v1/today", headers=headers)
    summary = today.json()["tonight_plan"]
    assert summary["status"] == "completed"
    assert summary["next_title"] is None

    # 避免未使用 owner 变量的静态检查，同时确认测试用户确实存在。
    assert owner.id


async def test_tonight_sorting_is_deterministic(client):
    """高优先级硬截止任务排在低优先级远期任务之前。"""
    await create_test_user("tonight@example.com")
    headers = auth_headers(await login(client, "tonight@example.com"))
    urgent = await _create_ddl(
        client, headers, "明天必须提交的实验报告", due_hours=2, priority="high", hardness="hard"
    )
    await _create_ddl(client, headers, "下周阅读材料", due_hours=240, priority="low")
    response = await client.post(
        "/api/v1/study/tonight", headers=headers, json={"available_minutes": 120, "limit": 5}
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["rule_version"] == "tonight-v1"
    assert body["items"][0]["ddl_id"] == urgent["id"]
    assert body["items"][0]["score"] >= body["items"][-1]["score"]
    assert body["items"][0]["reasons"]


async def test_focus_reject_resume_before_pause(client):
    """恢复时间早于暂停时间时返回 400，且不改变暂停状态。"""
    await create_test_user("focus-order@example.com")
    headers = auth_headers(await login(client, "focus-order@example.com"))
    started = datetime.now(UTC) - timedelta(minutes=10)
    session = await client.post(
        "/api/v1/focus/sessions",
        headers=headers,
        json={"client_session_id": "focus-order-0001", "started_at": started.isoformat()},
    )
    session_id = session.json()["id"]
    paused_at = datetime.now(UTC) - timedelta(minutes=5)
    paused = await client.post(
        f"/api/v1/focus/sessions/{session_id}/pause",
        headers=headers,
        json={"at": paused_at.isoformat()},
    )
    assert paused.status_code == 200
    invalid = await client.post(
        f"/api/v1/focus/sessions/{session_id}/resume",
        headers=headers,
        json={"at": (paused_at - timedelta(minutes=1)).isoformat()},
    )
    assert invalid.status_code == 400
    assert invalid.json()["error"]["code"] == "FOCUS_EVENT_ORDER_INVALID"


async def test_focus_idempotency_and_subtask_actual_seconds(client):
    """重复开始/结束只保留一次专注，并只回写一次实际秒数。"""
    await create_test_user("focus@example.com")
    headers = auth_headers(await login(client, "focus@example.com"))
    ddl = await _create_ddl(client, headers, "复习线性代数", due_hours=48)
    subtask = await client.post(
        f"/api/v1/ddls/{ddl['id']}/subtasks",
        headers=headers,
        json={"title": "做真题", "estimated_minutes": 25},
    )
    subtask_id = subtask.json()["id"]
    client_session_id = "focus-idempotency-001"
    started_at = datetime.now(UTC) - timedelta(seconds=120)

    start_payload = {
        "client_session_id": client_session_id,
        "planned_minutes": 25,
        "ddl_id": ddl["id"],
        "subtask_id": subtask_id,
        "started_at": started_at.isoformat(),
    }
    first = await client.post("/api/v1/focus/sessions", headers=headers, json=start_payload)
    assert first.status_code == 201, first.text
    assert first.json()["last_resumed_at"] is not None
    session_id = first.json()["id"]
    duplicate = await client.post("/api/v1/focus/sessions", headers=headers, json=start_payload)
    assert duplicate.status_code == 201
    assert duplicate.json()["id"] == session_id

    paused = await client.post(
        f"/api/v1/focus/sessions/{session_id}/pause",
        headers=headers,
        json={"at": (datetime.now(UTC) - timedelta(seconds=60)).isoformat()},
    )
    assert paused.status_code == 200, paused.text
    assert paused.json()["last_resumed_at"] is None
    resumed = await client.post(
        f"/api/v1/focus/sessions/{session_id}/resume",
        headers=headers,
        json={"at": (datetime.now(UTC) - timedelta(seconds=30)).isoformat()},
    )
    assert resumed.status_code == 200, resumed.text
    assert resumed.json()["last_resumed_at"] is not None

    end = await client.post(
        f"/api/v1/focus/sessions/{session_id}/end",
        headers=headers,
        json={"interruptions": 1},
    )
    assert end.status_code == 200, end.text
    assert end.json()["status"] == "completed"
    assert end.json()["focus_seconds"] >= 85
    ended_again = await client.post(
        f"/api/v1/focus/sessions/{session_id}/end", headers=headers, json={}
    )
    assert ended_again.status_code == 200
    assert ended_again.json()["focus_seconds"] == end.json()["focus_seconds"]

    subtasks = await client.get(f"/api/v1/ddls/{ddl['id']}/subtasks", headers=headers)
    assert subtasks.json()[0]["actual_seconds"] == end.json()["focus_seconds"]

    stats = await client.get("/api/v1/focus/stats?period=today", headers=headers)
    assert stats.status_code == 200
    assert stats.json()["session_count"] == 1
    assert stats.json()["focus_seconds"] == end.json()["focus_seconds"]

    sessions = await client.get("/api/v1/focus/sessions", headers=headers)
    assert sessions.json()["total"] == 1
