"""基于 Redis 的固定窗口限流，支持 IP、用户、邮箱和全局成本维度。"""

import hashlib
import time

from fastapi import Request

from app.core.config import settings
from app.core.errors import AppError

# 测试或单进程降级时使用的内存窗口；生产正常路径仍使用 Redis。
_memory_windows: dict[str, tuple[int, float]] = {}


def _client_ip(request: Request) -> str:
    """获取代理中间件校正后的客户端 IP，避免直接信任可伪造的请求头。"""
    return request.client.host if request.client else "unknown"


def _subject_hash(value: str) -> str:
    """对邮箱等标识做哈希，避免 Redis 键中直接出现用户邮箱。"""
    normalized = value.strip().lower().encode("utf-8")
    return hashlib.sha256(normalized).hexdigest()[:32]


def _reject_if_needed(key: str, count: int, limit: int) -> None:
    """超过窗口阈值时抛出统一 429。"""
    if count > limit:
        raise AppError("RATE_LIMITED", "操作过于频繁，请稍后再试", 429)


async def check_rate_limit(
    request: Request,
    bucket: str,
    limit: int,
    window_seconds: int,
    *,
    fail_closed: bool = False,
) -> None:
    """按客户端 IP 限流；Redis 故障时普通接口放行，高成本接口可 fail_closed。"""
    if not settings.rate_limit_enabled:
        return
    key = f"xuewei:rate:{bucket}:ip:{_client_ip(request)}"
    try:
        from redis.asyncio import Redis

        client = Redis.from_url(settings.redis_url, decode_responses=True)
        try:
            count = await client.incr(key)
            if count == 1:
                await client.expire(key, window_seconds)
            _reject_if_needed(key, count, limit)
        finally:
            await client.aclose()
    except AppError:
        raise
    except Exception as exc:
        if fail_closed and settings.is_production:
            raise AppError("RATE_LIMIT_UNAVAILABLE", "安全校验暂时不可用，请稍后重试", 503) from exc
        _memory_rate_limit(key, limit, window_seconds)


async def check_user_rate_limit(
    user_id,
    bucket: str,
    limit: int,
    window_seconds: int,
    *,
    fail_closed: bool = True,
) -> None:
    """按用户限制昂贵操作，避免多 IP 或代理池绕过单 IP 限制。"""
    if not settings.rate_limit_enabled:
        return
    key = f"xuewei:rate:{bucket}:user:{user_id}"
    await _check_subject_key(key, limit, window_seconds, fail_closed=fail_closed)


async def check_email_rate_limit(
    email: str,
    bucket: str,
    limit: int,
    window_seconds: int,
    *,
    fail_closed: bool = True,
) -> None:
    """按哈希后的邮箱限制找回密码等操作，防止同一账号被多 IP 轰炸。"""
    if not settings.rate_limit_enabled:
        return
    key = f"xuewei:rate:{bucket}:email:{_subject_hash(email)}"
    await _check_subject_key(key, limit, window_seconds, fail_closed=fail_closed)


async def _check_subject_key(
    key: str, limit: int, window_seconds: int, *, fail_closed: bool
) -> None:
    """对非 IP 主体执行固定窗口计数。"""
    try:
        from redis.asyncio import Redis

        client = Redis.from_url(settings.redis_url, decode_responses=True)
        try:
            count = await client.incr(key)
            if count == 1:
                await client.expire(key, window_seconds)
            _reject_if_needed(key, count, limit)
        finally:
            await client.aclose()
    except AppError:
        raise
    except Exception as exc:
        if fail_closed and settings.is_production:
            raise AppError("RATE_LIMIT_UNAVAILABLE", "安全校验暂时不可用，请稍后重试", 503) from exc
        _memory_rate_limit(key, limit, window_seconds)


def _memory_rate_limit(key: str, limit: int, window_seconds: int) -> None:
    """Redis 不可用时的进程内降级计数；重启会清空，不能替代分布式限流。"""
    now = time.monotonic()
    count, expires_at = _memory_windows.get(key, (0, 0.0))
    if expires_at <= now:
        count, expires_at = 0, now + window_seconds
    count += 1
    # 定期清理过期键，避免长期运行后无限增长。
    if len(_memory_windows) > 5000:
        for old_key, (_, old_expires) in list(_memory_windows.items())[:1000]:
            if old_expires <= now:
                _memory_windows.pop(old_key, None)
    _memory_windows[key] = (count, expires_at)
    _reject_if_needed(key, count, limit)


