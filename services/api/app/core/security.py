"""密码哈希、JWT 签发与校验。"""

import uuid
from datetime import datetime, timedelta

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError

from app.core.config import settings
from app.core.errors import AppError
from app.core.time import now_utc

password_hasher = PasswordHasher()

# 用于账号不存在时也执行一次 Argon2 校验，降低登录响应的时序差异。
_DUMMY_PASSWORD_HASH = password_hasher.hash("dummy-password-for-timing-equalization")


def hash_password(password: str) -> str:
    """使用 Argon2id 哈希密码，数据库不保存明文。"""
    return password_hasher.hash(password)


def dummy_verify_password(password: str) -> None:
    """对不存在的账号执行等价密码哈希计算，调用方忽略结果。"""
    verify_password(password, _DUMMY_PASSWORD_HASH)


def verify_password(password: str, password_hash: str) -> bool:
    """校验密码；哈希格式损坏或不匹配均返回 False，不向调用方泄露细节。"""
    try:
        return password_hasher.verify(password_hash, password)
    except (VerifyMismatchError, ValueError):
        return False


def create_access_token(user_id: uuid.UUID, token_version: int) -> tuple[str, datetime]:
    """签发短期访问令牌，并携带令牌版本以便禁用用户时全局失效。"""
    expires_at = now_utc() + timedelta(minutes=settings.jwt_access_minutes)
    payload = {
        "sub": str(user_id),
        "ver": token_version,
        "typ": "access",
        "iss": settings.jwt_issuer,
        "aud": settings.jwt_audience,
        "iat": now_utc(),
        "exp": expires_at,
        "jti": str(uuid.uuid4()),
    }
    token = jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)
    return token, expires_at


def create_refresh_token(
    user_id: uuid.UUID, token_version: int, jti: uuid.UUID, expires_at: datetime
) -> str:
    """签发长期刷新令牌；同一 jti 会在数据库中记录会话并支持轮换撤销。"""
    payload = {
        "sub": str(user_id),
        "ver": token_version,
        "typ": "refresh",
        "iss": settings.jwt_issuer,
        "aud": settings.jwt_audience,
        "iat": now_utc(),
        "exp": expires_at,
        "jti": str(jti),
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def decode_token(token: str, expected_type: str) -> dict:
    """验证签名、签发方、受众、过期时间和令牌类型。"""
    try:
        payload = jwt.decode(
            token,
            settings.jwt_secret,
            algorithms=[settings.jwt_algorithm],
            issuer=settings.jwt_issuer,
            audience=settings.jwt_audience,
            options={"require": ["exp", "iat", "sub", "jti", "typ"]},
        )
    except jwt.ExpiredSignatureError as exc:
        raise AppError("TOKEN_EXPIRED", "登录已过期，请重新登录", 401) from exc
    except jwt.PyJWTError as exc:
        raise AppError("INVALID_TOKEN", "登录凭证无效，请重新登录", 401) from exc
    if payload.get("typ") != expected_type:
        raise AppError("INVALID_TOKEN", "登录凭证类型不正确", 401)
    return payload
