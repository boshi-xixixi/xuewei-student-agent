"""通知原文、五节解析结果与逐项确认记录。"""

import uuid
from datetime import datetime
from typing import Any

from sqlalchemy import DateTime, ForeignKey, Index, Integer, String, Text
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class Notice(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """一条通知的原文与解析结果；确认前不会影响正式时间轴。"""

    __tablename__ = "notices"
    __table_args__ = (Index("ix_notices_user_status", "user_id", "status"),)

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    course_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("courses.id", ondelete="SET NULL"), index=True
    )
    source_type: Mapped[str] = mapped_column(String(20), default="paste", nullable=False)
    source_label: Mapped[str | None] = mapped_column(String(200))
    raw_text: Mapped[str | None] = mapped_column(Text)
    image_object_key: Mapped[str | None] = mapped_column(String(600))
    status: Mapped[str] = mapped_column(String(20), default="parsing", nullable=False, index=True)
    # 固定包含 deadline / task / materials / conflicts / evidence 五节。
    parsed_result: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict, nullable=False)
    parser_model: Mapped[str | None] = mapped_column(String(120))
    parse_error: Mapped[str | None] = mapped_column(String(500))
    confirmed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    items: Mapped[list["NoticeItem"]] = relationship(
        back_populates="notice", cascade="all, delete-orphan", lazy="selectin"
    )


class NoticeItem(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """可逐项核对/编辑的候选待办，evidence 必须回指通知原文。"""

    __tablename__ = "notice_items"
    __table_args__ = (Index("ix_notice_items_notice_order", "notice_id", "sort_no"),)

    notice_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("notices.id", ondelete="CASCADE"), index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    item_key: Mapped[str] = mapped_column(String(80), nullable=False)
    sort_no: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    title: Mapped[str] = mapped_column(String(300), nullable=False)
    due_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    due_text: Mapped[str | None] = mapped_column(String(200))
    details: Mapped[str | None] = mapped_column(Text)
    evidence: Mapped[str | None] = mapped_column(Text)
    selected: Mapped[bool] = mapped_column(default=True, nullable=False)
    confirmed: Mapped[bool] = mapped_column(default=False, nullable=False)
    ddl_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True))
    extra: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict, nullable=False)
    notice: Mapped[Notice] = relationship(back_populates="items")
