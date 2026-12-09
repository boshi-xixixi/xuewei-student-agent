"""确定性提醒扫描：只依据已确认的 DDL、课程和规则触发。"""

from datetime import datetime, time, timedelta

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.time import combine_local, local_today, now_utc, to_local
from app.models.ddl import Ddl
from app.models.notification import Rule
from app.models.user import User
from app.modules.academic.service import get_day_schedule
from app.modules.notification.service import create_notification, list_rules
from app.services.flags import is_enabled


async def _effective_rules(db: AsyncSession, user_id: str) -> dict[str, Rule]:
    """合并全局规则和个人覆盖；同一 trigger_type 以个人规则为准。"""
    rules = await list_rules(db, user_id)
    merged: dict[str, Rule] = {}
    for rule in rules:
        current = merged.get(rule.trigger_type)
        if current is None or (current.user_id is None and rule.user_id is not None):
            merged[rule.trigger_type] = rule
    return merged


def _rule_allows(rule: Rule | None) -> tuple[bool, dict, str, int, int, bool]:
    """返回规则是否启用及其阈值、渠道和频控参数。"""
    if rule is None or not rule.enabled:
        return False, {}, "inapp", 50, 360, False
    return (
        True,
        rule.condition or {},
        rule.channel,
        rule.priority,
        rule.cooldown_min,
        rule.quiet_override,
    )


