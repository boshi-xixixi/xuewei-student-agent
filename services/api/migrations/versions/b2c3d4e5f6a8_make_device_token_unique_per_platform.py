"""make device token unique per platform

Revision ID: b2c3d4e5f6a8
Revises: a1b2c3d4e5f7
Create Date: 2026-12-06 11:20:00
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "b2c3d4e5f6a8"
down_revision: str | None = "a1b2c3d4e5f7"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """同一平台同一推送令牌只保留一个归属，重复绑定时转移到最新登录用户。"""
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    constraints = {
        item["name"] for item in inspector.get_unique_constraints("device_tokens")
    }
    if "uq_device_tokens_platform_token" not in constraints:
        # 先清理重复归属：保留最近使用的一条，避免唯一索引创建失败。
        op.execute(
            """
            DELETE FROM device_tokens AS old
            USING device_tokens AS newer
            WHERE old.platform = newer.platform
              AND old.token = newer.token
              AND (
                  old.last_seen_at < newer.last_seen_at
                  OR (old.last_seen_at = newer.last_seen_at AND old.id < newer.id)
              )
            """
        )
        op.create_unique_constraint(
            "uq_device_tokens_platform_token",
            "device_tokens",
            ["platform", "token"],
        )


def downgrade() -> None:
    """恢复按用户隔离的联合唯一约束。"""
    op.drop_constraint("uq_device_tokens_platform_token", "device_tokens", type_="unique")
    op.create_unique_constraint(
        "uq_device_tokens_user_platform_token",
        "device_tokens",
        ["user_id", "platform", "token"],
    )
