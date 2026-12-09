"""add voice question usage seconds

Revision ID: e5f6a7b8c9d0
Revises: d4e5f6a7b8c9
Create Date: 2026-12-05 23:20:00
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "e5f6a7b8c9d0"
down_revision: str | None = "d4e5f6a7b8c9"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """为语音提问增加独立时长字段，历史数据保持 0。"""
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    columns = {column["name"] for column in inspector.get_columns("daily_usage")}
    if "voice_question_seconds" not in columns:
        op.add_column(
            "daily_usage",
            sa.Column(
                "voice_question_seconds",
                sa.Integer(),
                server_default="0",
                nullable=False,
            ),
        )


def downgrade() -> None:
    """删除语音提问分项用量。"""
    op.drop_column("daily_usage", "voice_question_seconds")
