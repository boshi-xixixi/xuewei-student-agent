"""add material parsing and vector chunks

Revision ID: c3d4e5f6a7b8
Revises: b2c3d4e5f6a7
Create Date: 2026-12-05 18:54:08.454492
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from pgvector.sqlalchemy import Vector
from sqlalchemy.dialects import postgresql

revision: str = "c3d4e5f6a7b8"
down_revision: str | None = "b2c3d4e5f6a7"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """增加资料解析状态和 1024 维课件分块表；扩展只在当前数据库启用。"""
    op.execute("CREATE EXTENSION IF NOT EXISTS vector")
    op.execute(
        "ALTER TABLE course_materials "
        "ADD COLUMN IF NOT EXISTS parse_status VARCHAR(20) NOT NULL DEFAULT 'uploaded', "
        "ADD COLUMN IF NOT EXISTS parse_error TEXT, "
        "ADD COLUMN IF NOT EXISTS page_count INTEGER NOT NULL DEFAULT 0, "
        "ADD COLUMN IF NOT EXISTS chunk_count INTEGER NOT NULL DEFAULT 0, "
        "ADD COLUMN IF NOT EXISTS parsed_at TIMESTAMPTZ, "
        "ADD COLUMN IF NOT EXISTS embedding_model VARCHAR(160)"
    )
    op.create_table(
        "material_chunks",
        sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("course_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("material_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("chunk_index", sa.Integer(), nullable=False),
        sa.Column("content", sa.Text(), nullable=False),
        sa.Column("page_start", sa.Integer(), nullable=False),
        sa.Column("page_end", sa.Integer(), nullable=False),
        sa.Column("heading", sa.String(length=500)),
        sa.Column("embedding", Vector(1024), nullable=False),
        sa.Column("token_count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.ForeignKeyConstraint(["course_id"], ["courses.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["material_id"], ["course_materials.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("material_id", "chunk_index", name="uq_material_chunks_material_index"),
        sa.CheckConstraint("page_start >= 1", name="ck_material_chunks_page_start"),
        sa.CheckConstraint("page_end >= page_start", name="ck_material_chunks_page_range"),
    )
    op.create_index("ix_material_chunks_user_id", "material_chunks", ["user_id"])
    op.create_index("ix_material_chunks_course_id", "material_chunks", ["course_id"])
    op.create_index("ix_material_chunks_material_id", "material_chunks", ["material_id"])
    op.create_index("ix_material_chunks_user_course", "material_chunks", ["user_id", "course_id"])
    op.create_index(
        "ix_material_chunks_embedding_cosine",
        "material_chunks",
        ["embedding"],
        postgresql_using="hnsw",
        postgresql_ops={"embedding": "vector_cosine_ops"},
    )
    op.create_check_constraint(
        "ck_course_materials_parse_status",
        "course_materials",
        "parse_status IN ('uploaded', 'parsing', 'ready', 'failed')",
    )


def downgrade() -> None:
    """删除课件分块及解析状态，不删除原始资料文件。"""
    op.drop_constraint("ck_course_materials_parse_status", "course_materials", type_="check")
    op.drop_index("ix_material_chunks_embedding_cosine", table_name="material_chunks")
    op.drop_index("ix_material_chunks_user_course", table_name="material_chunks")
    op.drop_index("ix_material_chunks_material_id", table_name="material_chunks")
    op.drop_index("ix_material_chunks_course_id", table_name="material_chunks")
    op.drop_index("ix_material_chunks_user_id", table_name="material_chunks")
    op.drop_table("material_chunks")
    op.execute(
        "ALTER TABLE course_materials "
        "DROP COLUMN IF EXISTS embedding_model, "
        "DROP COLUMN IF EXISTS parsed_at, "
        "DROP COLUMN IF EXISTS chunk_count, "
        "DROP COLUMN IF EXISTS page_count, "
        "DROP COLUMN IF EXISTS parse_error, "
        "DROP COLUMN IF EXISTS parse_status"
    )
