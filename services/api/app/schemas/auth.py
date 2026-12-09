"""账号、登录与用户资料契约。"""

import uuid
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, EmailStr, Field, field_validator

from app.schemas.common import ORMModel


def ensure_strong_password(value: str) -> str:
    """校验密码至少包含字母和数字，供注册、改密和管理员重置密码共同复用。"""
    if not any(char.isalpha() for char in value) or not any(char.isdigit() for char in value):
        raise ValueError("密码需至少 8 位，并同时包含字母和数字")
    return value


class PasswordMixin(BaseModel):
    """密码规则：至少 8 位且同时包含字母和数字。"""

    password: str = Field(min_length=8, max_length=128)

    @field_validator("password")
    @classmethod
    def validate_password_strength(cls, value: str) -> str:
        """拒绝纯数字或纯字母密码，但不强迫用户使用特殊字符。"""
        return ensure_strong_password(value)


class RegisterRequest(PasswordMixin):
    """自助注册请求；是否开放由系统开关决定，管理员发号不受该开关限制。"""

    email: EmailStr
    display_name: str | None = Field(default=None, max_length=80)
    platform: str | None = Field(default=None, max_length=30)
    device_name: str | None = Field(default=None, max_length=120)


class RegistrationStatusOut(BaseModel):
    """公开注册状态；客户端据此展示注册表单或邀请制说明。"""

    enabled: bool
    mode: Literal["open", "invite_only"]


class EmailCodeSendRequest(BaseModel):
    """发送登录验证码；邮箱归一化后用于已有或未注册账号。"""

    email: EmailStr
    platform: str | None = Field(default=None, max_length=30)


class EmailCodeSendResult(BaseModel):
    """发信结果；调试码只允许非生产环境返回。"""

    sent: bool = True
    expire_minutes: int
    resend_after: int
    debug_code: str | None = None


class LoginWithCodeRequest(BaseModel):
    """六位邮箱验证码登录；未注册邮箱仅在开放注册时自动建号。"""

    email: EmailStr
    code: str = Field(min_length=6, max_length=6, pattern=r"^\d{6}$")
    platform: str | None = Field(default=None, max_length=30)
    device_name: str | None = Field(default=None, max_length=120)


class AdminCreateUserRequest(RegisterRequest):
    """管理员直接创建账号，可指定角色和初始配额。"""

    role: str = Field(default="student", pattern="^(student|admin)$")
    daily_recording_minutes: int | None = Field(default=None, ge=0, le=1440)
    daily_push_limit: int | None = Field(default=None, ge=0, le=20)


class LoginRequest(BaseModel):
    """邮箱密码登录。"""

    email: EmailStr
    password: str = Field(min_length=1, max_length=128)
    platform: str | None = Field(default=None, max_length=30)
    device_name: str | None = Field(default=None, max_length=120)


class RefreshRequest(BaseModel):
    """刷新访问令牌；refresh_token 同时对应一个可撤销会话。"""

    refresh_token: str
    platform: str | None = Field(default=None, max_length=30)


class LogoutRequest(BaseModel):
    """退出当前设备会话；不传则只让当前访问令牌自然过期。"""

    refresh_token: str | None = None


class ChangePasswordRequest(PasswordMixin):
    """修改密码并递增 token_version，使其他设备登录态失效。"""

    old_password: str = Field(min_length=1, max_length=128)


class ForgotPasswordRequest(BaseModel):
    """请求密码重置；无论邮箱是否存在都返回相同提示。"""

    email: EmailStr


class ResetPasswordRequest(PasswordMixin):
    """使用邮箱验证码设置新密码。"""

    email: EmailStr
    code: str = Field(min_length=4, max_length=12)


class VerifyEmailRequest(BaseModel):
    """提交邮箱验证码。"""

    code: str = Field(min_length=4, max_length=12)


class ChangeEmailRequest(BaseModel):
    """更换邮箱第一步：向新邮箱发送验证码。"""

    new_email: EmailStr


