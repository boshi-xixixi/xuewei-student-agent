"""Excel 课表候选解析测试。"""

import io

from tests.conftest import auth_headers, create_test_user, login
from tests.test_academic import setup_semester


async def test_excel_candidates_and_row_warnings(client):
    """合法行合并为课程候选，错误行带行号警告，不直接写库。"""
    from openpyxl import Workbook

    await create_test_user("excel@example.com")
    headers = auth_headers(await login(client, "excel@example.com"))
    semester_id = await setup_semester(client, headers)
    workbook = Workbook()
    sheet = workbook.active
    sheet.append(["课程名称", "教师", "教室", "星期", "开始节次", "结束节次", "周次"])
    sheet.append(["高等数学", "张老师", "A101", "周一", 1, 2, "1-16"])
    sheet.append(["高等数学", "张老师", "A101", "周三", 3, 4, "1,3,5"])
    sheet.append(["错误课程", "李老师", "B201", "星期八", 1, 2, "all"])
    output = io.BytesIO()
    workbook.save(output)

    response = await client.post(
        "/api/v1/timetable/import-excel",
        headers=headers,
        data={"semester_id": semester_id},
        files={
            "file": (
                "timetable.xlsx",
                output.getvalue(),
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            )
        },
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert len(body["candidates"]) == 1
    sessions = body["candidates"][0]["sessions"]
    assert [item["weekday"] for item in sessions] == [1, 3]
    assert sessions[1]["week_numbers"] == [1, 3, 5]
    assert any("第 4 行" in warning for warning in body["warnings"])

    template = await client.get("/api/v1/timetable/excel-template", headers=headers)
    assert template.status_code == 200
    assert template.content[:2] == b"PK"

    # 候选可直接确认导入，自定义周次不能被丢弃。
    imported = await client.post(
        "/api/v1/timetable/import",
        headers=headers,
        json={"semester_id": semester_id, "courses": body["candidates"]},
    )
    assert imported.status_code == 201, imported.text
    sessions = await client.get("/api/v1/schedule/week?week=3", headers=headers)
    assert sessions.status_code == 200, sessions.text
    # 第 3 周：周一的 1-16 周课程和周三的 1,3,5 周课程都应出现。
    assert sum(len(day["courses"]) for day in sessions.json()["days"]) == 2
