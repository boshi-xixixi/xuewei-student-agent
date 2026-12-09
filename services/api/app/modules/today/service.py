"""今日流聚合：只取今天需要关注的信息，不做数据仪表盘。"""

from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.time import local_today, now_utc
from app.models.notice import Notice
from app.models.notification import Notification
from app.models.study import StudyPlan, StudyPlanItem
from app.modules.academic.service import get_day_schedule
from app.modules.ddl.service import list_ddls, serialize_ddls
from app.schemas.today import RecordingSuggestion, TodayBriefing, TodayResponse


async def get_today(db: AsyncSession, user) -> TodayResponse:
    """聚合今日课程、未来 72 小时待办、高亮提醒和待确认通知。"""
    today = local_today()
    schedule = await get_day_schedule(db, user.id, today)
    current = now_utc()
    ddls = await list_ddls(
        db,
        user.id,
        status="pending",
        due_after=current - timedelta(days=1),
        due_before=current + timedelta(days=30),
        limit=20,
    )
    # 无截止时间的待办也应出现在今日，合并后按创建顺序由列表服务排序。
    no_due = await list_ddls(db, user.id, status="pending", limit=20)
    merged = {item.id: item for item in ddls}
    for item in no_due:
        if item.due_at is None:
            merged[item.id] = item
    ddl_out = await serialize_ddls(db, user.id, list(merged.values())[:20], current)

    pending_notices = await db.scalar(
        select(func.count(Notice.id)).where(
            Notice.user_id == user.id, Notice.status == "needs_confirmation"
        )
    )
    unread = await db.scalar(
        select(func.count(Notification.id)).where(
            Notification.user_id == user.id, Notification.read_at.is_(None)
        )
    )
    highlights = list(
        (
            await db.scalars(
                select(Notification)
                .where(
                    Notification.user_id == user.id,
                    Notification.dismissed_at.is_(None),
                    Notification.priority >= 60,
                )
                .order_by(Notification.created_at.desc())
                .limit(3)
            )
        ).all()
    )
    highlight_data = [
        {
            "id": str(item.id),
            "type": item.type,
            "title": item.title,
            "body": item.body,
            "payload": item.payload,
            "created_at": item.created_at,
        }
        for item in highlights
    ]
    briefing = _build_briefing(schedule.courses, ddl_out)
    auto_record = user.preferences.get("auto_record") is True
    recording_suggestion = _build_recording_suggestion(schedule.courses, auto_record)
    tonight_plan = await _get_tonight_summary(db, user.id, today)
    return TodayResponse(
        date=today,
        weekday=today.isoweekday(),
        teaching_week=schedule.teaching_week,
        week_type=schedule.week_type,
        setup_required=schedule.setup_required,
        holiday_name=schedule.holiday_name,
        briefing=briefing,
        highlights=highlight_data,
        courses=schedule.courses,
        todos=ddl_out,
        pending_notice_count=pending_notices or 0,
        unread_notification_count=unread or 0,
        recording_suggestion=recording_suggestion,
        tonight_plan=tonight_plan,
    )


async def _get_tonight_summary(db, user_id, day):
    """读取当天最近一个未放弃计划的进度，供今日页轻量展示。"""
    from app.schemas.today import TonightPlanSummary

    plan = await db.scalar(
        select(StudyPlan)
        .where(
            StudyPlan.user_id == user_id,
            StudyPlan.plan_date == day,
            StudyPlan.status.in_(["draft", "confirmed", "in_progress", "completed"]),
        )
        .order_by(StudyPlan.created_at.desc())
        .limit(1)
    )
    if plan is None:
        return None
    items = list(
        await db.scalars(
            select(StudyPlanItem)
            .where(StudyPlanItem.plan_id == plan.id, StudyPlanItem.user_id == user_id)
            .order_by(StudyPlanItem.position)
        )
    )
    # 已完成和已跳过都是终态；计划完成后不能再把跳过项显示成“下一件事”。
    next_item = next((item for item in items if item.status not in {"completed", "skipped"}), None)
    return TonightPlanSummary(
        plan_id=plan.id,
        status=plan.status,
        total_items=len(items),
        completed_items=sum(item.status == "completed" for item in items),
        next_title=next_item.title if next_item else None,
        estimated_minutes=sum(item.estimated_minutes for item in items),
    )


def _build_recording_suggestion(courses, auto_record: bool) -> RecordingSuggestion:
    """根据 auto_record 偏好和正在进行的课程生成入口建议，不执行自动录音。"""
    ongoing = next(
        (item for item in courses if item.status == "ongoing" and item.recording_enabled),
        None,
    )
    if ongoing is None:
        return RecordingSuggestion(
            auto_record_preference=auto_record,
            reason="当前没有允许录音且正在进行的课程",
        )
    return RecordingSuggestion(
        show_quick_entry=auto_record,
        auto_record_preference=auto_record,
        course_id=ongoing.course_id,
        session_id=ongoing.session_id,
        reason="可快速开始课堂录音；仍需本人确认录音与上传授权",
    )


def _build_briefing(courses, todos) -> TodayBriefing:
    """用确定性数据生成一句简短早间简报，不调用 LLM。"""
    active_courses = [item for item in courses if item.status not in {"cancelled", "moved"}]
    urgent = next(
        (item for item in todos if item.urgency in {"overdue", "within_1h", "within_24h"}), None
    )
    parts: list[str] = []
    if active_courses:
        parts.append(f"今天有 {len(active_courses)} 节课")
    else:
        parts.append("今天没有课")
    if urgent:
        parts.append(f"「{urgent.title}」{urgent.remaining_text}")
    text = "，".join(parts) + "。"
    return TodayBriefing(title="今日简报", text=text)
