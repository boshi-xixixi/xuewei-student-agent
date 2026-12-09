"""考试、成绩、用户隔离与可配置绩点的集成测试。"""

import json
import uuid
from datetime import UTC, datetime
from decimal import Decimal

import pytest

# 显式注册新模型，确保只运行本测试文件时 Base.metadata 也包含新表。
import app.models.exam  # noqa: F401
from app.core.errors import AppError
from app.main import app
from app.models.exam import CourseGrade
from app.modules.exam.grades import get_gpa_rule, grade_point_for_score
from app.modules.exam.router import router as exam_router
from app.modules.exam.service import list_upcoming_exam_details
from tests.conftest import (
    TestSessionFactory,
    auth_headers,
    create_test_user,
    login,
)

# 主 Agent 尚未统一注册路由时，仅在测试应用中挂载；若已集成则避免重复挂载。
if not any(getattr(route, "path", "") == "/api/v1/exams" for route in app.routes):
    app.include_router(exam_router, prefix="/api/v1")


async def _create_semester(client, headers, name="2026 秋季", start="2026-09-07"):
    """创建一个合法的周一开学学期并返回学期 JSON。"""
    end = "2027-01-17" if start == "2026-09-07" else "2027-07-11"
    response = await client.post(
        "/api/v1/semesters",
        headers=headers,
        json={
            "name": name,
            "start_date": start,
            "end_date": end,
            "total_weeks": 19 if start == "2026-09-07" else 20,
            "is_current": start == "2026-09-07",
        },
    )
    assert response.status_code == 201, response.text
    return response.json()


async def _create_course(client, headers, semester_id, name):
    """在指定学期创建课程并返回课程 JSON。"""
    response = await client.post(
        "/api/v1/courses",
        headers=headers,
        json={"semester_id": semester_id, "name": name, "teacher": "测试老师"},
    )
    assert response.status_code == 201, response.text
    return response.json()


async def _create_grade(client, headers, course, score, credits, **overrides):
    """通过 API 录入一条成绩并返回响应 JSON。"""
    payload = {
        "course_id": course["id"],
        "semester_id": course["semester_id"],
        "score": score,
        "credits": credits,
        "grade_type": "final",
    }
    payload.update(overrides)
    response = await client.post("/api/v1/grades", headers=headers, json=payload)
    assert response.status_code == 201, response.text
    return response.json()


