"""模型用量记账的回归测试。"""

from sqlalchemy import select

from app.core.time import local_today
from app.models.recording import DailyUsage
from app.modules.ai.usage import record_llm_usage
from tests.conftest import create_test_user


async def test_record_llm_usage_initializes_new_daily_row(db):
    """当天首次调用时，ORM 默认值尚未 flush，也要能正确累加 token。"""
    user = await create_test_user()

    await record_llm_usage(db, user.id, 120, 30)
    await db.commit()

    usage = await db.scalar(
        select(DailyUsage).where(
            DailyUsage.user_id == user.id,
            DailyUsage.usage_date == local_today(),
        )
    )
    assert usage is not None
    assert usage.llm_input_tokens == 120
    assert usage.llm_output_tokens == 30

    # 同一天第二次调用应在已有记录上继续累加，而不是覆盖。
    await record_llm_usage(db, user.id, 5, 2)
    await db.commit()
    await db.refresh(usage)
    assert usage.llm_input_tokens == 125
    assert usage.llm_output_tokens == 32
