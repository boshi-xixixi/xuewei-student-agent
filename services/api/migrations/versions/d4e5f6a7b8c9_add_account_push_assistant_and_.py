"""add account push assistant and recording purpose

Revision ID: d4e5f6a7b8c9
Revises: c3d4e5f6a7b8
Create Date: 2026-12-05 22:57:37.009262
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "d4e5f6a7b8c9"
down_revision: str | None = "c3d4e5f6a7b8"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _has_table(inspector: sa.Inspector, table_name: str) -> bool:
    """判断表是否已存在，兼容 create_all 提前建表的测试库。"""
    return table_name in inspector.get_table_names()


def _has_column(inspector: sa.Inspector, table_name: str, column_name: str) -> bool:
    """判断字段是否已存在，避免重复执行 ALTER TABLE 失败。"""
    return column_name in {column["name"] for column in inspector.get_columns(table_name)}


def upgrade() -> None:
    """增加账号令牌、Web Push、AI 会话及录音用途相关结构。"""
    bind = op.get_bind()
    inspector = sa.inspect(bind)

    if _has_table(inspector, "users") and not _has_column(
        inspector, "users", "email_verified_at"
    ):
        op.add_column(
            "users",
            sa.Column("email_verified_at", sa.DateTime(timezone=True), nullable=True),
        )

    if _has_table(inspector, "course_sessions") and not _has_column(
        inspector, "course_sessions", "week_numbers"
    ):
        op.add_column(
            "course_sessions",
            sa.Column("week_numbers", postgresql.JSONB(astext_type=sa.Text()), nullable=True),
        )

    if _has_table(inspector, "recordings") and not _has_column(
        inspector, "recordings", "purpose"
    ):
        op.add_column(
            "recordings",
            sa.Column(
                "purpose",
                sa.String(length=20),
                server_default="class",
                nullable=False,
            ),
        )
    op.execute("CREATE INDEX IF NOT EXISTS ix_recordings_purpose ON recordings (purpose)")

    if not _has_table(inspector, "email_tokens"):
        op.create_table(
            "email_tokens",
            sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("purpose", sa.String(length=30), nullable=False),
            sa.Column("token_hash", sa.String(length=64), nullable=False),
            sa.Column("new_email", sa.String(length=320), nullable=True),
            sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
            sa.Column("used_at", sa.DateTime(timezone=True), nullable=True),
            sa.Column("request_ip", sa.String(length=80), nullable=True),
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
            sa.UniqueConstraint("token_hash", name="uq_email_tokens_hash"),
        )
        op.create_index("ix_email_tokens_user_id", "email_tokens", ["user_id"])
        op.create_index("ix_email_tokens_purpose", "email_tokens", ["purpose"])

    if not _has_table(inspector, "webpush_subscriptions"):
        op.create_table(
            "webpush_subscriptions",
            sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("endpoint", sa.String(length=2000), nullable=False),
            sa.Column("p256dh", sa.String(length=500), nullable=False),
            sa.Column("auth", sa.String(length=500), nullable=False),
            sa.Column("user_agent", sa.String(length=300), nullable=True),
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
            sa.UniqueConstraint("endpoint", name="uq_webpush_subscriptions_endpoint"),
        )
        op.create_index(
            "ix_webpush_subscriptions_user_id", "webpush_subscriptions", ["user_id"]
        )

    if not _has_table(inspector, "assistant_conversations"):
        op.create_table(
            "assistant_conversations",
            sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("title", sa.String(length=200), nullable=False),
            sa.Column("course_id", postgresql.UUID(as_uuid=True), nullable=True),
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
        )
        op.create_index(
            "ix_assistant_conversations_user_id", "assistant_conversations", ["user_id"]
        )

    if not _has_table(inspector, "assistant_messages"):
        op.create_table(
            "assistant_messages",
            sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("conversation_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("role", sa.String(length=20), nullable=False),
            sa.Column("content", sa.Text(), nullable=False),
            sa.Column("sources", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
            sa.Column("model", sa.String(length=120), nullable=True),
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
            sa.ForeignKeyConstraint(
                ["conversation_id"], ["assistant_conversations.id"], ondelete="CASCADE"
            ),
            sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
            sa.PrimaryKeyConstraint("id"),
        )
        op.create_index(
            "ix_assistant_messages_conversation_id",
            "assistant_messages",
            ["conversation_id"],
        )
        op.create_index("ix_assistant_messages_user_id", "assistant_messages", ["user_id"])
        op.create_index(
            "ix_assistant_messages_conversation_created",
            "assistant_messages",
            ["conversation_id", "created_at"],
        )


def downgrade() -> None:
    """回滚本轮结构；不主动删除任何导出文件或音频对象。"""
    op.drop_index(
        "ix_assistant_messages_conversation_created", table_name="assistant_messages"
    )
    op.drop_index("ix_assistant_messages_user_id", table_name="assistant_messages")
    op.drop_index("ix_assistant_messages_conversation_id", table_name="assistant_messages")
    op.drop_table("assistant_messages")
    op.drop_index(
        "ix_assistant_conversations_user_id", table_name="assistant_conversations"
    )
    op.drop_table("assistant_conversations")
    op.drop_index("ix_webpush_subscriptions_user_id", table_name="webpush_subscriptions")
    op.drop_table("webpush_subscriptions")
    op.drop_index("ix_email_tokens_purpose", table_name="email_tokens")
    op.drop_index("ix_email_tokens_user_id", table_name="email_tokens")
    op.drop_table("email_tokens")
    op.execute("DROP INDEX IF EXISTS ix_recordings_purpose")
    op.drop_column("recordings", "purpose")
    op.drop_column("course_sessions", "week_numbers")
    op.drop_column("users", "email_verified_at")
