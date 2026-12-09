"""模型 token 用量记账；上游未返回 usage 时记 0，不估算成已消耗。"""

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.time import local_today
from app.models.recording import DailyUsage


async def record_llm_usage(
    db: AsyncSession,
    user_id,
    input_tokens: int | None,
    output_tokens: int | None,
    *,
    independent_commit: bool = False,
) -> None:
    """累加真实 token；independent_commit=True 时独立提交，避免 AI 解析失败回滚账单。

    普通调用可加入业务事务；已经拿到上游 usage 后，即使 JSON 解析失败，
    也应在抛出异常前以独立会话保存消耗。测试环境不能使用开发库 SessionFactory，
    因此默认仍复用传入会话，只有生产路径显式开启独立提交。
    """
    input_count = max(0, int(input_tokens or 0))
    output_count = max(0, int(output_tokens or 0))
    if not input_count and not output_count:
        return
    if independent_commit:
        from app.core.database import SessionFactory

        async with SessionFactory() as usage_db:
            await _add_llm_usage(usage_db, user_id, input_count, output_count)
            await usage_db.commit()
        return
    await _add_llm_usage(db, user_id, input_count, output_count)
    await db.flush()


async def _add_llm_usage(db: AsyncSession, user_id, input_count: int, output_count: int) -> None:
    """在指定会话中执行 token 累加，集中处理新 DailyUsage 的空默认值。"""
    usage_date = local_today()
    usage = await db.scalar(
        select(DailyUsage).where(DailyUsage.user_id == user_id, DailyUsage.usage_date == usage_date)
    )
    if usage is None:
        usage = DailyUsage(user_id=user_id, usage_date=usage_date)
        db.add(usage)
    usage.llm_input_tokens = (usage.llm_input_tokens or 0) + input_count
    usage.llm_output_tokens = (usage.llm_output_tokens or 0) + output_count
    usage.asr_cost_estimate = usage.asr_cost_estimate or 0
    usage.llm_cost_estimate = usage.llm_cost_estimate or 0


async def record_embedding_usage(db: AsyncSession, user_id, tokens: int | None) -> None:
    """记录 Embedding token；当前表没有独立列，先计入输入 token 并由模型字段区分成本。"""
    count = max(0, int(tokens or 0))
    if count:
        await record_llm_usage(db, user_id, count, 0)