async def test_exam_crud_validation_ownership_and_reminder_helper(client):
    """覆盖考试 CRUD、时间校验、他人 404 和提醒 helper 的确认状态过滤。"""
    owner = await create_test_user("exam-owner@example.com")
    owner_headers = auth_headers(await login(client, "exam-owner@example.com"))
    semester = await _create_semester(client, owner_headers)
    course = await _create_course(client, owner_headers, semester["id"], "高等数学")

    ddl_response = await client.post(
        "/api/v1/ddls",
        headers=owner_headers,
        json={
            "course_id": course["id"],
            "title": "期末考试待办",
            "kind": "exam",
            "due_at": "2027-01-10T01:00:00Z",
        },
    )
    assert ddl_response.status_code == 201, ddl_response.text
    ddl_id = ddl_response.json()["id"]

    created = await client.post(
        "/api/v1/exams",
        headers=owner_headers,
        json={
            "course_id": course["id"],
            "ddl_id": ddl_id,
            "title": "高等数学期末考试",
            "start_at": "2027-01-10T01:00:00Z",
            "end_at": "2027-01-10T03:00:00Z",
            "location": "教学楼 A101",
            "seat": "12 排 08 号",
            "scope_text": "第 1~8 章",
            "source": "manual",
        },
    )
    assert created.status_code == 201, created.text
    exam = created.json()
    assert exam["semester_id"] == semester["id"]
    assert exam["course_name"] == "高等数学"
    assert exam["confirmation_status"] == "confirmed"
    assert exam["confirmed_at"] is not None
    assert exam["ddl_id"] == ddl_id

    pending = await client.post(
        "/api/v1/exams",
        headers=owner_headers,
        json={
            "course_id": course["id"],
            "title": "待核对考试",
            "start_at": "2027-01-12T01:00:00Z",
            "confirmation_status": "pending",
        },
    )
    assert pending.status_code == 201, pending.text

    default_list = await client.get("/api/v1/exams", headers=owner_headers)
    assert default_list.status_code == 200, default_list.text
    assert [item["id"] for item in default_list.json()] == [exam["id"]]

    all_list = await client.get("/api/v1/exams?confirmation_status=all", headers=owner_headers)
    assert len(all_list.json()) == 2

    detail = await client.get(f"/api/v1/exams/{exam['id']}", headers=owner_headers)
    assert detail.status_code == 200
    assert detail.json()["seat"] == "12 排 08 号"

    updated = await client.patch(
        f"/api/v1/exams/{exam['id']}",
        headers=owner_headers,
        json={"seat": "12 排 09 号", "location": "教学楼 B202"},
    )
    assert updated.status_code == 200, updated.text
    assert updated.json()["seat"] == "12 排 09 号"

    invalid_end = await client.post(
        "/api/v1/exams",
        headers=owner_headers,
        json={
            "course_id": course["id"],
            "title": "结束时间非法",
            "start_at": "2027-01-11T01:00:00Z",
            "end_at": "2027-01-11T01:00:00Z",
        },
    )
    assert invalid_end.status_code == 400
    assert invalid_end.json()["error"]["code"] == "INVALID_EXAM_TIME"

    naive_time = await client.post(
        "/api/v1/exams",
        headers=owner_headers,
        json={
            "course_id": course["id"],
            "title": "无时区考试",
            "start_at": "2027-01-11T09:00:00",
        },
    )
    assert naive_time.status_code == 400
    assert naive_time.json()["error"]["code"] == "TIMEZONE_REQUIRED"

    # 通过独立会话直接验证 scheduler 可选 helper 的确认状态、时间窗和 DDL 信息。
    async with TestSessionFactory() as session:
        upcoming = await list_upcoming_exam_details(
            session,
            owner.id,
            start_after=datetime(2026, 9, 1, tzinfo=UTC),
            start_before=datetime(2027, 2, 1, tzinfo=UTC),
        )
        assert [item.id for item in upcoming] == [uuid.UUID(exam["id"])]
        assert upcoming[0].ddl_id == uuid.UUID(ddl_id)

    other = await create_test_user("exam-other@example.com")
    other_headers = auth_headers(await login(client, "exam-other@example.com"))
    forbidden = await client.get(f"/api/v1/exams/{exam['id']}", headers=other_headers)
    assert forbidden.status_code == 404
    forbidden_patch = await client.patch(
        f"/api/v1/exams/{exam['id']}", headers=other_headers, json={"title": "越权"}
    )
    assert forbidden_patch.status_code == 404
    forbidden_delete = await client.delete(f"/api/v1/exams/{exam['id']}", headers=other_headers)
    assert forbidden_delete.status_code == 404
    forbidden_create = await client.post(
        "/api/v1/exams",
        headers=other_headers,
        json={
            "course_id": course["id"],
            "title": "使用他人课程",
            "start_at": "2027-01-11T01:00:00Z",
        },
    )
    assert forbidden_create.status_code == 404
    assert other.id != owner.id

    deleted = await client.delete(f"/api/v1/exams/{exam['id']}", headers=owner_headers)
    assert deleted.status_code == 204
    missing = await client.get(f"/api/v1/exams/{exam['id']}", headers=owner_headers)
    assert missing.status_code == 404


