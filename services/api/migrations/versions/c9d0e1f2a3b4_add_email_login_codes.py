"""add anonymous email login codes

Revision ID: c9d0e1f2a3b4
Revises: b7d8e9f0a1c2
Create Date: 2026-12-08 22:10:00

新增按邮箱保存的登录验证码，并移除旧 EmailToken 哈希全局唯一约束。
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "c9d0e1f2a3b4"
down_revision: str | Sequence[str] | None = "b7d8e9f0a1c2"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """创建匿名验证码表；兼容测试库由模型元数据提前建表的情况。"""
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    if "email_tokens" in inspector.get_table_names():
        constraints = {item["name"] for item in inspector.get_unique_constraints("email_tokens")}
        if "uq_email_tokens_hash" in constraints:
            op.drop_constraint("uq_email_tokens_hash", "email_tokens", type_="unique")

    from app.models import Base

    Base.metadata.tables["email_login_codes"].create(bind=bind, checkfirst=True)


def downgrade() -> None:
    """删除匿名验证码表，并恢复旧令牌哈希唯一约束。"""
    op.drop_table("email_login_codes", if_exists=True)
    op.create_unique_constraint("uq_email_tokens_hash", "email_tokens", ["token_hash"])
