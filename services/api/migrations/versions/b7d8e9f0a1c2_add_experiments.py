"""add experiments and assignments

Revision ID: b7d8e9f0a1c2
Revises: a5c7e9f1b2d3
Create Date: 2026-12-08 21:30:00

新增实验定义和用户分组表；默认实验关闭，不改变现有首页。
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "b7d8e9f0a1c2"
down_revision: str | Sequence[str] | None = "a5c7e9f1b2d3"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """创建实验表、分组表及索引；使用 checkfirst 兼容测试库预建表。"""
    bind = op.get_bind()
    from app.models import Base

    Base.metadata.tables["experiments"].create(bind=bind, checkfirst=True)
    Base.metadata.tables["experiment_assignments"].create(bind=bind, checkfirst=True)
    op.execute(
        sa.text(
            "INSERT INTO experiments (id, key, name, description, enabled, traffic_percent, "
            "variants, created_at, updated_at) "
            "VALUES "
            "(gen_random_uuid(), 'web_home_bento', 'Web 首页 A/B', "
            "'A=纸感流式，B=Bento 模块化；使用同一份今日真实数据。', "
            "false, 0, 'a,b', now(), now()), "
            "(gen_random_uuid(), 'mobile_home_bento', '移动端首页 A/B/马克笔', "
            "'A=纸感流式，B=Bento，B+马克笔=Bento 加少量重点强调；使用同一份真实数据。', "
            "false, 0, 'a,b,b_marker', now(), now()) "
            "ON CONFLICT (key) DO NOTHING"
        )
    )


def downgrade() -> None:
    """按外键依赖倒序删除实验表；事件中的历史属性保留。"""
    op.drop_table("experiment_assignments", if_exists=True)
    op.drop_table("experiments", if_exists=True)
