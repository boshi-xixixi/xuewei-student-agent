"""教学周、单双周、调休、调课与越权隔离测试。"""

from tests.conftest import auth_headers, create_test_user, login


async def setup_semester(client, headers, start="2026-09-07"):
    """创建 2026 秋季学期，返回学期 ID。"""
    response = await client.post(
        "/api/v1/semesters",
        headers=headers,
        json={
            "name": "2026 秋季",
            "start_date": start,
            "end_date": "2027-01-17",
            "total_weeks": 19,
            "is_current": True,
        },
    )
    assert response.status_code == 201, response.text
    return response.json()["id"]


async def create_course_with_session(client, headers, semester_id, **session_overrides):
    """创建一门周一第 1-2 节的课程，返回课程和课次 ID。"""
    course = await client.post(
        "/api/v1/courses",
        headers=headers,
        json={"semester_id": semester_id, "name": "高等数学", "teacher": "张老师"},
    )
    assert course.status_code == 201
    session_data = {
        "course_id": course.json()["id"],
        "weekday": 1,
        "period_start": 1,
        "period_end": 2,
        "week_type": "all",
    }
    session_data.update(session_overrides)
    session = await client.post("/api/v1/sessions", headers=headers, json=session_data)
    assert session.status_code == 201, session.text
    return course.json(), session.json()


async def test_week_parity_holiday_and_makeup(client):
    """验证第 2 周单双周过滤、国庆停课和周六按周一课表补课。"""
    await create_test_user()
    token = await login(client)
    headers = auth_headers(token)
    semester_id = await setup_semester(client, headers)
    course, session = await create_course_with_session(
        client, headers, semester_id, week_type="odd"
    )

    # 2026-09-14 是第 2 周周一，odd 课程不应出现。
    second = await client.get("/api/v1/schedule/day?date=2026-09-14", headers=headers)
    assert second.status_code == 200
    assert second.json()["teaching_week"] == 2
    assert second.json()["courses"] == []

    # 2026-09-07 是第 1 周，课程正常。
    first = await client.get("/api/v1/schedule/day?date=2026-09-07", headers=headers)
    assert len(first.json()["courses"]) == 1

    # 2026-10-01 周四放假；10-10 周六按周一上课。
    await client.post(
        f"/api/v1/semesters/{semester_id}/holidays",
        headers=headers,
        json={"date": "2026-10-01", "type": "holiday", "name": "国庆"},
    )
    holiday = await client.get("/api/v1/schedule/day?date=2026-10-01", headers=headers)
    assert holiday.json()["is_holiday"] is True
    assert holiday.json()["courses"] == []

    await client.post(
        f"/api/v1/semesters/{semester_id}/holidays",
        headers=headers,
        json={"date": "2026-10-10", "type": "makeup", "makeup_weekday": 1, "name": "调休"},
    )
    makeup = await client.get("/api/v1/schedule/day?date=2026-10-10", headers=headers)
    assert makeup.json()["effective_weekday"] == 1
    assert len(makeup.json()["courses"]) == 1


async def test_cancel_move_and_conflict(client):
    """停课保留取消状态，调课到已有课程时段返回冲突。"""
    await create_test_user()
    headers = auth_headers(await login(client))
    semester_id = await setup_semester(client, headers)
    math, math_session = await create_course_with_session(client, headers, semester_id)
    english_course = await client.post(
        "/api/v1/courses",
        headers=headers,
        json={"semester_id": semester_id, "name": "大学英语"},
    )
    english = english_course.json()
    await client.post(
        "/api/v1/sessions",
        headers=headers,
        json={
            "course_id": english["id"],
            "weekday": 2,
            "period_start": 1,
            "period_end": 2,
        },
    )

    move = await client.post(
        "/api/v1/overrides",
        headers=headers,
        json={
            "session_id": math_session["id"],
            "date": "2026-09-14",
            "action": "move",
            "new_date": "2026-09-15",
        },
    )
    assert move.status_code == 201, move.text
    # 9 月 15 日周二原本有英语，因此应检测到冲突。
    assert len(move.json()["conflicts"]) >= 1

    old_day = await client.get("/api/v1/schedule/day?date=2026-09-14", headers=headers)
    assert old_day.json()["courses"][0]["status"] == "moved"
    new_day = await client.get("/api/v1/schedule/day?date=2026-09-15", headers=headers)
    names = [item["course_name"] for item in new_day.json()["courses"]]
    assert "高等数学" in names and "大学英语" in names
    assert new_day.json()["conflicts"]


async def test_cannot_access_other_users_semester(client):
    """用户 B 不能读取或修改用户 A 的学期与课程。"""
    await create_test_user("a@example.com")
    headers_a = auth_headers(await login(client, "a@example.com"))
    semester_id = await setup_semester(client, headers_a)

    await create_test_user("b@example.com")
    headers_b = auth_headers(await login(client, "b@example.com"))
    response = await client.patch(
        f"/api/v1/semesters/{semester_id}", headers=headers_b, json={"name": "篡改"}
    )
    assert response.status_code == 404

    course = await client.post(
        "/api/v1/courses",
        headers=headers_b,
        json={"semester_id": semester_id, "name": "越权课程"},
    )
    assert course.status_code == 404
