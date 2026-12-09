"""账号接口：注册、登录、刷新、退出、会话管理、当前用户与画像。"""

import uuid

from fastapi import APIRouter, Depends, Request
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.core.ratelimit import check_email_rate_limit, check_rate_limit
from app.core.security import decode_token, hash_password, verify_password
from app.models.user import User, UserProfile
from app.modules.auth import service
from app.modules.auth.learning_memory import (
    LEARNING_MEMORY_KEY,
    read_learning_memory,
)
from app.schemas.auth import (
    AuthSessionOut,
    ChangeEmailRequest,
    ChangePasswordRequest,
    ConfirmChangeEmailRequest,
    DashboardPreferenceOut,
    DashboardPreferenceUpdate,
    EmailActionResult,
    EmailCodeSendRequest,
    EmailCodeSendResult,
    EmailVerificationStatus,
    ForgotPasswordRequest,
    LearningMemoryOut,
    LearningMemoryUpdate,
    LoginRequest,
    LoginWithCodeRequest,
    LogoutRequest,
    RefreshRequest,
    RegisterRequest,
    RegistrationStatusOut,
    ResetPasswordRequest,
    RevokeOtherSessionsResult,
    TokenPair,
    UserOut,
    UserProfileOut,
    UserProfileUpdate,
    VerifyEmailRequest,
)

router = APIRouter(prefix="/auth", tags=["账号与登录"])
users_router = APIRouter(prefix="/users", tags=["当前用户"])


def build_token_pair(user, access, refresh, access_exp, refresh_exp) -> TokenPair:
    """组装统一登录响应。"""
    return TokenPair(
        access_token=access,
        refresh_token=refresh,
        access_expires_at=access_exp,
        refresh_expires_at=refresh_exp,
        user=UserOut.model_validate(user),
    )


def current_session_id(request: Request) -> uuid.UUID | None:
    """从当前访问令牌读取 sid；旧令牌缺失或格式异常时返回 None。"""
    authorization = request.headers.get("authorization", "")
    scheme, _, token = authorization.partition(" ")
    if scheme.lower() != "bearer" or not token:
        return None
    try:
        payload = decode_token(token, "access")
        sid = payload.get("sid")
        return uuid.UUID(sid) if isinstance(sid, str) else None
    except AppError:
        return None
    except ValueError:
        return None


@router.get(
    "/registration-status",
    response_model=RegistrationStatusOut,
    summary="公开查询是否开放自助注册",
)
async def registration_status(db: AsyncSession = Depends(get_db)) -> RegistrationStatusOut:
    """只返回注册模式，不暴露系统开关、管理员信息或其他配置。"""
    enabled = await service.get_registration_flag(db)
    return RegistrationStatusOut(enabled=enabled, mode="open" if enabled else "invite_only")


@router.post("/register", response_model=TokenPair, status_code=201, summary="邮箱自助注册")
async def register(
    data: RegisterRequest, request: Request, db: AsyncSession = Depends(get_db)
) -> TokenPair:
    """仅当系统开关 registration_enabled=true 时开放；管理员发号不受此限制。"""
    await check_rate_limit(request, "auth_register", 10, 3600)
    if not await service.get_registration_flag(db):
        raise AppError("REGISTRATION_DISABLED", "当前为邀请制，暂未开放自助注册", 403)
    user = await service.create_user(db, data)
    access, refresh, access_exp, refresh_exp = await service.issue_token_pair(
        db, user, data.platform, data.device_name
    )
    return build_token_pair(user, access, refresh, access_exp, refresh_exp)


@router.post(
    "/email-code",
    response_model=EmailCodeSendResult,
    summary="发送邮箱登录验证码",
)
async def send_email_login_code(
    data: EmailCodeSendRequest, request: Request, db: AsyncSession = Depends(get_db)
) -> EmailCodeSendResult:
    """统一处理新老邮箱，不通过发码响应暴露账号是否已注册。"""
    from app.modules.auth.code_login import guard_email_code_send, send_login_code

    await check_rate_limit(request, "auth_email_code_ip", 10, 3600)
    await guard_email_code_send(str(data.email))
    debug_code = await send_login_code(
        db,
        str(data.email),
        request.client.host if request.client else None,
    )
    return EmailCodeSendResult(
        sent=True,
        expire_minutes=settings.email_code_ttl_minutes,
        resend_after=settings.email_code_resend_seconds,
        debug_code=debug_code,
    )


