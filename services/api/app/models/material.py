"""课程资料模型：保存文件元数据、解析状态与可检索的课件分块。"""

import uuid
from datetime import datetime

from pgvector.sqlalchemy import Vector
from sqlalchemy import (
    BigInteger,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin

# 与数据库迁移中的 vector(1024) 保持一致，不随单次请求改变维度。
MATERIAL_EMBEDDING_DIMENSIONS = 1024


class CourseMaterial(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """属于某门课程且仅本人可见的一份课件或学习资料。"""

    __tablename__ = "course_materials"
    __table_args__ = (
        Index("ix_course_materials_user_course", "user_id", "course_id"),
        CheckConstraint(
            "parse_status IN ('uploaded', 'parsing', 'ready', 'failed')",
            name="ck_course_materials_parse_status",
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    course_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="CASCADE"), nullable=False
    )
    original_name: Mapped[str] = mapped_column(String(255), nullable=False)
    object_key: Mapped[str] = mapped_column(String(600), nullable=False)
    content_type: Mapped[str] = mapped_column(String(120), nullable=False)
    size_bytes: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    parse_status: Mapped[str] = mapped_column(
        String(20), nullable=False, default="uploaded", server_default="uploaded"
    )
    parse_error: Mapped[str | None] = mapped_column(Text)
    page_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0, server_default="0")
    chunk_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0, server_default="0")
    parsed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    embedding_model: Mapped[str | None] = mapped_column(String(160))

    chunks: Mapped[list["MaterialChunk"]] = relationship(
        back_populates="material",
        cascade="all, delete-orphan",
        passive_deletes=True,
    )


class MaterialChunk(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """课件中的一个连续文本块，保留来源页码、标题和向量。"""

    __tablename__ = "material_chunks"
    __table_args__ = (
        UniqueConstraint("material_id", "chunk_index", name="uq_material_chunks_material_index"),
        Index("ix_material_chunks_user_course", "user_id", "course_id"),
        Index(
            "ix_material_chunks_embedding_cosine",
            "embedding",
            postgresql_using="hnsw",
            postgresql_ops={"embedding": "vector_cosine_ops"},
        ),
        CheckConstraint("page_start >= 1", name="ck_material_chunks_page_start"),
        CheckConstraint("page_end >= page_start", name="ck_material_chunks_page_range"),
    )

    material_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("course_materials.id", ondelete="CASCADE"),
        nullable=False,
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    course_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="CASCADE"), nullable=False
    )
    chunk_index: Mapped[int] = mapped_column(Integer, nullable=False)
    content: Mapped[str] = mapped_column(Text, nullable=False)
    page_start: Mapped[int] = mapped_column(Integer, nullable=False)
    page_end: Mapped[int] = mapped_column(Integer, nullable=False)
    heading: Mapped[str | None] = mapped_column(String(500))
    embedding: Mapped[list[float]] = mapped_column(
        Vector(MATERIAL_EMBEDDING_DIMENSIONS), nullable=False
    )
    token_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0)

    material: Mapped[CourseMaterial] = relationship(back_populates="chunks")
