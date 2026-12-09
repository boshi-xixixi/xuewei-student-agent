"""通知解析、逐项编辑与人工确认业务。"""

import uuid
from datetime import datetime

from sqlalchemy import select, text
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.academic import Course
from app.models.ddl import Ddl
from app.models.notice import Notice, NoticeItem
from app.modules.ai.client import chat_json
from app.modules.notice.parser import SYSTEM_PROMPT, normalize_parsed_result
from app.schemas.notice import ManualNoticeCreate, NoticeCreate


async def create_and_parse_notice(db: AsyncSession, user_id, data: NoticeCreate) -> Notice:
    """保存原文并调用模型；失败时保留原文，状态改为 needs_manual，而不是丢弃。"""
    if data.course_id:
        await get_owned_or_404(db, Course, data.course_id, user_id)
    notice = Notice(
        user_id=user_id,
        course_id=data.course_id,
        source_type=data.source_type,
        source_label=data.source_label,
        raw_text=data.raw_text,
        status="parsing",
    )
    db.add(notice)
    await db.commit()
    try:
        parsed = await chat_json(SYSTEM_PROMPT, data.raw_text, user_id=user_id, db=db)
        notice.parsed_result = normalize_parsed_result(parsed)
        notice.parser_model = "ark"
        tasks = notice.parsed_result["task"]["items"]
        if not tasks:
            notice.status = "needs_manual"
            notice.parse_error = "没有提取到明确待办，请手动填写"
        else:
            notice.status = "needs_confirmation"
            for index, task in enumerate(tasks):
                due_at = _parse_due_at(task.get("due_at"))
                db.add(
                    NoticeItem(
                        notice_id=notice.id,
                        user_id=user_id,
                        item_key=f"task_{index}",
                        sort_no=index,
                        title=task["title"],
                        due_at=due_at,
                        due_text=task.get("due_text"),
                        details=task.get("details"),
                        evidence=task.get("evidence"),
                        selected=True,
                        extra={"source": "ai"},
                    )
                )
    except AppError as exc:
        notice.status = "needs_manual"
        notice.parse_error = exc.message
    await db.commit()
    return await get_notice(db, user_id, notice.id)


async def create_manual_notice(db: AsyncSession, user_id, data: ManualNoticeCreate) -> Notice:
    """AI 不可用或解析失败时，由用户手动建立候选待办。"""
    if data.course_id:
        await get_owned_or_404(db, Course, data.course_id, user_id)
    notice = Notice(
        user_id=user_id,
        course_id=data.course_id,
        source_type="manual",
        source_label=data.source_label,
        raw_text=data.raw_text,
        status="needs_confirmation",
        parsed_result={
            "deadline": {"text": None, "due_at": None, "evidence": None},
            "task": {
                "items": [item.model_dump(mode="json") for item in data.tasks],
                "evidence": None,
            },
            "materials": {"mentioned": False, "text": "未提及", "evidence": None},
            "conflicts": {"reported_text": None, "evidence": None},
            "evidence": {"quotes": []},
        },
    )
    db.add(notice)
    await db.flush()
    for index, item in enumerate(data.tasks):
        if item.due_at and item.due_at.tzinfo is None:
            raise AppError("TIMEZONE_REQUIRED", "due_at 必须包含时区")
        db.add(
            NoticeItem(
                notice_id=notice.id,
                user_id=user_id,
                item_key=f"manual_{index}",
                sort_no=index,
                title=item.title,
                due_at=item.due_at,
                due_text=item.due_text,
                details=item.details,
                evidence=item.evidence,
                selected=True,
                extra={"source": "manual"},
            )
        )
    await db.commit()
    return await get_notice(db, user_id, notice.id)


async def get_notice(db: AsyncSession, user_id, notice_id) -> Notice:
    """读取通知及候选项，并校验归属。"""
    notice = await db.scalar(
        select(Notice)
        .options(selectinload(Notice.items))
        .where(Notice.id == notice_id, Notice.user_id == user_id)
    )
    if notice is None:
        raise AppError("NOTICE_NOT_FOUND", "通知不存在", 404)
    notice.items.sort(key=lambda item: item.sort_no)
    return notice