@router.post("/login-with-code", response_model=TokenPair, summary="邮箱验证码登录")
async def login_with_code(
    data: LoginWithCodeRequest, request: Request, db: AsyncSession = Depends(get_db)
) -> TokenPair:
    """验证码通过后登录；开放注册时可为新邮箱创建账号并记录邮箱已验证。"""
    from app.modules.auth.code_login import consume_login_code, get_or_create_code_user

    await check_rate_limit(request, "auth_login_code", 20, 300)
    await consume_login_code(db, str(data.email), data.code)
    user = await db.scalar(select(User).where(User.email == str(data.email).strip().lower()))
    is_new = user is None
    if is_new and not await service.get_registration_flag(db):
        raise AppError("REGISTRATION_DISABLED", "当前为邀请制，账号需由管理员创建", 403)
    user, _ = await get_or_create_code_user(db, str(data.email))
    access, refresh, access_exp, refresh_exp = await service.issue_token_pair(
        db, user, data.platform, data.device_name
    )
    return build_token_pair(user, access, refresh, access_exp, refresh_exp)


@router.post("/login", response_model=TokenPair, summary="邮箱密码登录")
async def login(
    data: LoginRequest, request: Request, db: AsyncSession = Depends(get_db)
) -> TokenPair:
    """登录成功后返回双令牌；移动端应安全保存 refresh_token。"""
    await check_rate_limit(request, "auth_login", 20, 300)
    user = await service.authenticate(db, data)
    access, refresh, access_exp, refresh_exp = await service.issue_token_pair(
        db, user, data.platform, data.device_name
    )
    return build_token_pair(user, access, refresh, access_exp, refresh_exp)


@router.post("/refresh", response_model=TokenPair, summary="轮换刷新令牌")
async def refresh(
    data: RefreshRequest, request: Request, db: AsyncSession = Depends(get_db)
) -> TokenPair:
    """旧 refresh_token 只能使用一次；重复使用会触发会话撤销。"""
    await check_rate_limit(request, "auth_refresh", 60, 300)
    user, access, new_refresh, access_exp, refresh_exp = await service.rotate_refresh_token(
        db, data.refresh_token
    )
    return build_token_pair(user, access, new_refresh, access_exp, refresh_exp)


@router.post("/forgot-password", response_model=EmailActionResult, summary="请求密码重置验证码")
async def forgot_password(
    data: ForgotPasswordRequest, request: Request, db: AsyncSession = Depends(get_db)
) -> EmailActionResult:
    """无论邮箱是否注册都返回相同提示；开发环境可返回调试码。"""
    await check_rate_limit(request, "auth_forgot_password", 5, 3600)
    await check_email_rate_limit(str(data.email), "forgot_password_email", 3, 3600)
    from app.services.email import email_configured

    if settings.is_production and not email_configured():
        raise AppError("EMAIL_NOT_CONFIGURED", "邮件找回密码尚未开通，请联系管理员", 503)
    email = str(data.email).lower()
    user = await db.scalar(select(User).where(User.email == email))
    debug_code = None
    if user is not None and user.status == "active":
        from app.modules.auth.email_service import send_verification_email

        try:
            debug_code = await send_verification_email(db, user, "reset_password")
        except AppError as exc:
            # 生产环境不能通过“已注册才发信失败”的响应差异探测邮箱。
            if not settings.is_production or exc.code == "EMAIL_NOT_CONFIGURED":
                raise
    return EmailActionResult(message="如果该邮箱已注册，重置验证码已发送", debug_code=debug_code)


