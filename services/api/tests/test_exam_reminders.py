"""考试详情提醒与关联 DDL 的去重测试。"""

from datetime import UTC, datetime, timedelta

from sqlalchemy import select

from app.models.academic import Course, Semester
from app.models.ddl import Ddl
from app.models.exam import Exam
from app.models.notification import Notification, Rule
from app.models.user import User
from app.modules.notification.scheduler import scan_and_notify
from tests.conftest import TestSessionFactory, create_test_user


async def test_exam_detail_reminder_dedupes_linked_ddl(client, db):
    """已确认考试关联 DDL 时，只由 exams 表创建一条提醒。"""
    await create_test_user("exam-reminder@example.com")
    async with TestSessionFactory() as session:
        user = await session.scalar(select(User).where(User.email == "exam-reminder@example.com"))
        semester = Semester(
            user_id=user.id,
            name="提醒测试学期",
            start_date=datetime(2026, 9, 7).date(),
            end_date=datetime(2027, 1, 17).date(),
            total_weeks=19,
        )
        session.add(semester)
        await session.flush()
        course = Course(user_id=user.id, semester_id=semester.id, name="提醒测试课")
        session.add(course)
        await session.flush()
        start = datetime.now(UTC) + timedelta(days=2)
        ddl = Ddl(
            user_id=user.id,
            course_id=course.id,
            title="期末考试",
            kind="exam",
            due_at=start,
            status="pending",
        )
        session.add(ddl)
        await session.flush()
        session.add(
            Exam(
                user_id=user.id,
                course_id=course.id,
                semester_id=semester.id,
                ddl_id=ddl.id,
                title="期末考试",
                start_at=start,
                confirmation_status="confirmed",
                status="scheduled",
            )
        )
        await session.commit()

    db.add(
        Rule(
            user_id=None,
            name="考试前 3 天和 1 天",
            trigger_type="exam_reminder",
            condition={"days_before": [3, 1]},
            action="show_exam",
            channel="inapp",
            priority=85,
            enabled=True,
            cooldown_min=1440,
        )
    )
    await db.commit()
    # 使用测试会话直接扫描，避免 ASGI 请求会话与独立会话的事务隔离。
    result = await scan_and_notify(db)
    assert result["exam"] == 1
    notifications = list(await db.scalars(select(Notification)))
    exam_notifications = [item for item in notifications if item.type == "exam_reminder"]
    assert len(exam_notifications) == 1
    assert exam_notifications[0].payload.get("exam_id")

    again = await scan_and_notify(db)
    assert again["exam"] == 0
    assert len(list(await db.scalars(select(Notification)))) == 1
