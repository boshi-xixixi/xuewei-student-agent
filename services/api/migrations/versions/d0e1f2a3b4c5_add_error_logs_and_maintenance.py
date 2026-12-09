"""add error logs and maintenance message

Revision ID: d0e1f2a3b4c5
Revises: c9d0e1f2a3b4
Create Date: 2026-12-08 23:55:00

新增脱敏错误日志表、系统开关公告字段和默认关闭的维护开关。
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "d0e1f2a3b4c5"
down_revision: str | Sequence[str] | None = "c9d0e1f2a3b4"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """兼容测试库提前建表；只做增量结构，不删除任何业务数据。"""
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    from app.models import Base

    Base.metadata.tables["error_logs"].create(bind=bind, checkfirst=True)
    columns = {item["name"] for item in inspector.get_columns("system_flags")}
    if "message" not in columns:
        op.add_column("system_flags", sa.Column("message", sa.String(length=500), nullable=True))
    op.execute(
        sa.text(
            "INSERT INTO system_flags "
            "(id, key, enabled, description, message, created_at, updated_at) "
            "VALUES (gen_random_uuid(), 'maintenance_enabled', false, "
            "'维护模式：开启后普通学生业务 API 返回 503，管理员与健康检查不受影响', "
            "'学委正在进行短暂维护，已保存的学习数据不受影响，请稍后再试。', now(), now()) "
            "ON CONFLICT (key) DO NOTHING"
        )
    )


def downgrade() -> None:
    """删除错误日志和维护公告字段；开关记录随字段一起移除。"""
    op.execute("DELETE FROM system_flags WHERE key = 'maintenance_enabled'")
    op.drop_column("system_flags", "message")
    op.drop_table("error_logs")
