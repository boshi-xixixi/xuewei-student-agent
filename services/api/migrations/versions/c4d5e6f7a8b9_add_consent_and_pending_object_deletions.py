"""add consent and pending object deletions

Revision ID: c4d5e6f7a8b9
Revises: a1b2c3d4e5f7, b2c3d4e5f6a8
Create Date: 2026-12-06 11:20:00
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "c4d5e6f7a8b9"
down_revision: str | Sequence[str] | None = ("a1b2c3d4e5f7", "b2c3d4e5f6a8")
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _tables() -> set[str]:
    """读取当前数据库表名，兼容测试库提前 create_all 的情况。"""
    return set(sa.inspect(op.get_bind()).get_table_names())


def upgrade() -> None:
    """新增协议确认、录音授权和对象删除队列表。"""
    tables = _tables()
    if "user_consents" not in tables:
        op.create_table(
            "user_consents",
            sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("document_type", sa.String(length=30), nullable=False),
            sa.Column("document_version", sa.String(length=40), nullable=False),
            sa.Column("age_group", sa.String(length=20), nullable=True),
            sa.Column(
                "guardian_confirmed", sa.Boolean(), nullable=False, server_default=sa.false()
            ),
            sa.Column("platform", sa.String(length=30), nullable=True),
            sa.Column("accepted_at", sa.DateTime(timezone=True), nullable=False),
            sa.Column("withdrawn_at", sa.DateTime(timezone=True), nullable=True),
            sa.Column(
                "created_at",
                sa.DateTime(timezone=True),
                server_default=sa.text("now()"),
                nullable=False,
            ),
            sa.Column(
                "updated_at",
                sa.DateTime(timezone=True),
                server_default=sa.text("now()"),
                nullable=False,
            ),
            sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
            sa.PrimaryKeyConstraint("id"),
            sa.UniqueConstraint(
                "user_id",
                "document_type",
                "document_version",
                name="uq_user_consents_document_version",
            ),
        )
        op.create_index("ix_user_consents_user_id", "user_consents", ["user_id"])
        op.create_index("ix_user_consents_document_type", "user_consents", ["document_type"])

    if "recording_consents" not in tables:
        op.create_table(
            "recording_consents",
            sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("recording_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("scope_version", sa.String(length=40), nullable=False),
            sa.Column("privacy_version", sa.String(length=40), nullable=False),
            sa.Column(
                "participants_confirmed", sa.Boolean(), nullable=False, server_default=sa.false()
            ),
            sa.Column("upload_confirmed", sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column(
                "ai_processing_confirmed", sa.Boolean(), nullable=False, server_default=sa.false()
            ),
            sa.Column("confirmed_at", sa.DateTime(timezone=True), nullable=False),
            sa.Column("ai_confirmed_at", sa.DateTime(timezone=True), nullable=True),
            sa.Column(
                "created_at",
                sa.DateTime(timezone=True),
                server_default=sa.text("now()"),
                nullable=False,
            ),
            sa.Column(
                "updated_at",
                sa.DateTime(timezone=True),
                server_default=sa.text("now()"),
                nullable=False,
            ),
            sa.ForeignKeyConstraint(["recording_id"], ["recordings.id"], ondelete="CASCADE"),
            sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
            sa.PrimaryKeyConstraint("id"),
        )
        op.create_index(
            "ix_recording_consents_recording_id",
            "recording_consents",
            ["recording_id"],
            unique=True,
        )
        op.create_index("ix_recording_consents_user_id", "recording_consents", ["user_id"])

    if "pending_object_deletions" not in tables:
        op.create_table(
            "pending_object_deletions",
            sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("object_key", sa.Text(), nullable=False),
            sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=True),
            sa.Column("status", sa.String(length=20), nullable=False, server_default="pending"),
            sa.Column("attempts", sa.Integer(), nullable=False, server_default="0"),
            sa.Column("last_error", sa.String(length=500), nullable=True),
            sa.Column("last_attempt_at", sa.DateTime(timezone=True), nullable=True),
            sa.Column("delete_after", sa.DateTime(timezone=True), nullable=True),
            sa.Column(
                "created_at",
                sa.DateTime(timezone=True),
                server_default=sa.text("now()"),
                nullable=False,
            ),
            sa.Column(
                "updated_at",
                sa.DateTime(timezone=True),
                server_default=sa.text("now()"),
                nullable=False,
            ),
            sa.PrimaryKeyConstraint("id"),
            sa.UniqueConstraint("object_key"),
        )
        op.create_index(
            "ix_pending_object_deletions_status", "pending_object_deletions", ["status"]
        )
        op.create_index(
            "ix_pending_object_deletions_user_id", "pending_object_deletions", ["user_id"]
        )
        op.create_index(
            "ix_pending_object_deletions_delete_after", "pending_object_deletions", ["delete_after"]
        )


def downgrade() -> None:
    """仅删除新增队列表，不尝试恢复任何已删除对象。"""
    op.drop_index("ix_pending_object_deletions_delete_after", table_name="pending_object_deletions")
    op.drop_index("ix_pending_object_deletions_user_id", table_name="pending_object_deletions")
    op.drop_index("ix_pending_object_deletions_status", table_name="pending_object_deletions")
    op.drop_table("pending_object_deletions")
    op.drop_index("ix_recording_consents_user_id", table_name="recording_consents")
    op.drop_index("ix_recording_consents_recording_id", table_name="recording_consents")
    op.drop_table("recording_consents")
    op.drop_index("ix_user_consents_document_type", table_name="user_consents")
    op.drop_index("ix_user_consents_user_id", table_name="user_consents")
    op.drop_table("user_consents")