async def test_grade_crud_validation_and_cross_user_isolation(client):
    """覆盖成绩 CRUD、分数/学分/时区/学期校验及他人成绩 404。"""
    owner = await create_test_user("grade-owner@example.com")
    owner_headers = auth_headers(await login(client, "grade-owner@example.com"))
    semester = await _create_semester(client, owner_headers)
    math = await _create_course(client, owner_headers, semester["id"], "高等数学")

    created = await _create_grade(
        client,
        owner_headers,
        math,
        score=80,
        credits=4,
        exam_batch="2026 期末",
    )
    grade_id = created["id"]
    assert created["score"] == 80.0
    assert created["credits"] == 4.0
    assert created["is_passed"] is True
    assert created["course_name"] == "高等数学"

    async with TestSessionFactory() as session:
        stored = await session.get(CourseGrade, uuid.UUID(grade_id))
        assert stored is not None
        assert stored.user_id == owner.id
        assert stored.score == Decimal("80.00")
        assert stored.credits == Decimal("4.00")

    listed = await client.get("/api/v1/grades", headers=owner_headers)
    assert listed.status_code == 200
    assert len(listed.json()) == 1

    detail = await client.get(f"/api/v1/grades/{grade_id}", headers=owner_headers)
    assert detail.status_code == 200
    assert detail.json()["exam_batch"] == "2026 期末"

    failed = await client.patch(
        f"/api/v1/grades/{grade_id}", headers=owner_headers, json={"score": 59}
    )
    assert failed.status_code == 200, failed.text
    assert failed.json()["score"] == 59.0
    assert failed.json()["is_passed"] is False

    forced_pass = await client.patch(
        f"/api/v1/grades/{grade_id}",
        headers=owner_headers,
        json={"is_passed": True},
    )
    assert forced_pass.status_code == 200
    assert forced_pass.json()["is_passed"] is True

    for score in (-1, 101):
        invalid_score = await client.post(
            "/api/v1/grades",
            headers=owner_headers,
            json={"course_id": math["id"], "score": score, "credits": 3},
        )
        assert invalid_score.status_code == 422

    invalid_credits = await client.post(
        "/api/v1/grades",
        headers=owner_headers,
        json={"course_id": math["id"], "score": 80, "credits": -0.5},
    )
    assert invalid_credits.status_code == 422

    naive_recorded = await client.post(
        "/api/v1/grades",
        headers=owner_headers,
        json={
            "course_id": math["id"],
            "score": 80,
            "credits": 3,
            "recorded_at": "2027-01-20T10:00:00",
        },
    )
    assert naive_recorded.status_code == 400
    assert naive_recorded.json()["error"]["code"] == "TIMEZONE_REQUIRED"

    other_semester = await _create_semester(
        client,
        owner_headers,
        name="2027 春季",
        start="2027-02-22",
    )
    mismatch = await client.post(
        "/api/v1/grades",
        headers=owner_headers,
        json={
            "course_id": math["id"],
            "semester_id": other_semester["id"],
            "score": 80,
            "credits": 3,
        },
    )
    assert mismatch.status_code == 400
    assert mismatch.json()["error"]["code"] == "SEMESTER_MISMATCH"

    await create_test_user("grade-other@example.com")
    other_headers = auth_headers(await login(client, "grade-other@example.com"))
    assert (
        await client.get(f"/api/v1/grades/{grade_id}", headers=other_headers)
    ).status_code == 404
    assert (
        await client.patch(f"/api/v1/grades/{grade_id}", headers=other_headers, json={"score": 100})
    ).status_code == 404
    assert (
        await client.delete(f"/api/v1/grades/{grade_id}", headers=other_headers)
    ).status_code == 404
    forbidden_create = await client.post(
        "/api/v1/grades",
        headers=other_headers,
        json={"course_id": math["id"], "score": 90, "credits": 3},
    )
    assert forbidden_create.status_code == 404

    deleted = await client.delete(f"/api/v1/grades/{grade_id}", headers=owner_headers)
    assert deleted.status_code == 204
    assert (
        await client.get(f"/api/v1/grades/{grade_id}", headers=owner_headers)
    ).status_code == 404


