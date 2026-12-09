"""复习卡来源校验、CRUD、确定性间隔算法与掌握度聚合。"""

from datetime import timedelta

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.material import MaterialChunk
from app.models.recording import Minute
from app.models.review import ReviewCard, ReviewLog


def calculate_schedule(card: ReviewCard, rating: int, reviewed_at):
    """根据评分计算下一次间隔；3 分及以上视为记住。

    遗忘：间隔回到 1 天，连续正确清零，lapses +1。
    记住：首次 1 天、第二次 3 天，之后按 ease_factor 增长；评分 5 有额外加成。
    """
    interval_before = card.interval_days
    ease = card.ease_factor or 2.5
    if rating < 3:
        card.lapses += 1
        card.correct_streak = 0
        card.repetitions = 0
        interval = 1
        ease = max(1.3, ease - 0.2)
    else:
        card.correct_streak += 1
        card.repetitions += 1
        if card.repetitions == 1:
            interval = 1
        elif card.repetitions == 2:
            interval = 3
        else:
            interval = max(1, round(max(1, interval_before) * ease))
        if rating == 5:
            interval += 1
        ease = min(3.0, ease + (0.1 if rating >= 4 else 0.0))
    card.ease_factor = round(ease, 2)
    card.interval_days = interval
    card.last_reviewed_at = reviewed_at
    card.next_review_at = reviewed_at + timedelta(days=interval)
    return interval_before, interval


async def validate_source(db, user_id, data) -> None:
    """校验来源归属与课程一致性，防止伪造他人课件或纪要引用。"""
    if data.source_type == "manual":
        return
    if not data.source_id:
        raise AppError("REVIEW_SOURCE_REQUIRED", "AI 卡片必须提供真实来源 ID", 422)
    if data.source_type == "material_chunk":
        chunk = await get_owned_or_404(db, MaterialChunk, data.source_id, user_id)
        if data.course_id and chunk.course_id != data.course_id:
            raise AppError("REVIEW_SOURCE_MISMATCH", "课件来源与课程不一致", 400)
        data.course_id = chunk.course_id
        data.source_material_id = chunk.material_id
        data.page_start = data.page_start or chunk.page_start
        data.page_end = data.page_end or chunk.page_end
        data.evidence = data.evidence or chunk.content[:8000]
    elif data.source_type == "minute":
        minute = await get_owned_or_404(db, Minute, data.source_id, user_id)
        if data.course_id and minute.course_id and minute.course_id != data.course_id:
            raise AppError("REVIEW_SOURCE_MISMATCH", "纪要来源与课程不一致", 400)
        data.course_id = data.course_id or minute.course_id
        data.evidence = data.evidence or minute.summary or minute.topic
    elif data.source_type == "question":
        from app.models.question import Question

        question = await get_owned_or_404(db, Question, data.source_id, user_id)
        if data.course_id and question.course_id and question.course_id != data.course_id:
            raise AppError("REVIEW_SOURCE_MISMATCH", "题目来源与课程不一致", 400)
        data.course_id = data.course_id or question.course_id
        data.evidence = data.evidence or question.stem[:8000]


async def create_card(db, user_id, data) -> ReviewCard:
    """创建卡片并初始化立即到期或指定的下次复习时间。"""
    await validate_source(db, user_id, data)
    card = ReviewCard(
        user_id=user_id,
        next_review_at=now_utc(),
        **data.model_dump(),
    )
    db.add(card)
    await db.commit()
    await db.refresh(card)
    return card


async def list_cards(
    db, user_id, *, course_id=None, tag=None, status=None, due_only=False, limit=100
):
    """按课程、标签、状态和到期时间列出卡片。"""
    stmt = select(ReviewCard).where(ReviewCard.user_id == user_id)
    if course_id:
        stmt = stmt.where(ReviewCard.course_id == course_id)
    if tag:
        stmt = stmt.where(ReviewCard.tags.contains([tag]))
    if status:
        stmt = stmt.where(ReviewCard.status == status)
    if due_only:
        stmt = stmt.where(ReviewCard.status == "confirmed", ReviewCard.next_review_at <= now_utc())
    rows = await db.scalars(
        stmt.order_by(ReviewCard.next_review_at, ReviewCard.created_at).limit(min(limit, 200))
    )
    return list(rows)


async def count_due_cards(db, user_id) -> int:
    """统计全部到期卡，不受队列分页上限影响。"""
    from sqlalchemy import func

    total = await db.scalar(
        select(func.count(ReviewCard.id)).where(
            ReviewCard.user_id == user_id,
            ReviewCard.status == "confirmed",
            ReviewCard.next_review_at <= now_utc(),
        )
    )
    return total or 0