@router.post("/reset-password", status_code=204, summary="使用验证码重置密码")
async def reset_password(
    data: ResetPasswordRequest, request: Request, db: AsyncSession = Depends(get_db)
) -> None:
    """验证码一次性使用；成功后所有设备需要重新登录。"""
    await check_rate_limit(request, "auth_reset_password", 10, 3600)
    from app.modules.auth.email_service import reset_password_with_code

    await reset_password_with_code(db, str(data.email).lower(), data.code, data.password)


@router.post("/verify-email", response_model=EmailActionResult, summary="发送邮箱验证码")
async def send_verify_email(
    request: Request, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> EmailActionResult:
    """向当前邮箱发送验证码；已验证时直接返回状态。"""
    await check_rate_limit(request, "auth_verify_email_send", 5, 3600)
    if user.email_verified_at is not None:
        return EmailActionResult(message="邮箱已验证")
    from app.modules.auth.email_service import send_verification_email

    code = await send_verification_email(db, user)
    return EmailActionResult(message="验证码已发送", debug_code=code)


@router.post(
    "/verify-email/confirm", response_model=EmailVerificationStatus, summary="确认邮箱验证码"
)
async def confirm_verify_email(
    data: VerifyEmailRequest, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> EmailVerificationStatus:
    """消费当前用户的邮箱验证码并记录验证时间。"""
    from app.core.time import now_utc
    from app.modules.auth.email_service import consume_token

    await consume_token(db, data.code, "verify_email", user.id)
    user.email_verified_at = now_utc()
    await db.commit()
    return EmailVerificationStatus(verified=True, email=user.email)


@router.post("/change-email", response_model=EmailActionResult, summary="请求更换邮箱")
async def change_email_request(
    data: ChangeEmailRequest, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> EmailActionResult:
    """向新邮箱发送验证码；新邮箱已被占用时返回冲突。"""
    new_email = str(data.new_email).lower()
    existing = await db.scalar(select(User).where(User.email == new_email))
    if existing is not None:
        raise AppError("EMAIL_ALREADY_EXISTS", "这个邮箱已被使用", 409)
    from app.modules.auth.email_service import create_email_token
    from app.services.email import send_email

    code, _, _ = await create_email_token(db, user, "change_email", new_email)
    try:
        await send_email(new_email, "学委更换邮箱", f"验证码：{code}，30 分钟内有效。")
    except AppError:
        if settings.app_env not in {"development", "test"}:
            raise
    return EmailActionResult(
        message="验证码已发送到新邮箱",
        debug_code=code if settings.app_env in {"development", "test"} else None,
    )


@router.post(
    "/change-email/confirm", response_model=EmailVerificationStatus, summary="确认更换邮箱"
)
async def change_email_confirm(
    data: ConfirmChangeEmailRequest, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> EmailVerificationStatus:
    """验证新邮箱后更新登录邮箱，并标记已验证。"""
    from app.core.time import now_utc
    from app.modules.auth.email_service import consume_token

    record = await consume_token(db, data.code, "change_email", user.id)
    if not record.new_email:
        raise AppError("TOKEN_INVALID_OR_EXPIRED", "验证码无效", 400)
    user.email = record.new_email
    user.email_verified_at = now_utc()
    await db.commit()
    return EmailVerificationStatus(verified=True, email=user.email)


@users_router.get(
    "/me/email-status", response_model=EmailVerificationStatus, summary="查询邮箱验证状态"
)
async def email_status(user: CurrentUser) -> EmailVerificationStatus:
    """返回当前邮箱及验证时间是否存在。"""
    return EmailVerificationStatus(verified=user.email_verified_at is not None, email=user.email)


@router.post("/logout", status_code=204, summary="退出当前设备")
async def logout(data: LogoutRequest, db: AsyncSession = Depends(get_db)) -> None:
    """撤销刷新令牌；不传时当前 access token 在 15 分钟内自然过期。"""
    if data.refresh_token:
        await service.revoke_refresh_token(db, data.refresh_token)


@router.get("/sessions", response_model=list[AuthSessionOut], summary="登录会话与设备列表")
async def list_sessions(
    request: Request, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> list[AuthSessionOut]:
    """只返回本人活跃会话；旧 access token 无 sid 时所有 current 均为 false。"""
    sid = current_session_id(request)
    sessions = await service.list_active_sessions(db, user.id)
    return [
        AuthSessionOut.model_validate(session).model_copy(
            update={"current": sid is not None and session.id == sid}
        )
        for session in sessions
    ]


@router.delete("/sessions/{session_id}", status_code=204, summary="撤销指定登录会话")
async def delete_session(
    session_id: uuid.UUID, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> None:
    """只能撤销本人的会话；撤销当前会话不递增 token_version，访问令牌自然过期。"""
    await service.revoke_session(db, user.id, session_id)


@router.post(
    "/sessions/revoke-others",
    response_model=RevokeOtherSessionsResult,
    summary="撤销其他登录会话",
)
async def revoke_other_sessions(
    request: Request, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> RevokeOtherSessionsResult:
    """保留当前 sid 对应会话；不递增 token_version，避免当前 access token 被一并失效。"""
    sid = current_session_id(request)
    count = await service.revoke_other_sessions(db, user.id, sid)
    return RevokeOtherSessionsResult(revoked_count=count)


@users_router.get("/me", response_model=UserOut, summary="获取当前用户")
async def me(user: CurrentUser) -> UserOut:
    """返回账号、配额与提醒偏好。"""
    return UserOut.model_validate(user)


@users_router.patch("/me", response_model=UserOut, summary="修改昵称与提醒偏好")
async def update_me(
    data: UserProfileUpdate, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> UserOut:
    """只更新显式传入的字段；配额不能由用户自行修改。"""
    values = data.model_dump(exclude_unset=True)
    if "display_name" in values:
        user.display_name = values["display_name"]
    for field in ("quiet_start", "quiet_end"):
        if field in values:
            setattr(user, field, values[field])
    if "preferences" in values and values["preferences"] is not None:
        # 学习记忆和周目标只能走各自专用接口校验；忽略通用资料更新中的同名键。
        incoming_preferences = dict(values["preferences"])
        incoming_preferences.pop(LEARNING_MEMORY_KEY, None)
        incoming_preferences.pop("weekly_goals", None)
        merged_preferences = dict(user.preferences or {})
        merged_preferences.update(incoming_preferences)
        user.preferences = merged_preferences
    profile = await db.scalar(select(UserProfile).where(UserProfile.user_id == user.id))
    if profile is None:
        profile = UserProfile(user_id=user.id)
        db.add(profile)
    for field in ("major", "grade", "goals"):
        if field in values and values[field] is not None:
            setattr(profile, field, values[field])
    if "inferred" in values and values["inferred"] is not None:
        # 推断内容只允许 JSON 对象且限制体积；用户可整体更正或清空，不能修改配额和账号状态。
        import json

        inferred = values["inferred"]
        if len(json.dumps(inferred, ensure_ascii=False).encode("utf-8")) > 32 * 1024:
            raise AppError("PROFILE_TOO_LARGE", "画像内容过长", 413)
        profile.inferred = inferred
    await db.commit()
    await db.refresh(user)
    return UserOut.model_validate(user)


@users_router.get(
    "/me/learning-memory",
    response_model=LearningMemoryOut,
    summary="获取可控学习偏好记忆",
)
async def get_learning_memory(user: CurrentUser):
    """只返回用户明确保存的学习偏好，不返回系统推断或聊天摘要。"""
    enabled, items = read_learning_memory(user.preferences)
    return LearningMemoryOut(enabled=enabled, items=items)


@users_router.put(
    "/me/learning-memory",
    response_model=LearningMemoryOut,
    summary="保存或清空可控学习偏好记忆",
)
async def put_learning_memory(
    data: LearningMemoryUpdate, user: CurrentUser, db: AsyncSession = Depends(get_db)
):
    """局部替换 learning_memory 键，保留提醒、看板等其他账号偏好。"""
    preferences = dict(user.preferences or {})
    preferences[LEARNING_MEMORY_KEY] = {
        "version": 1,
        "enabled": data.enabled,
        "items": data.items,
    }
    # 赋新对象以显式标记 JSONB 变更，避免原地修改未被追踪。
    user.preferences = preferences
    await db.commit()
    return LearningMemoryOut(enabled=data.enabled, items=data.items)


@users_router.get(
    "/me/dashboard", response_model=DashboardPreferenceOut, summary="获取 Web 今日看板配置"
)
async def get_dashboard_preference(user: CurrentUser):
    """只读取 Web 看板偏好；旧账号没有该键时返回 null，由前端使用默认配置。"""
    config = user.preferences.get("web_dashboard") if isinstance(user.preferences, dict) else None
    return DashboardPreferenceOut(config=config if isinstance(config, dict) else None)


@users_router.put(
    "/me/dashboard", response_model=DashboardPreferenceOut, summary="保存 Web 今日看板配置"
)
async def put_dashboard_preference(
    data: DashboardPreferenceUpdate,
    user: CurrentUser,
    db: AsyncSession = Depends(get_db),
):
    """局部更新 web_dashboard，避免覆盖移动端口令、提醒和录音等其他偏好。"""
    allowed = {
        "metrics",
        "deadline-chart",
        "course-breakdown",
        "tonight-plan",
        "notices",
        "courses",
        "todos",
        "recent-minutes",
    }
    seen: set[str] = set()
    widgets: list[dict[str, bool]] = []
    for item in data.widgets:
        widget_id = item.get("id")
        visible = item.get("visible")
        if widget_id not in allowed or not isinstance(visible, bool):
            raise AppError("DASHBOARD_CONFIG_INVALID", "看板模块或显隐状态无效", 422)
        if widget_id in seen:
            raise AppError("DASHBOARD_CONFIG_INVALID", "看板模块不能重复", 422)
        seen.add(widget_id)
        widgets.append({"id": widget_id, "visible": visible})
    preferences = dict(user.preferences or {})
    preferences["web_dashboard"] = {"version": data.version, "widgets": widgets}
    # 明确标记 JSONB 子字段已替换，确保 SQLAlchemy 持久化新对象。
    user.preferences = preferences
    await db.commit()
    return DashboardPreferenceOut(config=preferences["web_dashboard"])


@users_router.get("/me/profile", response_model=UserProfileOut, summary="获取学习画像")
async def get_profile(user: CurrentUser, db: AsyncSession = Depends(get_db)) -> UserProfileOut:
    """返回可查看、可修正的画像；没有记录时返回空画像。"""
    profile = await db.scalar(select(UserProfile).where(UserProfile.user_id == user.id))
    if profile is None:
        profile = UserProfile(user_id=user.id)
        db.add(profile)
        await db.commit()
        await db.refresh(profile)
    return UserProfileOut.model_validate(profile)


@users_router.patch("/me/profile", response_model=UserProfileOut, summary="修正学习画像")
async def update_profile(
    data: UserProfileUpdate, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> UserProfileOut:
    """只更新本人学习资料与系统推断；提醒偏好仍通过 PATCH /users/me 修改。"""
    profile = await db.scalar(select(UserProfile).where(UserProfile.user_id == user.id))
    if profile is None:
        profile = UserProfile(user_id=user.id)
        db.add(profile)
    values = data.model_dump(exclude_unset=True)
    for field in ("major", "grade", "goals", "inferred"):
        if field in values and values[field] is not None:
            if field == "inferred":
                import json

                if len(json.dumps(values[field], ensure_ascii=False).encode("utf-8")) > 32 * 1024:
                    raise AppError("PROFILE_TOO_LARGE", "画像内容过长", 413)
            setattr(profile, field, values[field])
    await db.commit()
    await db.refresh(profile)
    return UserProfileOut.model_validate(profile)


@users_router.post("/me/password", status_code=204, summary="修改密码并退出其他设备")
async def change_password(
    data: ChangePasswordRequest, user: CurrentUser, db: AsyncSession = Depends(get_db)
) -> None:
    """校验旧密码后更新哈希，并撤销全部刷新会话。"""
    if not verify_password(data.old_password, user.password_hash):
        raise AppError("INVALID_PASSWORD", "原密码不正确", 400)
    user.password_hash = hash_password(data.password)
    await service.revoke_all_sessions(db, user)
