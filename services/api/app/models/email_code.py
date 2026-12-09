"""匿名邮箱登录验证码；与具体用户解耦，支持未注册邮箱。"""

from datetime import datetime

from sqlalchemy import DateTime, Index, String
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class EmailLoginCode(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """只保存邮箱、用途和验证码哈希；一次性消费，不保存明文验证码。"""

    __tablename__ = "email_login_codes"
    __table_args__ = (Index("ix_email_login_codes_email_purpose", "email", "purpose"),)

    email: Mapped[str] = mapped_column(String(320), nullable=False)
    purpose: Mapped[str] = mapped_column(String(30), default="login_code", nullable=False)
    token_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    request_ip: Mapped[str | None] = mapped_column(String(80))