class ConfirmChangeEmailRequest(BaseModel):
    """更换邮箱第二步：提交新邮箱收到的验证码。"""

    code: str = Field(min_length=4, max_length=12)


class EmailActionResult(BaseModel):
    """邮件操作结果；debug_code 只在开发/测试环境出现。"""

    message: str
    debug_code: str | None = None


class EmailVerificationStatus(BaseModel):
    """邮箱验证状态。"""

    verified: bool
    email: str


class AuthSessionOut(ORMModel):
    """当前用户的活跃登录会话；current 仅依据访问令牌中的 sid 标记。"""

    id: uuid.UUID
    platform: str | None
    device_name: str | None
    created_at: datetime
    expires_at: datetime
    current: bool = False


class RevokeOtherSessionsResult(BaseModel):
    """撤销其他会话的数量；不包含令牌版本，当前访问令牌保持有效。"""

    revoked_count: int = Field(ge=0)


class UserOut(ORMModel):
    """返回给客户端的用户信息，绝不含 password_hash。"""

    id: uuid.UUID
    email: str
    role: str
    status: str
    deactivated_at: datetime | None = None
    deactivation_reason: str | None = None
    email_verified_at: datetime | None = None
    display_name: str | None
    last_active_at: datetime | None
    daily_recording_minutes: int | None
    daily_push_limit: int | None
    quiet_start: str | None
    quiet_end: str | None
    preferences: dict[str, Any]
    created_at: datetime


class UserProfileUpdate(BaseModel):
    """用户可查看并修正的画像与提醒偏好。"""

    major: str | None = Field(default=None, max_length=120)
    grade: str | None = Field(default=None, max_length=40)
    goals: list[Any] | None = None
    display_name: str | None = Field(default=None, max_length=80)
    quiet_start: str | None = Field(default=None, pattern="^([01]\\d|2[0-3]):[0-5]\\d$")
    quiet_end: str | None = Field(default=None, pattern="^([01]\\d|2[0-3]):[0-5]\\d$")
    preferences: dict[str, Any] | None = None
    inferred: dict[str, Any] | None = Field(
        default=None,
        description="用户可更正允许编辑的推断字段；传空对象清除全部推断",
    )


class LearningMemoryOut(BaseModel):
    """用户明确保存、可随时关闭的学习偏好；不包含聊天正文或系统推断。"""

    enabled: bool = False
    items: list[str] = Field(default_factory=list)


class LearningMemoryUpdate(BaseModel):
    """整份保存学习记忆，避免逐条编辑时产生部分更新。"""

    enabled: bool = False
    items: list[str] = Field(default_factory=list, max_length=20)

    @field_validator("items")
    @classmethod
    def normalize_items(cls, value: list[str]) -> list[str]:
        """压缩换行、拒绝空项和超长内容，并按原顺序去除重复项。"""
        normalized: list[str] = []
        seen: set[str] = set()
        for raw in value:
            text = " ".join(raw.split())
            if not text:
                raise ValueError("学习偏好不能为空")
            if len(text) > 120:
                raise ValueError("每条学习偏好最多 120 字")
            if text not in seen:
                seen.add(text)
                normalized.append(text)
        return normalized


class DashboardPreferenceUpdate(BaseModel):
    """Web 今日看板配置；服务端只保存已注册模块的显隐和顺序。"""

    version: int = Field(ge=1, le=1)
    widgets: list[dict[str, Any]] = Field(min_length=1, max_length=8)


class DashboardPreferenceOut(BaseModel):
    """返回规范化后的看板配置；未保存过时 config 为 null。"""

    config: dict[str, Any] | None = None


class UserProfileOut(ORMModel):
    """用户画像输出；inferred 是系统推断，客户端应允许用户修正。"""

    user_id: uuid.UUID
    major: str | None
    grade: str | None
    goals: list[Any]
    inferred: dict[str, Any]
    updated_at: datetime


class TokenPair(BaseModel):
    """双令牌及过期时间，客户端按 expires_at 提前刷新。"""

    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    access_expires_at: datetime
    refresh_expires_at: datetime
    user: UserOut
