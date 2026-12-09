"""add batch asr tracking

Revision ID: b2c3d4e5f6a7
Revises: a1b2c3d4e5f6
Create Date: 2026-12-05 18:29:51.654559
"""

from collections.abc import Sequence

from alembic import op

revision: str = "b2c3d4e5f6a7"
down_revision: str | None = "a1b2c3d4e5f6"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """增加课后 ASR 追踪与分句来源；使用 IF NOT EXISTS 兼容测试库部分建表。"""
    op.execute(
        "ALTER TABLE recordings "
        "ADD COLUMN IF NOT EXISTS asr_usage_recorded BOOLEAN NOT NULL DEFAULT false, "
        "ADD COLUMN IF NOT EXISTS asr_started_at TIMESTAMPTZ, "
        "ADD COLUMN IF NOT EXISTS asr_completed_at TIMESTAMPTZ, "
        "ADD COLUMN IF NOT EXISTS asr_attempts INTEGER NOT NULL DEFAULT 0, "
        "ADD COLUMN IF NOT EXISTS asr_provider VARCHAR(40), "
        "ADD COLUMN IF NOT EXISTS asr_audio_hash VARCHAR(64)"
    )
    op.execute(
        "ALTER TABLE transcript_segments "
        "ADD COLUMN IF NOT EXISTS source VARCHAR(20) NOT NULL DEFAULT 'manual'"
    )


def downgrade() -> None:
    """移除课后 ASR 追踪字段。"""
    op.execute("ALTER TABLE transcript_segments DROP COLUMN IF EXISTS source")
    op.execute(
        "ALTER TABLE recordings "
        "DROP COLUMN IF EXISTS asr_audio_hash, "
        "DROP COLUMN IF EXISTS asr_provider, "
        "DROP COLUMN IF EXISTS asr_attempts, "
        "DROP COLUMN IF EXISTS asr_completed_at, "
        "DROP COLUMN IF EXISTS asr_started_at, "
        "DROP COLUMN IF EXISTS asr_usage_recorded"
    )
