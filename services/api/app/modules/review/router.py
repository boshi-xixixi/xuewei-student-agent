"""复习卡、今日队列、评分与知识点掌握度接口。"""

import uuid

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select

from app.core.config import settings
from app.core.database import get_db
from app.core.deps import CurrentUser, get_owned_or_404
from app.core.errors import AppError
from app.core.ratelimit import check_user_rate_limit
from app.models.material import MaterialChunk
from app.models.recording import Minute
from app.models.review import ReviewCard
from app.modules.ai.client import chat_json
from app.modules.review import service
from app.schemas.review import (
    AICardCandidate,
    AICardCandidatesResponse,
    KnowledgeStatOut,
    ReviewCardCreate,
    ReviewCardOut,
    ReviewCardUpdate,
    ReviewLogOut,
    ReviewQueueOut,
    ReviewSubmitRequest,
)

router = APIRouter(prefix="/review", tags=["复习卡"])


@router.get("/cards", response_model=list[ReviewCardOut], summary="复习卡列表")
async def list_cards(
    user: CurrentUser,
    course_id: uuid.UUID | None = None,
    tag: str | None = None,
    status: str | None = Query(default=None, pattern="^(draft|confirmed|archived)$"),
    due_only: bool = False,
    limit: int = Query(default=100, ge=1, le=200),
    db=Depends(get_db),
):
    """按课程、标签、状态和到期时间筛选本人卡片。"""
    return await service.list_cards(
        db, user.id, course_id=course_id, tag=tag, status=status, due_only=due_only, limit=limit
    )


@router.post("/cards", response_model=ReviewCardOut, status_code=201, summary="创建复习卡")
async def create_card(data: ReviewCardCreate, user: CurrentUser, db=Depends(get_db)):
    """手动创建或确认 AI 候选；来源必须属于本人。"""
    await check_user_rate_limit(user.id, "review_card_write", 120, 60)
    return await service.create_card(db, user.id, data)


@router.get("/queue/today", response_model=ReviewQueueOut, summary="今日待复习队列")
async def today_queue(
    user: CurrentUser,
    limit: int = Query(default=50, ge=1, le=200),
    db=Depends(get_db),
):
    """只返回已确认且到期的卡片，草稿和归档卡不进入队列。"""
    items = await service.list_cards(db, user.id, status="confirmed", due_only=True, limit=limit)
    total_due = await service.count_due_cards(db, user.id)
    return {"items": items, "total_due": total_due}


@router.get("/stats/knowledge", response_model=list[KnowledgeStatOut], summary="知识点掌握度")
async def knowledge_stats(
    user: CurrentUser,
    course_id: uuid.UUID | None = None,
    db=Depends(get_db),
):
    """按知识点返回复习次数、正确率和待复习数，不做班级排名。"""
    return await service.knowledge_stats(db, user.id, course_id)


@router.post(
    "/cards/candidates",
    response_model=AICardCandidatesResponse,
    summary="生成 AI 复习卡候选",
)
async def generate_candidates(
    user: CurrentUser,
    source_type: str = Query(pattern="^(material_chunk|minute)$"),
    source_id: uuid.UUID = Query(...),
    max_items: int = Query(default=5, ge=1, le=10),
    db=Depends(get_db),
):
    """从本人课件分块或纪要生成候选；只返回结果，不直接写入复习队列。"""
    await check_user_rate_limit(user.id, "review_ai_candidates", 10, 60)
    if source_type == "material_chunk":
        source = await get_owned_or_404(db, MaterialChunk, source_id, user.id)
        content = source.content[:8000]
        course_id = source.course_id
        page = source.page_start
    else:
        source = await get_owned_or_404(db, Minute, source_id, user.id)
        content = (
            f"主题：{source.topic or ''}\n摘要：{source.summary or ''}\n"
            f"重点：{source.key_points or []}"
        )[:8000]
        course_id = source.course_id
        page = None
    result = await chat_json(
        "你是严谨的复习卡生成助手，只能依据提供的原文出题，答案必须能由原文支撑。",
        f"请生成最多 {max_items} 张问答卡，只返回 JSON："
        '{"candidates":[{"question":"...","answer":"...","evidence":"原文依据"}]}。'
        f"不得补充原文没有的知识。\n原文：\n{content}",
        user_id=user.id,
        db=db,
    )
    raw = result.get("candidates")
    if not isinstance(raw, list):
        raise AppError("AI_INVALID_JSON", "AI 未返回有效卡片候选", 502)
    candidates = []
    for item in raw[:max_items]:
        if not isinstance(item, dict) or not item.get("question") or not item.get("answer"):
            continue
        candidates.append(
            AICardCandidate(
                question=str(item["question"])[:4000],
                answer=str(item["answer"])[:8000],
                evidence=str(item.get("evidence") or content[:2000])[:8000],
                page_start=page,
                page_end=page,
            )
        )
    # course_id 供客户端确认时回传，不在这里创建任何记录。
    _ = course_id
    return AICardCandidatesResponse(
        source_type=source_type,
        source_id=source_id,
        candidates=candidates,
        model=settings.ark_llm_model,
    )


@router.get("/cards/{card_id}", response_model=ReviewCardOut, summary="复习卡详情")
async def get_card(card_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """读取本人卡片。"""
    return await get_owned_or_404(db, ReviewCard, card_id, user.id)


@router.patch("/cards/{card_id}", response_model=ReviewCardOut, summary="修改复习卡")
async def update_card(
    card_id: uuid.UUID, data: ReviewCardUpdate, user: CurrentUser, db=Depends(get_db)
):
    """修改内容、标签或归档状态。"""
    return await service.update_card(db, user.id, card_id, data)


@router.delete("/cards/{card_id}", status_code=204, summary="删除复习卡")
async def delete_card(card_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """删除卡片及其复习记录；如需保留历史可改为 archived。"""
    from app.models.review import ReviewCard

    card = await get_owned_or_404(db, ReviewCard, card_id, user.id)
    await db.delete(card)
    await db.commit()


@router.post("/cards/{card_id}/archive", response_model=ReviewCardOut, summary="归档复习卡")
async def archive_card(card_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """归档后不再进入今日队列，但保留复习历史。"""
    await service.archive_card(db, user.id, card_id)
    return await get_owned_or_404(db, ReviewCard, card_id, user.id)


@router.post("/cards/{card_id}/reviews", response_model=ReviewLogOut, summary="提交复习评分")
async def submit_review(
    card_id: uuid.UUID, data: ReviewSubmitRequest, user: CurrentUser, db=Depends(get_db)
):
    """提交评分并安排下次复习；重复 client_review_id 不重复计数。"""
    await check_user_rate_limit(user.id, "review_submit", 120, 60)
    return await service.submit_review(db, user.id, card_id, data)


@router.get("/cards/{card_id}/reviews", response_model=list[ReviewLogOut], summary="复习记录")
async def list_reviews(card_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """按时间倒序返回本人指定卡片的复习记录。"""
    from app.models.review import ReviewLog

    await get_owned_or_404(db, ReviewCard, card_id, user.id)
    return list(
        await db.scalars(
            select(ReviewLog)
            .where(ReviewLog.user_id == user.id, ReviewLog.card_id == card_id)
            .order_by(ReviewLog.reviewed_at.desc())
            .limit(200)
        )
    )
