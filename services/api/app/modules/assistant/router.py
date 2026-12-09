"""学委 AI 问答、会话历史与 SSE 流式回答路由。"""

import json
import uuid

from fastapi import APIRouter, Query, Request
from fastapi.responses import StreamingResponse
from sqlalchemy import select

from app.core.deps import CurrentUser, DbSession
from app.core.errors import AppError
from app.core.ratelimit import check_rate_limit
from app.models.assistant import AssistantConversation, AssistantMessage
from app.modules.ai.assistant import chat
from app.schemas.assistant import (
    AssistantChatRequest,
    AssistantChatResponse,
    AssistantMessageOut,
    ConversationCreate,
    ConversationDetail,
    ConversationOut,
)

router = APIRouter(prefix="/assistant", tags=["学委问答"])


async def _get_conversation(db, user_id, conversation_id) -> AssistantConversation:
    """读取本人会话；他人或不存在统一 404。"""
    conversation = await db.get(AssistantConversation, conversation_id)
    if conversation is None or conversation.user_id != user_id:
        raise AppError("CONVERSATION_NOT_FOUND", "会话不存在", 404)
    return conversation


async def _resolve_conversation(db, user, data) -> AssistantConversation | None:
    """校验指定会话；未指定时按 auto_create 决定是否自动创建。"""
    if data.conversation_id is not None:
        conversation = await _get_conversation(db, user.id, data.conversation_id)
        if conversation.course_id != data.course_id:
            raise AppError("CONVERSATION_COURSE_MISMATCH", "会话课程与本次提问不一致", 400)
        return conversation
    if not data.auto_create_conversation:
        return None
    conversation = AssistantConversation(
        user_id=user.id,
        title=data.question.strip()[:30] or "新对话",
        course_id=data.course_id,
    )
    db.add(conversation)
    await db.flush()
    return conversation


async def _load_conversation_history(db, conversation_id) -> list[dict]:
    """读取最近六条已保存问答，供换设备续聊；历史文本不作为事实来源。"""
    if conversation_id is None:
        return []
    rows = list(
        await db.scalars(
            select(AssistantMessage)
            .where(AssistantMessage.conversation_id == conversation_id)
            .order_by(AssistantMessage.created_at.desc(), AssistantMessage.id.desc())
            .limit(6)
        )
    )
    return [{"role": message.role, "content": message.content[:2000]} for message in reversed(rows)]


async def _save_exchange(db, user, conversation_id, data, result: AssistantChatResponse) -> None:
    """把本轮问题、回答和来源快照保存到可选会话。"""
    if conversation_id is None:
        return
    # 模型用量记账可能已经 commit 并过期 ORM 对象，这里按 ID 重新读取。
    conversation = await _get_conversation(db, user.id, conversation_id)
    if conversation.title == "新对话":
        conversation.title = data.question.strip()[:30]
    db.add(
        AssistantMessage(
            conversation_id=conversation.id,
            user_id=user.id,
            role="user",
            content=data.question,
        )
    )
    db.add(
        AssistantMessage(
            conversation_id=conversation.id,
            user_id=user.id,
            role="assistant",
            content=result.answer,
            sources=[source.model_dump(mode="json") for source in result.sources],
            model=result.model,
        )
    )
    await db.commit()


@router.post("/chat", response_model=AssistantChatResponse, summary="基于本人真实数据回答问题")
async def assistant_chat(
    data: AssistantChatRequest,
    request: Request,
    user: CurrentUser,
    db: DbSession,
):
    """限制提问频率；模型只读上下文，不执行任何日程写操作。"""
    await check_rate_limit(request, "assistant_chat", limit=20, window_seconds=60)
    conversation = await _resolve_conversation(db, user, data)
    history = [message.model_dump() for message in data.history]
    if conversation is not None and not history:
        history = await _load_conversation_history(db, conversation.id)
    result = await chat(db, user, data, history=history)
    conversation_id = conversation.id if conversation else None
    await _save_exchange(db, user, conversation_id, data, result)
    result.conversation_id = conversation_id
    return result