async def acquire_email_resend_lock(email: str, seconds: int) -> int:
    """尝试获取邮件重发锁；成功返回 0，锁仍有效时返回需等待的秒数。

    使用 SET NX EX 在发信前占位，发信失败时由调用方释放，避免并发请求
    同时绕过 60 秒间隔；生产 Redis 故障时 fail closed。
    """
    if not settings.rate_limit_enabled:
        return 0
    key = f"xuewei:resend:email:{_subject_hash(email)}"
    try:
        from redis.asyncio import Redis

        client = Redis.from_url(settings.redis_url, decode_responses=True)
        try:
            acquired = await client.set(key, "1", nx=True, ex=seconds)
            if acquired:
                return 0
            ttl = await client.ttl(key)
            return max(1, int(ttl) if ttl and ttl > 0 else seconds)
        finally:
            await client.aclose()
    except AppError:
        raise
    except Exception as exc:
        if settings.is_production:
            raise AppError("RATE_LIMIT_UNAVAILABLE", "安全校验暂时不可用，请稍后重试", 503) from exc
        now = time.monotonic()
        memory_key = f"memory-resend:{key}"
        _, expires_at = _memory_windows.get(memory_key, (0, 0.0))
        if expires_at > now:
            return max(1, int(expires_at - now + 0.999))
        _memory_windows[memory_key] = (1, now + seconds)
        return 0


async def release_email_resend_lock(email: str) -> None:
    """邮件发送失败时释放重发占位，允许用户立即重试。"""
    if not settings.rate_limit_enabled:
        return
    key = f"xuewei:resend:email:{_subject_hash(email)}"
    try:
        from redis.asyncio import Redis

        client = Redis.from_url(settings.redis_url, decode_responses=True)
        try:
            await client.delete(key)
        finally:
            await client.aclose()
    except Exception:
        # 释放失败最多让用户等待一个重发窗口，不改变发信失败响应。
        _memory_windows.pop(f"memory-resend:{key}", None)


async def record_failure(
    *,
    scope: str,
    subject: str,
    limit: int,
    window_seconds: int,
) -> int:
    """记录连续失败次数并在超限时作废相关凭证。

    返回当前失败次数。数据库事务由调用方控制；scope+subject 的哈希作为键，
    不保存明文邮箱。达到 limit 时由调用方将令牌标记为已使用。
    """
    # 失败锁定使用 Redis，避免给一次性令牌表增加大量状态列。
    # 生产 Redis 故障时不能无限尝试，因此 fail closed。
    if not settings.rate_limit_enabled:
        return 0
    key = f"xuewei:failure:{scope}:{_subject_hash(subject)}"
    try:
        from redis.asyncio import Redis

        client = Redis.from_url(settings.redis_url, decode_responses=True)
        try:
            count = await client.incr(key)
            if count == 1:
                await client.expire(key, window_seconds)
            return count
        finally:
            await client.aclose()
    except Exception as exc:
        if settings.is_production:
            raise AppError(
                "SECURITY_CHECK_UNAVAILABLE", "安全校验暂时不可用，请稍后重试", 503
            ) from exc
        now = time.monotonic()
        count, expires_at = _memory_windows.get(key, (0, 0.0))
        if expires_at <= now:
            count, expires_at = 0, now + window_seconds
        count += 1
        _memory_windows[key] = (count, expires_at)
        return count


async def clear_failures(scope: str, subject: str) -> None:
    """验证成功后清除失败计数；清理失败不影响已成功的业务操作。"""
    if not settings.rate_limit_enabled:
        return
    key = f"xuewei:failure:{scope}:{_subject_hash(subject)}"
    try:
        from redis.asyncio import Redis

        client = Redis.from_url(settings.redis_url, decode_responses=True)
        try:
            await client.delete(key)
        finally:
            await client.aclose()
    except Exception:
        return
