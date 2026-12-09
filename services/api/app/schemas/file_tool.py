"""文件工具箱任务的 API 契约；不暴露对象存储键和 OCR 全文。"""

import uuid
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field

from app.schemas.common import ORMModel

FileOperation = Literal["image_to_pdf", "pdf_merge", "pdf_split", "ocr"]
FileJobStatus = Literal["queued", "processing", "succeeded", "failed"]


class FileJobOut(ORMModel):
    """任务状态与结果元数据；客户端通过固定下载接口获取产物。"""

    id: uuid.UUID
    operation: FileOperation
    status: FileJobStatus
    client_job_id: str | None = None
    options: dict[str, Any] = Field(default_factory=dict)
    result_name: str | None = None
    result_content_type: str | None = None
    error_code: str | None = None
    error_message: str | None = None
    page_count: int = 0
    created_at: datetime
    started_at: datetime | None = None
    finished_at: datetime | None = None
    expires_at: datetime | None = None


class FileJobListMeta(BaseModel):
    """任务列表分页信息。"""

    page: int = Field(ge=1)
    page_size: int = Field(ge=1, le=100)
    total: int = Field(ge=0)


class FileJobListOut(BaseModel):
    """分页任务列表；OCR 文本不随列表返回。"""

    items: list[FileJobOut]
    meta: FileJobListMeta