async def test_summary_formula_update_retake_and_cumulative(client):
    """用独立固定期望值验证学分、均分、绩点、修改重算、重修和累计筛选。"""
    await create_test_user("gpa@example.com")
    headers = auth_headers(await login(client, "gpa@example.com"))
    fall = await _create_semester(client, headers)
    math = await _create_course(client, headers, fall["id"], "高等数学")
    english = await _create_course(client, headers, fall["id"], "大学英语")

    empty = await client.get(f"/api/v1/grades/summary?semester_id={fall['id']}", headers=headers)
    assert empty.status_code == 200, empty.text
    assert empty.json()["has_data"] is False
    assert empty.json()["gpa"] == 0.0
    assert empty.json()["pass_rate"] is None
    assert "待学校确认" in empty.json()["rule_warning"]

    math_grade = await _create_grade(client, headers, math, 90, 4)
    await _create_grade(client, headers, english, 80, 2)

    first = await client.get(
        f"/api/v1/grades/summary?semester_id={fall['id']}&scale=4.0", headers=headers
    )
    assert first.status_code == 200, first.text
    body = first.json()
    # 90 -> 4.0，80 -> 3.0；均分 (90*4+80*2)/6=86.67，绩点 (4*4+3*2)/6=3.67。
    assert body["record_count"] == 2
    assert body["course_count"] == 2
    assert body["attempted_credits"] == 6.0
    assert body["earned_credits"] == 6.0
    assert body["passed_records"] == 2
    assert body["failed_records"] == 0
    assert body["pass_rate"] == 1.0
    assert body["weighted_average"] == 86.67
    assert body["gpa"] == 3.67
    assert body["scale"] == 4.0
    assert body["rule_version"] == "generic-4.0-v1"
    assert body["record_policy"] == "all_records"

    updated = await client.patch(
        f"/api/v1/grades/{math_grade['id']}", headers=headers, json={"score": 85}
    )
    assert updated.status_code == 200

    after_update = await client.get("/api/v1/grades/summary", headers=headers)
    # 修改为 85 后均分 (85*4+80*2)/6=83.33，绩点 (3.7*4+3*2)/6=3.47。
    assert after_update.json()["weighted_average"] == 83.33
    assert after_update.json()["gpa"] == 3.47

    # 同一高数再录入一条 70 分重修记录，三条记录全部计入而不是取最高分。
    await _create_grade(
        client,
        headers,
        math,
        70,
        4,
        grade_type="retake",
        exam_batch="2027 重修",
    )
    retake = await client.get(f"/api/v1/grades/summary?semester_id={fall['id']}", headers=headers)
    # 70 分在 4.0 默认规则中对应 2.0；均分 78.0，绩点 (3.7*4+3*2+2*4)/10=2.88。
    assert retake.json()["record_count"] == 3
    assert retake.json()["course_count"] == 2
    assert retake.json()["attempted_credits"] == 10.0
    assert retake.json()["weighted_average"] == 78.0
    assert retake.json()["gpa"] == 2.88

    five_scale = await client.get(
        f"/api/v1/grades/summary?semester_id={fall['id']}&scale=5.0", headers=headers
    )
    # 85 -> 4.0，80 -> 3.5，70 -> 2.5；(4*4+3.5*2+2.5*4)/10=3.3。
    assert five_scale.json()["gpa"] == 3.3
    assert five_scale.json()["scale"] == 5.0
    assert five_scale.json()["rule_version"] == "generic-5.0-v1"

    spring = await _create_semester(client, headers, name="2027 春季", start="2027-02-22")
    physics = await _create_course(client, headers, spring["id"], "大学物理")
    await _create_grade(client, headers, physics, 55, 3)

    spring_summary = await client.get(
        f"/api/v1/grades/summary?semester_id={spring['id']}", headers=headers
    )
    assert spring_summary.json()["record_count"] == 1
    assert spring_summary.json()["failed_records"] == 1
    assert spring_summary.json()["earned_credits"] == 0.0
    assert spring_summary.json()["attempted_credits"] == 3.0
    assert spring_summary.json()["gpa"] == 0.0

    cumulative = await client.get("/api/v1/grades/summary", headers=headers)
    # 累计 13 学分：均分 (780+165)/13=72.69；绩点 (28.8+0)/13=2.22。
    assert cumulative.json()["semester_id"] is None
    assert cumulative.json()["record_count"] == 4
    assert cumulative.json()["attempted_credits"] == 13.0
    assert cumulative.json()["earned_credits"] == 10.0
    assert cumulative.json()["passed_records"] == 3
    assert cumulative.json()["failed_records"] == 1
    assert cumulative.json()["pass_rate"] == 0.75
    assert cumulative.json()["weighted_average"] == 72.69
    assert cumulative.json()["gpa"] == 2.22

    filtered = await client.get(
        f"/api/v1/grades?semester_id={fall['id']}&grade_type=retake", headers=headers
    )
    assert filtered.status_code == 200
    assert len(filtered.json()) == 1
    assert filtered.json()[0]["exam_batch"] == "2027 重修"


