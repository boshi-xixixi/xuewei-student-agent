"""跨端视觉实验配置与用户稳定分组。"""

import uuid
from datetime import datetime

from sqlalchemy import Boolean, DateTime, ForeignKey, Index, Integer, String, UniqueConstraint
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class Experiment(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """实验定义；key 与客户端约定一致，不通过通用后台任意执行代码。"""

    __tablename__ = "experiments"

    key: Mapped[str] = mapped_column(String(80), unique=True, nullable=False)
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    description: Mapped[str] = mapped_column(String(500), default="", nullable=False)
    enabled: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    # 0 表示完全关闭自动分流；100 表示所有新用户都进入实验。
    traffic_percent: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    variants: Mapped[str] = mapped_column(String(200), default="a,b", nullable=False)
    updated_by: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True))


class ExperimentAssignment(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """用户在单个实验中的分组；自动分组和手动预览各保留一条，互不覆盖。"""

    __tablename__ = "experiment_assignments"
    __table_args__ = (
        UniqueConstraint(
            "experiment_key",
            "user_id",
            "source",
            name="uq_experiment_assignment_user",
        ),
        Index("ix_experiment_assignments_key_variant", "experiment_key", "variant"),
    )

    experiment_key: Mapped[str] = mapped_column(String(80), nullable=False)
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    variant: Mapped[str] = mapped_column(String(20), nullable=False)
    source: Mapped[str] = mapped_column(String(20), default="auto", nullable=False)
    assigned_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