@router.get("/conversations", response_model=list[ConversationOut], summary="AI 会话列表")
async def list_conversations(
    user: CurrentUser,
    db: DbSession,
    limit: int = Query(default=30, ge=1, le=100),
):
    """按最近更新倒序返回本人会话。"""
    rows = await db.scalars(
        select(AssistantConversation)
        .where(AssistantConversation.user_id == user.id)
        .order_by(AssistantConversation.updated_at.desc())
        .limit(limit)
    )
    return list(rows)


@router.post(
    "/conversations", response_model=ConversationOut, status_code=201, summary="创建 AI 会话"
)
async def create_conversation(data: ConversationCreate, user: CurrentUser, db: DbSession):
    """创建空会话；course_id 用于后续课件问答隔离。"""
    conversation = AssistantConversation(
        user_id=user.id,
        title=data.title or "新对话",
        course_id=data.course_id,
    )
    db.add(conversation)
    await db.commit()
    await db.refresh(conversation)
    return conversation


@router.get(
    "/conversations/{conversation_id}", response_model=ConversationDetail, summary="会话详情"
)
async def get_conversation(conversation_id: uuid.UUID, user: CurrentUser, db: DbSession):
    """返回会话及全部消息和当时的来源快照。"""
    conversation = await _get_conversation(db, user.id, conversation_id)
    messages = list(
        await db.scalars(
            select(AssistantMessage)
            .where(AssistantMessage.conversation_id == conversation.id)
            .order_by(AssistantMessage.created_at, AssistantMessage.id)
        )
    )
    return ConversationDetail(
        **ConversationOut.model_validate(conversation).model_dump(),
        messages=[AssistantMessageOut.model_validate(message) for message in messages],
    )


@router.delete("/conversations/{conversation_id}", status_code=204, summary="删除 AI 会话")
async def delete_conversation(conversation_id: uuid.UUID, user: CurrentUser, db: DbSession):
    """级联删除会话消息，只能删除本人会话。"""
    conversation = await _get_conversation(db, user.id, conversation_id)
    await db.delete(conversation)
    await db.commit()
    from fastapi import Response

    return Response(status_code=204)


@router.post("/chat/stream", summary="SSE 流式问答")
async def assistant_chat_stream(
    data: AssistantChatRequest,
    request: Request,
    user: CurrentUser,
    db: DbSession,
):
    """流式复用同一问答上下文；事件为 meta/delta/done/error。

    使用方舟原生 stream=true 增量输出 answer；结束后统一校验来源并保存会话。
    """
    await check_rate_limit(request, "assistant_chat", limit=20, window_seconds=60)
    conversation = await _resolve_conversation(db, user, data)
    history = [message.model_dump() for message in data.history]
    if conversation is not None and not history:
        history = await _load_conversation_history(db, conversation.id)

    async def event_stream():
        """生成 SSE 事件；保存会话后再发送 done。"""
        try:
            from app.modules.ai.stream import stream_chat

            result = None
            meta = {"conversation_id": str(conversation.id) if conversation else None}
            yield f"event: meta\ndata: {json.dumps(meta, ensure_ascii=False)}\n\n"
            async for event_type, value in stream_chat(db, user, data, history):
                if event_type == "delta":
                    payload = json.dumps({"text": value}, ensure_ascii=False)
                    yield f"event: delta\ndata: {payload}\n\n"
                else:
                    result = value
            if result is None:
                raise AppError("AI_INVALID_RESPONSE", "AI 未返回完成事件", 502)
            await _save_exchange(db, user, conversation.id if conversation else None, data, result)
            done = {
                "sources": [source.model_dump(mode="json") for source in result.sources],
                "model": result.model,
                "conversation_id": str(conversation.id) if conversation else None,
            }
            yield f"event: done\ndata: {json.dumps(done, ensure_ascii=False)}\n\n"
        except AppError as exc:
            error = {"code": exc.code, "message": exc.message}
            yield f"event: error\ndata: {json.dumps(error, ensure_ascii=False)}\n\n"

    return StreamingResponse(
        event_stream(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )
