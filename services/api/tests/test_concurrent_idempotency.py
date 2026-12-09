"""并发结束专注的行锁回归测试。"""

import asyncio

from sqlalchemy import select

from app.core.time import now_utc
from app.models.ddl import Ddl
from app.models.study import FocusSession, TaskSubtask
from app.modules.study.focus import end_focus
from app.schemas.study import FocusEndRequest
from tests.conftest import TestSessionFactory, create_test_user


async def test_concurrent_focus_end_only_records_usage_once(db):
    """两个独立会话同时结束同一会话时，只回写一次子任务实际用时。"""
    user = await create_test_user("focus-concurrent@example.com")
    async with TestSessionFactory() as setup:
        ddl = Ddl(user_id=user.id, title="并发测试 Ddl", status="pending")
        setup.add(ddl)
        await setup.flush()
        subtask = TaskSubtask(user_id=user.id, ddl_id=ddl.id, title="并发测试子任务", position=0)
        setup.add(subtask)
        await setup.commit()
        subtask_id = subtask.id

    async with TestSessionFactory() as first, TestSessionFactory() as second:
        current = now_utc()
        session = FocusSession(
            user_id=user.id,
            client_session_id="concurrent-focus-0001",
            subtask_id=subtask_id,
            status="active",
            planned_minutes=25,
            focus_seconds=60,
            started_at=current,
            last_resumed_at=current,
        )
        first.add(session)
        await first.commit()
        session_id = session.id

        results = await asyncio.gather(
            end_focus(first, user.id, session_id, FocusEndRequest()),
            end_focus(second, user.id, session_id, FocusEndRequest()),
            return_exceptions=True,
        )
        assert all(not isinstance(result, Exception) for result in results), results

    async with TestSessionFactory() as check:
        subtask = await check.scalar(select(TaskSubtask).where(TaskSubtask.id == subtask_id))
        assert subtask.actual_seconds > 0
        # 初始 focus_seconds=60；结束时只允许再结算一次，不能两份相加。
        assert subtask.actual_seconds < 180
