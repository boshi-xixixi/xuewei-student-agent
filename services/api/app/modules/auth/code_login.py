"""匿名邮箱验证码的生成、发送、一次性校验与登录/自动注册。"""

import hmac
import secrets
from datetime import timedelta

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.errors import AppError
from app.core.ratelimit import (
    acquire_email_resend_lock,
    check_email_rate_limit,
    clear_failures,
    record_failure,
    release_email_resend_lock,
)
from app.core.security import hash_password
from app.core.time import now_utc
from app.models.email_code import EmailLoginCode
from app.models.user import User, UserProfile
from app.modules.auth.email_service import hash_token
from app.services.email import send_email

LOGIN_CODE_PURPOSE = "login_code"


async def send_login_code(
    db: AsyncSession, email: str, request_ip: str | None = None
) -> str | None:
    """发送六位登录码；发送成功后才持久化，失败时释放重发锁。"""
    normalized = email.strip().lower()
    wait_seconds = await acquire_email_resend_lock(normalized, settings.email_code_resend_seconds)
    if wait_seconds:
        raise AppError(
            "EMAIL_CODE_RESEND_TOO_SOON",
            f"验证码已发送，请 {wait_seconds} 秒后再试",
            429,
            {"retry_after": wait_seconds},
        )

    code = f"{secrets.randbelow(1_000_000):06d}"
    minutes = settings.email_code_ttl_minutes
    try:
        await send_email(
            normalized,
            "学委登录验证码",
            f"你的学委登录验证码是 {code}，{minutes} 分钟内有效。若非本人操作，请忽略本邮件。",
        )
    except AppError:
        await release_email_resend_lock(normalized)
        raise

    # 使同邮箱此前未使用的登录码失效；只存新码哈希，旧码不能继续重放。
    old_codes = list(
        await db.scalars(
            select(EmailLoginCode).where(
                EmailLoginCode.email == normalized,
                EmailLoginCode.purpose == LOGIN_CODE_PURPOSE,
                EmailLoginCode.used_at.is_(None),
            )
        )
    )
    now = now_utc()
    for old in old_codes:
        old.used_at = now
    record = EmailLoginCode(
        email=normalized,
        purpose=LOGIN_CODE_PURPOSE,
        token_hash=hash_token(code),
        expires_at=now + timedelta(minutes=minutes),
        request_ip=request_ip,
    )
    db.add(record)
    await db.commit()
    return code if settings.app_env in {"development", "test"} else None


async def consume_login_code(db: AsyncSession, email: str, code: str) -> None:
    """校验当前邮箱最新有效码；行锁与条件更新防止并发重复使用。"""
    normalized = email.strip().lower()
    record = await db.scalar(
        select(EmailLoginCode)
        .where(
            EmailLoginCode.email == normalized,
            EmailLoginCode.purpose == LOGIN_CODE_PURPOSE,
            EmailLoginCode.used_at.is_(None),
            EmailLoginCode.expires_at > now_utc(),
        )
        .order_by(EmailLoginCode.created_at.desc())
        .limit(1)
        .with_for_update()
    )
    if record is None:
        raise AppError("TOKEN_INVALID_OR_EXPIRED", "验证码无效或已过期，请重新获取", 400)

    if not hmac.compare_digest(record.token_hash, hash_token(code)):
        attempts = await record_failure(
            scope="email_login_code",
            subject=normalized,
            limit=5,
            window_seconds=300,
        )
        if attempts >= 5:
            record.used_at = now_utc()
            await db.commit()
            raise AppError("TOKEN_TOO_MANY_ATTEMPTS", "验证码错误次数过多，请重新获取", 429)
        raise AppError("TOKEN_INVALID_OR_EXPIRED", "验证码错误或已过期", 400)

    record.used_at = now_utc()
    await db.commit()
    await clear_failures("email_login_code", normalized)


async def get_or_create_code_user(db: AsyncSession, email: str) -> tuple[User, bool]:
    """验证码通过后查找用户；未注册账号是否创建由调用方的注册开关决定。"""
    normalized = email.strip().lower()
    user = await db.scalar(select(User).where(User.email == normalized))
    if user is not None:
        if user.status != "active":
            raise AppError("ACCOUNT_DISABLED", "账号不存在或已停用", 403)
        user.email_verified_at = user.email_verified_at or now_utc()
        await db.commit()
        return user, False

    user = User(
        email=normalized,
        # 验证码账号仍保留不可用于密码登录的随机强哈希；以后可自行设置密码。
        password_hash=hash_password(secrets.token_urlsafe(32) + "Aa1"),
        role="student",
        status="active",
        email_verified_at=now_utc(),
        display_name=normalized.split("@", 1)[0][:80],
    )
    db.add(user)
    try:
        await db.flush()
        db.add(UserProfile(user_id=user.id))
        await db.commit()
    except IntegrityError as exc:
        # 同一邮箱的两个并发首次登录可能同时通过查询；回滚后读取已创建账号。
        await db.rollback()
        existing = await db.scalar(select(User).where(User.email == normalized))
        if existing is None:
            raise AppError("EMAIL_ALREADY_EXISTS", "账号创建冲突，请重试", 409) from exc
        user = existing
    await db.refresh(user)
    return user, True


async def guard_email_code_send(email: str) -> None:
    """按邮箱限制发信总量，避免同一地址被多 IP 用作邮件轰炸目标。"""
    await check_email_rate_limit(email, "email_code_send", 10, 3600)
