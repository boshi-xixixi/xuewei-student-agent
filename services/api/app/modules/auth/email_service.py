"""密码找回、邮箱验证和更换邮箱的一次性令牌业务。"""

import hashlib
import hmac
import secrets
from datetime import timedelta

from sqlalchemy import select

from app.core.config import settings
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.account import EmailToken
from app.models.user import User
from app.services.email import send_email


def hash_token(token: str) -> str:
    """对明文令牌做 SHA-256；数据库泄露后不能直接使用令牌。"""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


async def create_email_token(db, user: User, purpose: str, new_email: str | None = None):
    """生成验证码和链接令牌；使同用途旧令牌失效，降低邮件重放风险。"""
    old_tokens = list(
        await db.scalars(
            select(EmailToken).where(
                EmailToken.user_id == user.id,
                EmailToken.purpose == purpose,
                EmailToken.used_at.is_(None),
            )
        )
    )
    for old in old_tokens:
        old.used_at = now_utc()
    code = f"{secrets.randbelow(1_000_000):06d}"
    expires_at = now_utc() + timedelta(minutes=settings.email_token_ttl_minutes)
    record = EmailToken(
        user_id=user.id,
        purpose=purpose,
        token_hash=hash_token(code),
        new_email=new_email,
        expires_at=expires_at,
    )
    db.add(record)
    await db.commit()
    # 新验证码代表一次新的尝试窗口；此前旧码的失败次数不应继续锁定新码。
    from app.core.ratelimit import clear_failures

    await clear_failures("email_code", f"{purpose}:{user.id}")
    return code, code, expires_at


async def send_verification_email(db, user: User, purpose: str = "verify_email") -> str | None:
    """发送验证码；开发/测试环境可返回调试码，生产只返回 None。"""
    code, token, expires_at = await create_email_token(db, user, purpose)
    minutes = settings.email_token_ttl_minutes
    if purpose == "reset_password":
        subject = "学委密码找回"
        body = f"你的密码重置验证码是 {code}，{minutes} 分钟内有效。若非本人操作，请忽略本邮件。"
    elif purpose == "change_email":
        subject = "学委更换邮箱验证"
        body = f"你的邮箱更换验证码是 {code}，{minutes} 分钟内有效。若非本人操作，请忽略本邮件。"
    else:
        subject = "学委邮箱验证"
        body = f"你的邮箱验证码是 {code}，{minutes} 分钟内有效。"
    try:
        await send_email(user.email, subject, body)
    except AppError:
        if settings.app_env not in {"development", "test"}:
            raise
    return code if settings.app_env in {"development", "test"} else None


async def consume_token(db, token: str, purpose: str, user_id=None) -> EmailToken:
    """校验并消费一次性令牌；连续失败 5 次后作废，避免 6 位验证码被枚举。"""
    from app.core.ratelimit import clear_failures

    subject = f"{purpose}:{user_id or 'anonymous'}"
    conditions = [
        EmailToken.purpose == purpose,
        EmailToken.used_at.is_(None),
        EmailToken.expires_at > now_utc(),
    ]
    if user_id is not None:
        conditions.append(EmailToken.user_id == user_id)
    records = list(
        await db.scalars(
            select(EmailToken).where(*conditions).order_by(EmailToken.created_at.desc()).limit(1)
        )
    )
    record = records[0] if records else None
    supplied_hash = hash_token(token)
    valid = record is not None and hmac.compare_digest(record.token_hash, supplied_hash)
    if not valid:
        # 没有有效令牌时不累计失败次数，直接提示重新获取；只有仍在尝试当前
        # 有效验证码时才需要防止 6 位数字被连续枚举。
        if record is not None:
            await _register_failed_attempt(db, subject, record)
        raise AppError("TOKEN_INVALID_OR_EXPIRED", "验证码无效或已过期，请重新获取", 400)
    await clear_failures("email_code", subject)
    record.used_at = now_utc()
    await db.flush()
    return record


async def _register_failed_attempt(db, subject: str, record: EmailToken | None) -> None:
    """记录验证码失败次数；达到上限时作废该用途当前有效令牌。"""
    from app.core.ratelimit import record_failure

    attempts = await record_failure(
        scope="email_code",
        subject=subject,
        limit=5,
        window_seconds=900,
    )
    if attempts >= 5 and record is not None and record.used_at is None:
        record.used_at = now_utc()
        await db.commit()
    if attempts >= 5:
        raise AppError("TOKEN_TOO_MANY_ATTEMPTS", "验证码错误次数过多，请重新获取", 429)


async def reset_password_with_code(db, email: str, code: str, new_password: str) -> None:
    """通过邮箱验证码重置密码，并撤销全部旧会话。"""
    from app.core.security import hash_password
    from app.modules.auth.service import revoke_all_sessions

    user = await db.scalar(select(User).where(User.email == email.strip().lower()))
    if user is None:
        raise AppError("TOKEN_INVALID_OR_EXPIRED", "验证码无效或已过期，请重新获取", 400)
    await consume_token(db, code, "reset_password", user.id)
    user.password_hash = hash_password(new_password)
    await revoke_all_sessions(db, user, commit=False)
    await db.commit()
