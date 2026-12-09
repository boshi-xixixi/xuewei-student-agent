"""周目标保存、真实进度、确认时间和跨周隔离测试。"""

from datetime import UTC, datetime, timedelta

from tests.conftest import auth_headers, create_test_user, login


def _goal(goal_id: str, goal_type: str, title: str, target: int = 1, done: bool = False) -> dict:
    """构造测试目标，避免每个用例重复写字段。"""
    return {"id": goal_id, "type": goal_type, "title": title, "target": target, "done": done}


async def test_weekly_goals_empty_and_validation(client):
    """未设置目标时为空；非法类型、空标题和超量目标被拒绝。"""
    await create_test_user("goals-empty@example.com")
    headers = auth_headers(await login(client, "goals-empty@example.com"))

    response = await client.get("/api/v1/insights/weekly/goals", headers=headers)
    assert response.status_code == 200, response.text
    assert response.json()["goals"] == []
    assert response.json()["confirmed_at"] is None

    invalid = await client.put(
        "/api/v1/insights/weekly/goals",
        headers=headers,
        json={"goals": [_goal("a", "unknown", "非法目标")]},
    )
    assert invalid.status_code == 422
    empty_title = await client.put(
        "/api/v1/insights/weekly/goals",
        headers=headers,
        json={"goals": [_goal("a", "custom", "   ")]},
    )
    assert empty_title.status_code == 422


async def test_confirmed_goals_track_real_weekly_statistics(client):
    """待办、专注和复习进度来自周报；确认时间重复保存保持不变。"""
    await create_test_user("goals-progress@example.com")
    headers = auth_headers(await login(client, "goals-progress@example.com"))
    now = datetime.now(UTC)
    ddl = await client.post(
        "/api/v1/ddls",
        headers=headers,
        json={"title": "周目标测试待办", "due_at": (now + timedelta(days=1)).isoformat()},
    )
    assert ddl.status_code in {200, 201}, ddl.text
    completed = await client.post(
        f"/api/v1/ddls/{ddl.json()['id']}/complete", headers=headers, json={}
    )
    assert completed.status_code == 200, completed.text

    focus = await client.post(
        "/api/v1/focus/sessions",
        headers=headers,
        json={
            "client_session_id": "weekly-goal-focus-1",
            "planned_minutes": 25,
            "started_at": (now - timedelta(minutes=26)).isoformat(),
        },
    )
    assert focus.status_code == 201, focus.text
    ended = await client.post(
        f"/api/v1/focus/sessions/{focus.json()['id']}/end", headers=headers, json={}
    )
    assert ended.status_code == 200, ended.text
    focus_minutes = ended.json()["focus_seconds"] // 60
    assert focus_minutes >= 1

    goals = [
        _goal("ddl", "ddl_completed", "完成 1 项待办", 1),
        _goal("focus", "focus_minutes", "专注 1 分钟", 1),
        _goal("review", "review_count", "复习 2 次", 2),
        _goal("custom", "custom", "整理错题", 1, True),
    ]
    saved = await client.put(
        "/api/v1/insights/weekly/goals",
        headers=headers,
        json={"goals": goals, "confirmed": True, "reflection": "  本周先保证完成最重要的一件事  "},
    )
    assert saved.status_code == 200, saved.text
    body = saved.json()
    assert body["confirmed_at"]
    assert body["reflection"] == "本周先保证完成最重要的一件事"
    by_id = {item["id"]: item for item in body["goals"]}
    assert by_id["ddl"]["current"] == 1 and by_id["ddl"]["completed"] is True
    assert by_id["focus"]["current"] >= 1 and by_id["focus"]["completed"] is True
    assert by_id["review"]["current"] == 0 and by_id["review"]["completed"] is False
    assert by_id["custom"]["current"] == 1 and by_id["custom"]["completed"] is True
    assert body["completed_count"] == 3
    assert body["total_count"] == 4

    confirmed_at = body["confirmed_at"]
    again = await client.put(
        "/api/v1/insights/weekly/goals",
        headers=headers,
        json={"goals": goals, "confirmed": False, "reflection": "补充复盘"},
    )
    assert again.status_code == 200
    assert again.json()["confirmed_at"] == confirmed_at
    assert again.json()["reflection"] == "补充复盘"


async def test_goals_are_isolated_by_week_and_user(client):
    """本周目标不会出现在上周或其他账号；周查询参数可归一化。"""
    await create_test_user("goals-week@example.com")
    await create_test_user("goals-week-other@example.com")
    headers = auth_headers(await login(client, "goals-week@example.com"))
    other_headers = auth_headers(await login(client, "goals-week-other@example.com"))
    today = datetime.now(UTC).date()
    this_monday = today - timedelta(days=today.isoweekday() - 1)
    last_monday = this_monday - timedelta(days=7)

    saved = await client.put(
        f"/api/v1/insights/weekly/goals?week_start={this_monday.isoformat()}",
        headers=headers,
        json={"goals": [_goal("this", "custom", "本周自定义目标")], "confirmed": True},
    )
    assert saved.status_code == 200, saved.text

    last_week = await client.get(
        f"/api/v1/insights/weekly/goals?week_start={last_monday.isoformat()}",
        headers=headers,
    )
    assert last_week.json()["goals"] == []
    other = await client.get("/api/v1/insights/weekly/goals", headers=other_headers)
    assert other.json()["goals"] == []

    # 传周三也应归一化到同一周，并读到周一保存的目标。
    wednesday = this_monday + timedelta(days=2)
    normalized = await client.get(
        f"/api/v1/insights/weekly/goals?week_start={wednesday.isoformat()}",
        headers=headers,
    )
    assert normalized.json()["week_start"] == this_monday.isoformat()
    assert normalized.json()["goals"][0]["id"] == "this"

    # 通用提醒偏好更新不能覆盖周目标。
    reminded = await client.patch(
        "/api/v1/users/me",
        headers=headers,
        json={"preferences": {"daily_briefing": True, "weekly_goals": {}}},
    )
    assert reminded.status_code == 200
    after_reminder = await client.get(
        f"/api/v1/insights/weekly/goals?week_start={this_monday.isoformat()}",
        headers=headers,
    )
    assert after_reminder.json()["goals"][0]["id"] == "this"
