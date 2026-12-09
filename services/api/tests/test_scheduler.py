"""确定性提醒调度测试：不依赖当前真实时间，不访问推送厂商。"""

from datetime import UTC, datetime, timedelta

from sqlalchemy import select

from app.models.ddl import Ddl
from app.models.notification import Notification, Rule
from app.modules.notification.scheduler import scan_and_notify
from app.modules.notification.service import is_quiet_hours
from tests.conftest import create_test_user


async def test_quiet_hours_can_be_explicitly_disabled():
    """用户关闭夜间静音后，即使系统有默认时段也不再拦截推送。"""
    user = await create_test_user("quiet-off@example.com")
    at_night = datetime(2026, 12, 4, 15, 0, tzinfo=UTC)  # 上海 23:00
    assert is_quiet_hours(user, at_night) is True

    user.preferences = {"quiet_enabled": False}
    assert is_quiet_hours(user, at_night) is False

    user.preferences = {"quiet_enabled": True}
    user.quiet_start = None
    user.quiet_end = None
    assert is_quiet_hours(user, at_night) is True


async def test_ddl_reminder_idempotent_and_quiet_hours(db):
    """24 小时档只创建一次；同一时间重复扫描不会重复通知。"""
    user = await create_test_user()
    rule = Rule(
        user_id=None,
        name="DDL 前 24 小时",
        trigger_type="ddl_24h",
        condition={"hours_before": 24, "window_minutes": 5},
        action="show_ddl",
        channel="inapp",
        priority=75,
        enabled=True,
        cooldown_min=1440,
    )
    db.add(rule)
    current = datetime(2026, 12, 4, 12, 0, tzinfo=UTC)  # 上海 20:00
    ddl = Ddl(
        user_id=user.id,
        title="第三章习题",
        kind="homework",
        hardness="hard",
        due_at=current + timedelta(hours=24),
        status="pending",
        source="manual",
    )
    db.add(ddl)
    await db.commit()

    first = await scan_and_notify(db, at=current)
    second = await scan_and_notify(db, at=current + timedelta(minutes=1))
    assert first["ddl"] == 1
    assert second["ddl"] == 0
    notifications = list(
        (await db.scalars(select(Notification).where(Notification.user_id == user.id))).all()
    )
    assert len(notifications) == 1
    assert notifications[0].payload["ddl_id"] == str(ddl.id)


async def test_no_reminder_outside_window(db):
    """距离截止还很远时不得提前打扰用户。"""
    user = await create_test_user("far@example.com")
    db.add(
        Rule(
            user_id=None,
            name="DDL 前 24 小时",
            trigger_type="ddl_24h",
            condition={"window_minutes": 5},
            action="show_ddl",
            channel="inapp",
            priority=75,
            enabled=True,
        )
    )
    current = datetime(2026, 12, 4, 12, 0, tzinfo=UTC)
    db.add(
        Ddl(
            user_id=user.id,
            title="很远的作业",
            due_at=current + timedelta(days=10),
            status="pending",
            source="manual",
        )
    )
    await db.commit()
    stats = await scan_and_notify(db, at=current)
    assert stats["ddl"] == 0
