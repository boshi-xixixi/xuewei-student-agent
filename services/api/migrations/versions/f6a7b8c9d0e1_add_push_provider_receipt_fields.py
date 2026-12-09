"""add push provider receipt fields

Revision ID: f6a7b8c9d0e1
Revises: e5f6a7b8c9d0
Create Date: 2026-12-06 00:05:00
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "f6a7b8c9d0e1"
down_revision: str | None = "e5f6a7b8c9d0"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """保存厂商消息 ID 与实际回执设备，便于排查送达。"""
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    columns = {column["name"] for column in inspector.get_columns("notifications")}
    if "provider_message_id" not in columns:
        op.add_column(
            "notifications",
            sa.Column("provider_message_id", sa.String(length=160), nullable=True),
        )
    if "push_device_id" not in columns:
        op.add_column(
            "notifications",
            sa.Column("push_device_id", postgresql.UUID(as_uuid=True), nullable=True),
        )
        op.create_foreign_key(
            "fk_notifications_push_device_id_device_tokens",
            "notifications",
            "device_tokens",
            ["push_device_id"],
            ["id"],
            ondelete="SET NULL",
        )
    op.execute(
        "CREATE INDEX IF NOT EXISTS ix_notifications_provider_message_id "
        "ON notifications (provider_message_id)"
    )


def downgrade() -> None:
    """删除厂商回执关联字段。"""
    op.execute("DROP INDEX IF EXISTS ix_notifications_provider_message_id")
    op.drop_constraint(
        "fk_notifications_push_device_id_device_tokens",
        "notifications",
        type_="foreignkey",
    )
    op.drop_column("notifications", "push_device_id")
    op.drop_column("notifications", "provider_message_id")