async def list_notices(db: AsyncSession, user_id, status: str | None, limit: int) -> list[Notice]:
    """按创建时间倒序列出通知，并一次加载候选项避免 N+1。"""
    stmt = select(Notice).options(selectinload(Notice.items)).where(Notice.user_id == user_id)
    if status and status != "all":
        stmt = stmt.where(Notice.status == status)
    notices = list(await db.scalars(stmt.order_by(Notice.created_at.desc()).limit(limit)))
    for notice in notices:
        notice.items.sort(key=lambda item: item.sort_no)
    return notices


async def update_notice_item(db: AsyncSession, user_id, notice_id, item_id, data) -> NoticeItem:
    """确认前修改候选事项；已确认项不允许再改，避免与正式 DDL 不一致。"""
    await get_notice(db, user_id, notice_id)
    item = await db.scalar(
        select(NoticeItem).where(
            NoticeItem.id == item_id,
            NoticeItem.notice_id == notice_id,
            NoticeItem.user_id == user_id,
        )
    )
    if item is None:
        raise AppError("NOTICE_ITEM_NOT_FOUND", "候选事项不存在", 404)
    if item.confirmed:
        raise AppError("ITEM_ALREADY_CONFIRMED", "该事项已确认，请到 DDL 中修改", 409)
    values = data.model_dump(exclude_unset=True)
    if values.get("due_at") and values["due_at"].tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "due_at 必须包含时区")
    for field, value in values.items():
        setattr(item, field, value)
    await db.commit()
    await db.refresh(item)
    return item


async def confirm_notice(
    db: AsyncSession, user_id, notice_id, item_ids: list[uuid.UUID] | None, course_id=None
) -> tuple[Notice, int, int, list[uuid.UUID]]:
    """把选中且未确认的事项写入正式 DDL；重复确认不会重复创建。"""
    notice = await get_notice(db, user_id, notice_id)
    if notice.status == "confirmed" and not notice.items:
        raise AppError("NOTICE_ALREADY_CONFIRMED", "这条通知已确认", 409)
    if course_id:
        await get_owned_or_404(db, Course, course_id, user_id)
    # 串行化同一通知的并发确认，防止双击产生重复 DDL。
    await db.execute(
        text("SELECT pg_advisory_xact_lock(hashtextextended(:lock_key, 0))"),
        {"lock_key": f"notice-confirm:{notice.id}"},
    )
    # 等待锁期间另一请求可能已确认，必须丢弃旧关系状态后重新读取。
    db.expire_all()
    notice = await get_notice(db, user_id, notice_id)
    if course_id:
        notice.course_id = course_id
    selected = [
        item
        for item in notice.items
        if (item_ids is None and item.selected) or (item_ids is not None and item.id in item_ids)
    ]
    created_ids: list[uuid.UUID] = []
    created_count = 0
    skipped = 0
    for item in selected:
        if item.confirmed and item.ddl_id:
            created_ids.append(item.ddl_id)
            skipped += 1
            continue
        if not item.evidence or not item.evidence.strip():
            raise AppError(
                "EVIDENCE_REQUIRED",
                f"待办“{item.title}”缺少原文证据，请补充后再确认",
                400,
            )
        if item.evidence.strip() not in notice.raw_text:
            raise AppError(
                "EVIDENCE_NOT_IN_SOURCE",
                f"待办“{item.title}”的证据必须是通知原文中的连续原句",
                400,
            )
        if item.due_at and item.due_at.tzinfo is None:
            raise AppError("TIMEZONE_REQUIRED", "截止时间必须包含时区")
        ddl = Ddl(
            user_id=user_id,
            course_id=notice.course_id,
            title=item.title,
            description=item.details,
            due_at=item.due_at,
            source="notice",
            source_id=notice.id,
            evidence=item.evidence,
            extra={"notice_item_id": str(item.id), "due_text": item.due_text},
        )
        db.add(ddl)
        await db.flush()
        item.confirmed = True
        item.ddl_id = ddl.id
        created_count += 1
        created_ids.append(ddl.id)
    if not created_ids and not selected:
        raise AppError("NO_ITEM_SELECTED", "请至少选择一条要确认的事项", 400)
    if all(item.confirmed for item in notice.items):
        notice.status = "confirmed"
        notice.confirmed_at = now_utc()
    else:
        notice.status = "partially_confirmed"
    await db.commit()
    return notice, created_count, skipped, created_ids


def _parse_due_at(value: str | None) -> datetime | None:
    """仅接受带时区的完整日期时间；相对时间保留原文但不擅自换算。"""
    if not value:
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed if parsed.tzinfo else None
