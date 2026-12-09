"""ARQ 后台任务入队；未启用时返回 None，由接口明确显示任务未排队。"""

from arq import create_pool
from arq.connections import RedisSettings

from app.core.config import settings


async def enqueue_job(task_name: str, *args, **kwargs) -> str | None:
    """提交后台任务；Redis 故障时返回 None，不让已提交的业务数据回滚成 500。

    调用方必须把 None 当作“未排队”处理；不能声称任务一定会执行。
    """
    if not settings.arq_enabled:
        return None
    redis = None
    try:
        redis = await create_pool(RedisSettings.from_dsn(settings.redis_url))
        job = await redis.enqueue_job(task_name, *args, **kwargs)
        return job.job_id if job else None
    except Exception:
        # 队列不可用时由调用方保留可重试状态，定时扫描下一轮依靠幂等键补偿。
        return None
    finally:
        if redis is not None:
            await redis.aclose()
