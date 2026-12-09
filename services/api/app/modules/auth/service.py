"""账号业务：注册、登录、刷新轮换、退出与资料维护。"""

import uuid
from datetime import datetime, timedelta

import jwt
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.errors import AppError
from app.core.security import (
    create_access_token,
    create_refresh_token,
    decode_token,
    dummy_verify_password,
    hash_password,
    verify_password,
)
from app.core.time import now_utc
from app.models.notification import SystemFlag
from app.models.user import AuthSession, User, UserProfile
from app.schemas.auth import LoginRequest, RegisterRequest


async def get_registration_flag(db: AsyncSession) -> bool:
    """读取新用户注册开关；没有配置时默认关闭，符合邀请制。"""
    flag = await db.scalar(select(SystemFlag).where(SystemFlag.key == "registration_enabled"))
    return bool(flag and flag.enabled)


async def create_user(db: AsyncSession, data: RegisterRequest, role: str = "student") -> User:
    """创建账号并初始化空画像；邮箱统一小写，避免重复账号大小写绕过。"""
    email = str(data.email).strip().lower()
    existing = await db.scalar(select(User).where(User.email == email))
    if existing is not None:
        raise AppError("EMAIL_ALREADY_EXISTS", "这个邮箱已经注册过", 409)
    user = User(
        email=email,
        password_hash=hash_password(data.password),
        display_name=data.display_name,
        role=role,
        status="active",
    )
    db.add(user)
    try:
        await db.flush()
    except IntegrityError as exc:
        # 两个并发注册可能同时通过预查询；回滚后按唯一约束返回稳定业务错误。
        await db.rollback()
        raise AppError("EMAIL_ALREADY_EXISTS", "这个邮箱已经注册过", 409) from exc
    db.add(UserProfile(user_id=user.id))
    await db.commit()
    await db.refresh(user)
    return user


async def authenticate(db: AsyncSession, data: LoginRequest) -> User:
    """校验邮箱密码；无论账号是否存在都执行密码校验，降低时序枚举风险。"""
    email = str(data.email).strip().lower()
    user = await db.scalar(select(User).where(User.email == email))
    if user is None:
        dummy_verify_password(data.password)
        valid = False
    else:
        valid = verify_password(data.password, user.password_hash)
    if user is None or not valid:
        raise AppError("INVALID_CREDENTIALS", "邮箱或密码不正确", 401)
    if user.status != "active":
        raise AppError("ACCOUNT_DISABLED", "账号已停用，请联系学委管理员", 403)
    return user


def _create_session_access_token(user: User, session_id: uuid.UUID) -> tuple[str, datetime]:
    """签发携带 sid 的访问令牌；sid 指向当前刷新会话，便于设备管理识别。"""
    access_token, access_expires = create_access_token(user.id, user.token_version)
    # 核心安全模块暂不扩展签名参数，这里复用其已校验的标准载荷后追加 sid 并重新签名。
    payload = decode_token(access_token, "access")
    payload["sid"] = str(session_id)
    token = jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)
    return token, access_expires


async def issue_token_pair(
    db: AsyncSession,
    user: User,
    platform: str | None = None,
    device_name: str | None = None,
) -> tuple[str, str, datetime, datetime]:
    """创建访问令牌和可撤销刷新会话，并把新会话 ID 写入访问令牌。"""
    refresh_jti = uuid.uuid4()
    session_id = uuid.uuid4()
    refresh_expires = now_utc() + timedelta(days=settings.jwt_refresh_days)
    db.add(
        AuthSession(
            id=session_id,
            user_id=user.id,
            refresh_jti=refresh_jti,
            platform=platform,
            device_name=device_name,
            expires_at=refresh_expires,
        )
    )
    access_token, access_expires = _create_session_access_token(user, session_id)
    user.last_active_at = now_utc()
    await db.commit()
    refresh_token = create_refresh_token(user.id, user.token_version, refresh_jti, refresh_expires)
    return access_token, refresh_token, access_expires, refresh_expires