async def scan_and_notify(db: AsyncSession, at: datetime | None = None) -> dict:
    """扫描未来 25 小时 DDL 和未来 20 分钟课程，按 5 分钟时间窗去重。"""
    current = at or now_utc()
    stats = {"ddl": 0, "exam": 0, "class": 0, "skipped": 0}
    if not await is_enabled(db, "push_enabled"):
        return stats
    users = list(await db.scalars(select(User).where(User.status == "active")))
    for user in users:
        rules = await _effective_rules(db, user.id)
        ddls = list(
            await db.scalars(
                select(Ddl).where(
                    Ddl.user_id == user.id,
                    Ddl.status == "pending",
                    Ddl.due_at.is_not(None),
                    Ddl.due_at >= current - timedelta(hours=1),
                    Ddl.due_at <= current + timedelta(days=4),
                )
            )
        )
        exam_ddl_ids = await _confirmed_exam_ddl_ids(db, user.id)
        for ddl in ddls:
            remaining_min = int((ddl.due_at - current).total_seconds() // 60)
            trigger, milestone = _ddl_trigger(ddl, remaining_min)
            if ddl.kind == "exam" and ddl.id in exam_ddl_ids:
                # 考试详情已经由 exams 表提醒，避免同一考试收到两条通知。
                continue
            if trigger is None:
                continue
            allowed, condition, channel, priority, cooldown, override = _rule_allows(
                rules.get(trigger)
            )
            if not allowed:
                stats["skipped"] += 1
                continue
            window = int(condition.get("window_minutes", 5))
            threshold = _threshold_minutes(trigger, milestone)
            if threshold is None or not threshold - window <= remaining_min <= threshold + window:
                continue
            # 硬 DDL 最后 1 小时允许穿透静音；其他情况完全遵循规则。
            quiet_override = override or (trigger == "ddl_1h" and ddl.hardness == "hard")
            due_local = to_local(ddl.due_at)
            notification, created, _ = await create_notification(
                db,
                user,
                type=trigger,
                title=_ddl_title(ddl, remaining_min),
                body=f"{ddl.title}，截止时间 {due_local.strftime('%m-%d %H:%M')}",
                dedupe_key=f"{trigger}:{milestone}:{ddl.id}",
                payload={
                    "ddl_id": str(ddl.id),
                    "course_id": str(ddl.course_id) if ddl.course_id else None,
                    "due_at": ddl.due_at.isoformat(),
                    "remaining_minutes": remaining_min,
                },
                priority=priority,
                channel=channel,
                rule_id=rules[trigger].id,
                quiet_override=quiet_override,
                cooldown_min=cooldown,
                at=current,
            )
            stats["ddl"] += int(created)

        stats["exam"] += await _scan_exam_details(db, user, rules, current)

        class_rule = rules.get("class_starting")
        allowed, condition, channel, priority, cooldown, override = _rule_allows(class_rule)
        if allowed:
            minutes_before = int(condition.get("minutes_before", 15))
            current_local_dt = to_local(current)
            local_day = current_local_dt.date()
            schedule = await get_day_schedule(db, user.id, local_day)
            current_local = current_local_dt.time().replace(tzinfo=None)
            for course in schedule.courses:
                if not course.start_time or course.status in {"cancelled", "moved", "ended"}:
                    continue
                start_dt = datetime.combine(local_day, course.start_time)
                current_dt = datetime.combine(local_day, current_local)
                minutes_to_start = int((start_dt - current_dt).total_seconds() // 60)
                if not 0 <= minutes_to_start <= minutes_before:
                    continue
                _, created, _ = await create_notification(
                    db,
                    user,
                    type="class_starting",
                    title=f"{course.course_name} 即将开始",
                    body=(
                        f"{minutes_to_start} 分钟后上课"
                        + (f"，教室 {course.room}" if course.room else "")
                    ),
                    dedupe_key=f"class:{local_day.isoformat()}:{course.occurrence_key}",
                    payload={
                        "course_id": str(course.course_id),
                        "session_id": str(course.session_id) if course.session_id else None,
                        "occurrence_key": course.occurrence_key,
                        "start_time": course.start_time.isoformat(),
                        "recording_enabled": course.recording_enabled,
                    },
                    priority=priority,
                    channel=channel,
                    rule_id=class_rule.id,
                    quiet_override=override,
                    cooldown_min=cooldown,
                    at=current,
                )
                stats["class"] += int(created)
    return stats


async def _confirmed_exam_ddl_ids(db, user_id) -> set:
    """返回已确认考试关联的 DDL ID，用于避免重复考试提醒。"""
    try:
        from app.models.exam import Exam
    except ImportError:
        return set()
    rows = await db.scalars(
        select(Exam.ddl_id).where(
            Exam.user_id == user_id,
            Exam.confirmation_status == "confirmed",
            Exam.status == "scheduled",
            Exam.ddl_id.is_not(None),
        )
    )
    return {value for value in rows if value}


async def _scan_exam_details(db, user, rules, current) -> int:
    """扫描考试安排，在 3 天和 1 天窗口各创建一次提醒。"""
    try:
        from app.models.exam import Exam
    except ImportError:
        return 0
    rule = rules.get("exam_reminder")
    allowed, _, channel, priority, cooldown, override = _rule_allows(rule)
    if not allowed:
        return 0
    exams = list(
        await db.scalars(
            select(Exam).where(
                Exam.user_id == user.id,
                Exam.confirmation_status == "confirmed",
                Exam.status == "scheduled",
                Exam.start_at >= current,
                Exam.start_at <= current + timedelta(days=4),
            )
        )
    )
    created_count = 0
    for exam in exams:
        remaining_min = int((exam.start_at - current).total_seconds() // 60)
        milestone = (
            4320 if 1440 < remaining_min <= 4320 else 1440 if 0 <= remaining_min <= 1440 else None
        )
        if milestone is None:
            continue
        _, created, _ = await create_notification(
            db,
            user,
            type="exam_reminder",
            title=f"考试提醒：{exam.title}",
            body=(
                f"{to_local(exam.start_at).strftime('%m-%d %H:%M')}"
                + (f"，地点 {exam.location}" if exam.location else "")
                + (f"，座位 {exam.seat}" if exam.seat else "")
            ),
            dedupe_key=f"exam:{milestone}:{exam.id}",
            payload={"exam_id": str(exam.id), "course_id": str(exam.course_id)},
            priority=priority,
            channel=channel,
            rule_id=rule.id,
            quiet_override=override,
            cooldown_min=cooldown,
            at=current,
        )
        created_count += int(created)
    return created_count


def _ddl_trigger(ddl: Ddl, remaining_min: int) -> tuple[str | None, int | None]:
    """按剩余时间选择档位，并返回该档位的提前量里程碑。"""
    if ddl.kind == "exam":
        if 1440 < remaining_min <= 4320:
            return "exam_reminder", 4320
        if 0 <= remaining_min <= 1440:
            return "exam_reminder", 1440
        return None, None
    if remaining_min <= 60:
        return "ddl_1h", 60
    if remaining_min <= 180:
        return "ddl_3h", 180
    if remaining_min <= 1440:
        return "ddl_24h", 1440
    return None, None


def _threshold_minutes(trigger: str, milestone: int | None) -> int | None:
    """把里程碑转换为分钟阈值；考试按 3 天/1 天，其余按对应小时数。"""
    return milestone


def _ddl_title(ddl: Ddl, remaining_min: int) -> str:
    """生成不含模型创作的确定提醒标题。"""
    if remaining_min < 0:
        return "有一项 DDL 已逾期"
    if remaining_min <= 60:
        return f"最后 {max(1, remaining_min)} 分钟：{ddl.title}"
    if remaining_min <= 180:
        return f"还有约 {max(1, remaining_min // 60)} 小时：{ddl.title}"
    return f"明天截止：{ddl.title}"


async def scan_review_and_weekly_notifications(
    db: AsyncSession, at: datetime | None = None
) -> dict:
    """扫描到期复习卡和周日复盘；只创建应用内/受频控通知，不直接推送。"""
    from sqlalchemy import func

    from app.modules.insights.weekly import build_weekly_report

    current = at or now_utc()
    stats = {"review": 0, "weekly": 0}
    try:
        from app.models.review import ReviewCard
    except ImportError:
        return stats
    users = list(await db.scalars(select(User).where(User.status == "active")))
    local_current = to_local(current)
    for user in users:
        rules = await _effective_rules(db, user.id)
        review_rule = rules.get("review_due")
        if review_rule and review_rule.enabled:
            due_count = await db.scalar(
                select(func.count(ReviewCard.id)).where(
                    ReviewCard.user_id == user.id,
                    ReviewCard.status == "confirmed",
                    ReviewCard.next_review_at <= current,
                )
            )
            if due_count:
                _, created, _ = await create_notification(
                    db,
                    user,
                    type="review_due",
                    title="今天有复习卡到期",
                    body=f"有 {due_count} 张卡片可以复习，按自己的节奏来。",
                    dedupe_key=f"review:{local_current.date().isoformat()}",
                    payload={"due_count": due_count, "route": "/review"},
                    priority=review_rule.priority,
                    channel=review_rule.channel,
                    rule_id=review_rule.id,
                    cooldown_min=review_rule.cooldown_min,
                    quiet_override=review_rule.quiet_override,
                    at=current,
                )
                stats["review"] += int(created)

        weekly_rule = rules.get("weekly_review")
        if (
            weekly_rule
            and weekly_rule.enabled
            and local_current.isoweekday() == 7
            and local_current.hour == 19
            and local_current.minute >= 30
        ):
            report = await build_weekly_report(db, user.id, local_current.date())
            has_activity = bool(
                report["ddl"]["completed"]
                or report["ddl"]["postponed"]
                or report["focus"]["sessions"]
                or report["review"]["reviews"]
                or report["questions"]["wrong_added"]
                or report["questions"]["good_added"]
            )
            if has_activity:
                iso_year, iso_week, _ = local_current.isocalendar()
                _, created, _ = await create_notification(
                    db,
                    user,
                    type="weekly_review",
                    title="本周学习复盘已生成",
                    body=report["summary"],
                    dedupe_key=f"weekly:{iso_year}-W{iso_week}",
                    payload={
                        "week_start": report["week_start"].isoformat(),
                        "route": "/me/weekly",
                    },
                    priority=weekly_rule.priority,
                    channel=weekly_rule.channel,
                    rule_id=weekly_rule.id,
                    cooldown_min=weekly_rule.cooldown_min,
                    quiet_override=weekly_rule.quiet_override,
                    at=current,
                )
                stats["weekly"] += int(created)
    return stats


async def send_morning_briefings(db: AsyncSession) -> int:
    """为当天有课程或待办的用户创建一条早间简报，每天每用户最多一条。"""
    current_day = local_today()
    count = 0
    users = list(await db.scalars(select(User).where(User.status == "active")))
    for user in users:
        # 仅早间简报尊重用户显式关闭；未设置该偏好时维持原有规则。
        if (user.preferences or {}).get("daily_briefing") is False:
            continue
        rules = await _effective_rules(db, user.id)
        rule = rules.get("morning_briefing")
        allowed, _, channel, priority, cooldown, override = _rule_allows(rule)
        if not allowed:
            continue
        schedule = await get_day_schedule(db, user.id, current_day)
        active_courses = [item for item in schedule.courses if item.status != "cancelled"]
        ddls = list(
            await db.scalars(
                select(Ddl)
                .where(
                    Ddl.user_id == user.id,
                    Ddl.status == "pending",
                    Ddl.due_at.is_not(None),
                    Ddl.due_at <= combine_local(current_day + timedelta(days=1), time.min),
                )
                .order_by(Ddl.due_at)
                .limit(3)
            )
        )
        if not active_courses and not ddls:
            continue
        parts = [f"今天 {len(active_courses)} 节课"]
        if ddls:
            parts.append(f"{len(ddls)} 项待办临近截止")
        notification, created, _ = await create_notification(
            db,
            user,
            type="morning_briefing",
            title="今日学委简报",
            body="，".join(parts),
            dedupe_key=f"morning:{current_day.isoformat()}",
            payload={"date": current_day.isoformat(), "course_count": len(active_courses)},
            priority=priority,
            channel=channel,
            rule_id=rule.id,
            quiet_override=override,
            cooldown_min=cooldown,
            at=combine_local(current_day, time(hour=7, minute=30)),
        )
        count += int(created)
    return count
