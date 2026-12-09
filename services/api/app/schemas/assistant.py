"""学委问答的请求与响应契约。"""

import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field

from app.schemas.common import ORMModel


class AssistantHistoryMessage(BaseModel):
    """最近一轮对话中的一条消息，只用于理解追问，不作为事实来源。"""

    role: Literal["user", "assistant"]
    content: str = Field(min_length=1, max_length=2000)


class AssistantChatRequest(BaseModel):
    """用户提问及最近对话历史。"""

    question: str = Field(min_length=2, max_length=500)
    history: list[AssistantHistoryMessage] = Field(default_factory=list, max_length=6)
    course_id: uuid.UUID | None = Field(default=None, description="传入后同时检索该课程课件")
    conversation_id: uuid.UUID | None = Field(default=None, description="可选，保存到指定会话")
    auto_create_conversation: bool = Field(
        default=False,
        description="未传 conversation_id 时是否自动创建会话；响应和 SSE meta/done 会返回其 ID",
    )


class AssistantSource(BaseModel):
    """回答引用的真实业务记录，供客户端展示“依据”。"""

    type: Literal["ddl", "course", "notice", "minutes", "material"]
    id: str
    title: str
    detail: str | None = None
    course_id: str | None = None
    recording_id: str | None = None
    material_id: str | None = None
    material_name: str | None = None
    page_start: int | None = None
    page_end: int | None = None
    quote: str | None = None
    chunk_id: str | None = None


class ConversationCreate(BaseModel):
    """创建空问答会话。"""

    title: str | None = Field(default=None, max_length=200)
    course_id: uuid.UUID | None = None


class AssistantMessageOut(ORMModel):
    """会话中的一条消息及来源快照。"""

    id: uuid.UUID
    role: Literal["user", "assistant"]
    content: str
    sources: list[AssistantSource] = Field(default_factory=list)
    model: str | None = None
    created_at: datetime


class ConversationOut(ORMModel):
    """会话列表项。"""

    id: uuid.UUID
    title: str
    course_id: uuid.UUID | None
    created_at: datetime
    updated_at: datetime


class ConversationDetail(ConversationOut):
    """会话详情及全部消息。"""

    messages: list[AssistantMessageOut] = Field(default_factory=list)


class AssistantChatResponse(BaseModel):
    """模型回答及经过服务端校验的来源列表。"""

    answer: str
    sources: list[AssistantSource] = Field(default_factory=list)
    model: str
    conversation_id: uuid.UUID | None = None
    scope: str = "仅依据你的课表、待办、通知和已生成纪要回答"