def test_default_gpa_score_boundaries():
    """固定验证 4.0/5.0 每个关键下限及其前一个分数的落点。"""
    rule4 = get_gpa_rule(4.0)
    expected4 = {
        "0": 0.0,
        "59.99": 0.0,
        "60": 1.0,
        "63.99": 1.0,
        "64": 1.5,
        "68": 2.0,
        "72": 2.3,
        "75": 2.7,
        "78": 3.0,
        "82": 3.3,
        "85": 3.7,
        "89.99": 3.7,
        "90": 4.0,
        "100": 4.0,
    }
    for score, expected in expected4.items():
        assert float(grade_point_for_score(Decimal(score), rule4)) == expected

    rule5 = get_gpa_rule(5.0)
    expected5 = {
        "59.99": 0.0,
        "60": 1.0,
        "65": 2.0,
        "70": 2.5,
        "75": 3.0,
        "80": 3.5,
        "85": 4.0,
        "90": 4.5,
        "94.99": 4.5,
        "95": 5.0,
        "100": 5.0,
    }
    for score, expected in expected5.items():
        assert float(grade_point_for_score(Decimal(score), rule5)) == expected


def test_gpa_rules_environment_override(monkeypatch):
    """验证环境变量可覆盖指定分制，同时保留未覆盖分制的默认规则。"""
    custom = {
        "4.0": {
            "scale": 4.0,
            "name": "测试学校 4.0",
            "version": "test-school-v1",
            "pass_score": 50,
            "warning": "仅用于测试的自定义规则",
            "bands": [
                {"min_score": 0, "gpa": 0},
                {"min_score": 50, "gpa": 2.0},
                {"min_score": 90, "gpa": 4.0},
            ],
        }
    }
    monkeypatch.setenv("XUEWEI_GPA_RULES_JSON", json.dumps(custom, ensure_ascii=False))
    rule = get_gpa_rule(4.0)
    assert rule["name"] == "测试学校 4.0"
    assert rule["version"] == "test-school-v1"
    assert rule["pass_score"] == 50.0
    assert grade_point_for_score(Decimal("89.99"), rule) == Decimal("2.0")
    assert grade_point_for_score(Decimal("90"), rule) == Decimal("4.0")
    assert get_gpa_rule(5.0)["version"] == "generic-5.0-v1"

    monkeypatch.setenv("XUEWEI_GPA_RULES_JSON", "{not-json")
    with pytest.raises(AppError) as exc_info:
        get_gpa_rule(4.0)
    assert exc_info.value.code == "GPA_RULES_INVALID"
