"""add account deactivation fields

Revision ID: a1b2c3d4e5f7
Revises: f6a7b8c9d0e1
Create Date: 2026-12-06 10:30:00
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "a1b2c3d4e5f7"
down_revision: str | None = "f6a7b8c9d0e1"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """增加停用时间和原因，不删除任何账号或业务数据。"""
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    columns = {column["name"] for column in inspector.get_columns("users")}
    if "deactivated_at" not in columns:
        op.add_column("users", sa.Column("deactivated_at", sa.DateTime(timezone=True), nullable=True))
    if "deactivation_reason" not in columns:
        op.add_column("users", sa.Column("deactivation_reason", sa.String(length=300), nullable=True))


def downgrade() -> None:
    """删除停用标记字段；账号 status 中的 deactivated 值需先由运维处理。"""
    op.drop_column("users", "deactivation_reason")
    op.drop_column("users", "deactivated_at")
