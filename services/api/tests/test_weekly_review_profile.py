"""周报时区聚合与画像修正测试。"""

from datetime import UTC, datetime, timedelta

from tests.conftest import auth_headers, create_test_user, login


async def test_weekly_report_empty_and_profile_update(client):
    """空周返回零值；画像可由本人修正且不会影响其他用户。"""
    await create_test_user("weekly@example.com")
    await create_test_user("weekly-other@example.com")
    headers = auth_headers(await login(client, "weekly@example.com"))
    other_headers = auth_headers(await login(client, "weekly-other@example.com"))

    report = await client.get("/api/v1/insights/weekly", headers=headers)
    assert report.status_code == 200, report.text
    body = report.json()
    assert body["ddl"]["completed"] == 0
    assert body["focus"]["focus_seconds"] == 0
    assert body["review"]["reviews"] == 0
    assert body["questions"]["wrong_added"] == 0
    assert body["timezone"] == "Asia/Shanghai"
    assert body["week_start"] <= body["week_end"]

    updated = await client.patch(
        "/api/v1/users/me/profile",
        headers=headers,
        json={
            "major": "计算机科学",
            "grade": "大二",
            "goals": ["期末考试不挂科"],
            "inferred": {"procrastination": "medium", "preferred_study_time": "evening"},
        },
    )
    assert updated.status_code == 200, updated.text
    assert updated.json()["inferred"]["procrastination"] == "medium"

    cleared = await client.patch("/api/v1/users/me/profile", headers=headers, json={"inferred": {}})
    assert cleared.status_code == 200
    assert cleared.json()["inferred"] == {}

    other_profile = await client.get("/api/v1/users/me/profile", headers=other_headers)
    assert other_profile.json()["major"] is None


async def test_weekly_counts_focus_and_questions(client):
    """本周专注与新增错题会计入周报，数字与真实记录一致。"""
    await create_test_user("weekly-data@example.com")
    headers = auth_headers(await login(client, "weekly-data@example.com"))
    started = datetime.now(UTC) - timedelta(minutes=30)
    focus = await client.post(
        "/api/v1/focus/sessions",
        headers=headers,
        json={
            "client_session_id": "weekly-focus-0001",
            "planned_minutes": 25,
            "started_at": started.isoformat(),
        },
    )
    assert focus.status_code == 201, focus.text
    ended = await client.post(
        f"/api/v1/focus/sessions/{focus.json()['id']}/end", headers=headers, json={}
    )
    assert ended.status_code == 200

    question = await client.post(
        "/api/v1/questions",
        headers=headers,
        json={"question_type": "wrong", "stem": "周报测试题"},
    )
    assert question.status_code == 201

    report = await client.get("/api/v1/insights/weekly", headers=headers)
    assert report.status_code == 200
    body = report.json()
    assert body["focus"]["sessions"] == 1
    assert body["focus"]["focus_seconds"] == ended.json()["focus_seconds"]
    assert body["questions"]["wrong_added"] == 1
    assert "专注" in body["summary"]