async def update_card(db, user_id, card_id, data) -> ReviewCard:
    """更新卡片内容或状态，不允许直接修改复习算法字段。"""
    card = await get_owned_or_404(db, ReviewCard, card_id, user_id)
    for field, value in data.model_dump(exclude_unset=True).items():
        if value is not None:
            setattr(card, field, value)
    await db.commit()
    await db.refresh(card)
    return card


async def archive_card(db, user_id, card_id) -> None:
    """归档卡片但保留复习历史。"""
    card = await get_owned_or_404(db, ReviewCard, card_id, user_id)
    card.status = "archived"
    await db.commit()


async def submit_review(db, user_id, card_id, data) -> ReviewLog:
    """提交评分并更新卡片；同一 client_review_id 重试返回原复习记录。"""
    existing = await db.scalar(
        select(ReviewLog).where(
            ReviewLog.user_id == user_id,
            ReviewLog.client_review_id == data.client_review_id,
        )
    )
    if existing is not None:
        if existing.card_id != card_id:
            raise AppError("REVIEW_CLIENT_ID_CONFLICT", "该复习请求已用于另一张卡片", 409)
        return existing
    card = await db.scalar(
        select(ReviewCard)
        .where(ReviewCard.id == card_id, ReviewCard.user_id == user_id)
        .with_for_update()
    )
    if card is None:
        raise AppError("RESOURCE_NOT_FOUND", "资源不存在", 404)
    # 获得卡片行锁后再查一次，确保同一卡片的并发评分串行且不会重复更新间隔。
    existing = await db.scalar(
        select(ReviewLog).where(
            ReviewLog.user_id == user_id,
            ReviewLog.client_review_id == data.client_review_id,
        )
    )
    if existing is not None:
        if existing.card_id != card_id:
            raise AppError("REVIEW_CLIENT_ID_CONFLICT", "该复习请求已用于另一张卡片", 409)
        return existing
    if card.status != "confirmed":
        raise AppError("REVIEW_CARD_NOT_CONFIRMED", "只有已确认卡片可以复习", 409)
    reviewed_at = data.reviewed_at or now_utc()
    if reviewed_at.tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "reviewed_at 必须包含时区", 422)
    interval_before, interval_after = calculate_schedule(card, data.rating, reviewed_at)
    log = ReviewLog(
        user_id=user_id,
        card_id=card.id,
        client_review_id=data.client_review_id,
        rating=data.rating,
        reviewed_at=reviewed_at,
        interval_before=interval_before,
        interval_after=interval_after,
        time_spent_sec=data.time_spent_sec,
    )
    db.add(log)
    try:
        await db.commit()
    except IntegrityError as exc:
        # 并发重试可能同时通过预查；唯一键冲突后返回已提交的原日志。
        await db.rollback()
        winner = await db.scalar(
            select(ReviewLog).where(
                ReviewLog.user_id == user_id,
                ReviewLog.client_review_id == data.client_review_id,
            )
        )
        if winner is None:
            raise
        if winner.card_id != card_id:
            raise AppError("REVIEW_CLIENT_ID_CONFLICT", "该复习请求已用于另一张卡片", 409) from exc
        return winner
    await db.refresh(log)
    return log


async def knowledge_stats(db, user_id, course_id=None) -> list[dict]:
    """按知识点聚合成片数据；没有知识点的卡片归入“未分类”。"""
    cards = await list_cards(db, user_id, course_id=course_id, status="confirmed", limit=200)
    logs = list(await db.scalars(select(ReviewLog).where(ReviewLog.user_id == user_id).limit(5000)))
    by_card = {log.card_id: [] for log in logs}
    for log in logs:
        by_card.setdefault(log.card_id, []).append(log)
    groups: dict[str, dict] = {}
    for card in cards:
        points = card.knowledge_points or ["未分类"]
        for point in points:
            group = groups.setdefault(
                point,
                {
                    "key": point,
                    "course_id": card.course_id,
                    "card_count": 0,
                    "due_count": 0,
                    "review_count": 0,
                    "correct_count": 0,
                },
            )
            group["card_count"] += 1
            group["due_count"] += int(card.next_review_at <= now_utc())
            for log in by_card.get(card.id, []):
                group["review_count"] += 1
                group["correct_count"] += int(log.rating >= 3)
    result = []
    for group in groups.values():
        group["accuracy"] = (
            round(group["correct_count"] / group["review_count"], 4)
            if group["review_count"]
            else None
        )
        result.append(group)
    return sorted(result, key=lambda item: (-item["due_count"], item["key"]))