async def rotate_refresh_token(
    db: AsyncSession, refresh_token: str
) -> tuple[User, str, str, datetime, datetime]:
    """校验并轮换刷新令牌，旧会话立即撤销；检测到重放时撤销该用户全部会话。"""
    payload = decode_token(refresh_token, "refresh")
    user_id = uuid.UUID(payload["sub"])
    jti = uuid.UUID(payload["jti"])
    user = await db.get(User, user_id)
    if user is None or user.status != "active" or user.token_version != payload.get("ver"):
        raise AppError("TOKEN_REVOKED", "登录状态已失效，请重新登录", 401)
    session = await db.scalar(select(AuthSession).where(AuthSession.refresh_jti == jti))
    if session is None or session.user_id != user.id:
        raise AppError("INVALID_REFRESH_TOKEN", "刷新凭证无效", 401)
    if session.revoked_at is not None:
        # 已撤销令牌再次出现，可能是令牌被盗用；全局撤销，要求重新登录。
        await revoke_all_sessions(db, user)
        raise AppError("REFRESH_REUSE_DETECTED", "登录状态异常，请重新登录", 401)
    if session.expires_at <= now_utc():
        raise AppError("TOKEN_EXPIRED", "登录已过期，请重新登录", 401)

    session.revoked_at = now_utc()
    new_jti = uuid.uuid4()
    new_session_id = uuid.uuid4()
    refresh_expires = now_utc() + timedelta(days=settings.jwt_refresh_days)
    db.add(
        AuthSession(
            id=new_session_id,
            user_id=user.id,
            refresh_jti=new_jti,
            platform=session.platform,
            device_name=session.device_name,
            expires_at=refresh_expires,
        )
    )
    access_token, access_expires = _create_session_access_token(user, new_session_id)
    await db.commit()
    new_refresh = create_refresh_token(user.id, user.token_version, new_jti, refresh_expires)
    return user, access_token, new_refresh, access_expires, refresh_expires


async def revoke_refresh_token(db: AsyncSession, refresh_token: str) -> None:
    """退出当前刷新会话；无效令牌在退出场景下也按成功处理，避免泄漏会话状态。"""
    try:
        payload = decode_token(refresh_token, "refresh")
    except AppError:
        return
    jti = uuid.UUID(payload["jti"])
    session = await db.scalar(select(AuthSession).where(AuthSession.refresh_jti == jti))
    if session and session.revoked_at is None:
        session.revoked_at = now_utc()
        await db.commit()


async def list_active_sessions(db: AsyncSession, user_id: uuid.UUID) -> list[AuthSession]:
    """返回用户未撤销且未过期的刷新会话，新建设备排在前面。"""
    current_time = now_utc()
    sessions = await db.scalars(
        select(AuthSession)
        .where(
            AuthSession.user_id == user_id,
            AuthSession.revoked_at.is_(None),
            AuthSession.expires_at > current_time,
        )
        .order_by(AuthSession.created_at.desc(), AuthSession.id.desc())
    )
    return list(sessions)


async def revoke_session(db: AsyncSession, user_id: uuid.UUID, session_id: uuid.UUID) -> None:
    """撤销指定会话并按用户隔离；他人或不存在的会话统一返回 404。"""
    session = await db.scalar(
        select(AuthSession).where(AuthSession.id == session_id, AuthSession.user_id == user_id)
    )
    if session is None:
        raise AppError("SESSION_NOT_FOUND", "登录会话不存在", 404)
    if session.revoked_at is None:
        session.revoked_at = now_utc()
        await db.commit()


async def revoke_other_sessions(
    db: AsyncSession, user_id: uuid.UUID, current_session_id: uuid.UUID | None
) -> int:
    """撤销除当前 sid 外的活跃会话，不递增 token_version，保留当前访问令牌。"""
    current_time = now_utc()
    statement = select(AuthSession).where(
        AuthSession.user_id == user_id,
        AuthSession.revoked_at.is_(None),
        AuthSession.expires_at > current_time,
    )
    if current_session_id is not None:
        statement = statement.where(AuthSession.id != current_session_id)
    sessions = list(await db.scalars(statement))
    revoked_at = now_utc()
    for session in sessions:
        session.revoked_at = revoked_at
    if sessions:
        await db.commit()
    return len(sessions)


async def revoke_all_sessions(db: AsyncSession, user: User, *, commit: bool = True) -> None:
    """递增令牌版本并撤销全部刷新会话，用于改密、禁用和重放检测。"""
    user.token_version += 1
    sessions = (
        await db.scalars(
            select(AuthSession).where(
                AuthSession.user_id == user.id, AuthSession.revoked_at.is_(None)
            )
        )
    ).all()
    revoked_at = now_utc()
    for session in sessions:
        session.revoked_at = revoked_at
    if commit:
        await db.commit()
