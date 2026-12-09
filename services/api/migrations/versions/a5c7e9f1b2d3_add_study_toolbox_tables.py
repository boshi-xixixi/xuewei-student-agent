"""add study toolbox tables

Revision ID: a5c7e9f1b2d3
Revises: c4d5e6f7a8b9
Create Date: 2026-12-07 14:00:00

新增考试成绩、学习计划、专注、题目和文件任务表。使用 checkfirst 兼容测试库
曾通过 Base.metadata.create_all 提前建表的情况；不修改既有业务表数据。
"""

from collections.abc import Sequence

from alembic import op

from app.models import Base

revision: str = "a5c7e9f1b2d3"
down_revision: str | Sequence[str] | None = "c4d5e6f7a8b9"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

# 顺序满足外键依赖；复习卡表在同一迁移中追加。
TABLE_NAMES = [
    "exams",
    "course_grades",
    "task_subtasks",
    "study_plans",
    "study_plan_items",
    "focus_sessions",
    "questions",
    "question_media",
    "review_cards",
    "review_logs",
    "file_jobs",
]


def upgrade() -> None:
    """按依赖顺序创建新表、索引和约束；已存在的表自动跳过。"""
    bind = op.get_bind()
    for name in TABLE_NAMES:
        table = Base.metadata.tables.get(name)
        if table is not None:
            table.create(bind=bind, checkfirst=True)


def downgrade() -> None:
    """按反向依赖顺序删除本轮新增表；不恢复任何已删除的业务数据。"""
    bind = op.get_bind()
    for name in reversed(TABLE_NAMES):
        table = Base.metadata.tables.get(name)
        if table is not None:
            table.drop(bind=bind, checkfirst=True)
