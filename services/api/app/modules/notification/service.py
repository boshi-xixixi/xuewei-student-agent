"""主动路由执行与通知中心。

触发判断由规则和确定性时间计算完成，LLM 不参与“是否提醒”的决策。
"""

from datetime import datetime, time, timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import combine_local, now_utc, parse_hhmm, to_local
from app.models.notification import Feedback, Notification, Rule
from app.models.user import DeviceToken, User
from app.services.flags import is_enabled


def is_quiet_hours(user: User, at: datetime | None = None) -> bool:
    """判断是否处于夜间静音；支持跨午夜时段，例如 22:30–07:30。

    preferences.quiet_enabled 是用户的显式总开关；旧账号没有该字段时，
    沿用 quiet_start/quiet_end 与系统默认时间，保持原有行为。
    """
    if (user.preferences or {}).get("quiet_enabled") is False:
        return False
    current = to_local(at or now_utc())
    start_text = user.quiet_start or settings.default_quiet_start
    end_text = user.quiet_end or settings.default_quiet_end
    start = parse_hhmm(start_text)
    end = parse_hhmm(end_text)
    value = current.time().replace(tzinfo=None)
    if start == end:
        return False
    if start < end:
        return start <= value < end
    return value >= start or value < end


async def create_notification(
    db: AsyncSession,
    user: User,
    *,
    type: str,
    title: str,
    body: str,
    dedupe_key: str,
    payload: dict | None = None,
    priority: int = 50,
    channel: str | None = None,
    rule_id=None,
    quiet_override: bool = False,
    cooldown_min: int = 360,
    at: datetime | None = None,
) -> tuple[Notification, bool, bool]:
    """按频控创建通知；返回 (通知, 是否新建, 是否提交厂商推送)。

    低优先级、夜间静音、同类冷却和每日上限都只影响 push；
    inapp 卡片仍可沉淀到今日流，不丢失信息。
    """
    existing = await db.scalar(
        select(Notification).where(
            Notification.user_id == user.id, Notification.dedupe_key == dedupe_key
        )
    )
    if existing:
        return existing, False, existing.sent_at is not None

    current = at or now_utc()
    push_enabled = await is_enabled(db, "push_enabled")
    effective_channel = channel or ("push" if priority >= 70 else "inapp")
    send_push = effective_channel == "push" and push_enabled
    if effective_channel == "silent":
        send_push = False
        effective_channel = "inapp"
    if priority < 60:
        send_push = False
    if is_quiet_hours(user, current) and not quiet_override:
        send_push = False
    if send_push and not quiet_override and cooldown_min > 0:
        since = current - timedelta(minutes=cooldown_min)
        same_type = await db.scalar(
            select(Notification).where(
                Notification.user_id == user.id,
                Notification.type == type,
                Notification.push_planned_at >= since,
                Notification.channel == "push",
            )
        )
        if same_type:
            send_push = False
    if send_push:
        day_start = combine_local(to_local(current).date(), time.min)
        push_count = await db.scalar(
            select(func.count(Notification.id)).where(
                Notification.user_id == user.id,
                Notification.channel == "push",
                Notification.push_planned_at >= day_start,
            )
        )
        limit = (
            user.daily_push_limit
            if user.daily_push_limit is not None
            else settings.default_daily_push_limit
        )
        if (push_count or 0) >= limit:
            send_push = False

    notification = Notification(
        user_id=user.id,
        rule_id=rule_id,
        type=type,
        title=title,
        body=body,
        payload=payload or {},
        channel="push" if send_push else "inapp",
        priority=priority,
        dedupe_key=dedupe_key,
        status="created",
        push_planned_at=current if send_push else None,
    )
    db.add(notification)
    await db.flush()
    if send_push and settings.push_provider != "disabled":
        # queued 表示已准备好但尚未获厂商受理；sent_at 只在厂商成功受理后写入。
        notification.status = "queued"
        notification.push_planned_at = current
    elif send_push:
        # 未配置厂商通道时不伪造推送成功，只保留应用内通知。
        notification.channel = "inapp"
        notification.status = "created"
        send_push = False
    else:
        notification.status = "created"
    await db.commit()
    await db.refresh(notification)
    if send_push:
        from app.services.queue import enqueue_job

        await enqueue_job("send_push_task", str(notification.id))
    return notification, True, send_push


async def list_notifications(db: AsyncSession, user_id, unread_only: bool, limit: int):
    """按时间倒序返回通知中心内容。"""
    stmt = select(Notification).where(Notification.user_id == user_id)
    if unread_only:
        stmt = stmt.where(Notification.read_at.is_(None))
    return list(await db.scalars(stmt.order_by(Notification.created_at.desc()).limit(limit)))


async def mark_read(db: AsyncSession, user_id, notification_id) -> Notification:
    """标记已读，重复调用保留第一次阅读时间。"""
    notification = await get_owned_or_404(db, Notification, notification_id, user_id)
    if notification.read_at is None:
        notification.read_at = now_utc()
        await db.commit()
        await db.refresh(notification)
    return notification


async def mark_actioned(db: AsyncSession, user_id, notification_id) -> Notification:
    """记录用户从通知进入并执行了动作，是采纳率的核心分子。"""
    notification = await get_owned_or_404(db, Notification, notification_id, user_id)
    if notification.actioned_at is None:
        notification.actioned_at = now_utc()
    if notification.read_at is None:
        notification.read_at = now_utc()
    await db.commit()
    await db.refresh(notification)
    return notification


async def dismiss(db: AsyncSession, user_id, notification_id) -> Notification:
    """忽略提醒，不删除记录，便于统计。"""
    notification = await get_owned_or_404(db, Notification, notification_id, user_id)
    notification.dismissed_at = now_utc()
    await db.commit()
    await db.refresh(notification)
    return notification


async def feedback(db: AsyncSession, user_id, notification_id, value: str) -> Notification:
    """记录有用/没用反馈。"""
    notification = await get_owned_or_404(db, Notification, notification_id, user_id)
    notification.feedback = value
    await db.commit()
    await db.refresh(notification)
    return notification


async def list_rules(db: AsyncSession, user_id) -> list[Rule]:
    """返回每种触发类型最终生效的一条规则。

    全局规则首次修改时会复制成个人覆盖；若同时返回两条，设置页会出现重复开关，
    调度器虽然已按 trigger_type 合并，用户却无法直接看出哪条正在生效。
    因此这里统一在服务层合并：个人覆盖优先于同类型全局默认。
    """
    rules = list(
        await db.scalars(
            select(Rule)
            .where((Rule.user_id == user_id) | (Rule.user_id.is_(None)))
            .order_by(Rule.priority.desc(), Rule.created_at)
        )
    )
    effective: dict[str, Rule] = {}
    for rule in rules:
        current = effective.get(rule.trigger_type)
        if current is None or (current.user_id is None and rule.user_id is not None):
            effective[rule.trigger_type] = rule
    return list(effective.values())


async def update_rule(db: AsyncSession, user_id, rule_id, data) -> Rule:
    """只允许修改本人规则；全局规则通过复制为用户覆盖规则实现个性化。"""
    rule = await db.scalar(select(Rule).where(Rule.id == rule_id))
    if rule is None or (rule.user_id is not None and rule.user_id != user_id):
        raise AppError("RULE_NOT_FOUND", "规则不存在", 404)
    if rule.user_id is None:
        # 客户端可能仍持有全局规则 ID；若此前已复制过个人覆盖，直接更新那一条，
        # 避免同一 trigger_type 因反复切换而产生多条个人记录。
        existing_override = await db.scalar(
            select(Rule).where(
                Rule.user_id == user_id,
                Rule.trigger_type == rule.trigger_type,
            )
        )
        if existing_override is not None:
            rule = existing_override
        else:
            copy = Rule(
                user_id=user_id,
                name=rule.name,
                trigger_type=rule.trigger_type,
                condition=rule.condition,
                action=rule.action,
                channel=rule.channel,
                priority=rule.priority,
                cooldown_min=rule.cooldown_min,
                quiet_override=rule.quiet_override,
                enabled=rule.enabled,
            )
            db.add(copy)
            await db.flush()
            rule = copy
    for field, value in data.model_dump(exclude_unset=True).items():
        setattr(rule, field, value)
    await db.commit()
    await db.refresh(rule)
    return rule


async def register_device(db: AsyncSession, user_id, platform, token) -> None:
    """注册或更新设备令牌；同一设备换账号登录时转移推送归属，避免串号。"""
    device = await db.scalar(
        select(DeviceToken).where(
            DeviceToken.platform == platform,
            DeviceToken.token == token,
        )
    )
    if device is None:
        device = DeviceToken(user_id=user_id, platform=platform, token=token)
        db.add(device)
    device.user_id = user_id
    device.active = True
    device.last_seen_at = now_utc()
    await db.commit()


async def deactivate_device(db: AsyncSession, user_id, token: str) -> None:
    """退出登录或用户关闭推送时停用当前设备令牌；不存在也按幂等成功处理。"""
    devices = list(
        await db.scalars(
            select(DeviceToken).where(DeviceToken.user_id == user_id, DeviceToken.token == token)
        )
    )
    for device in devices:
        device.active = False
    await db.commit()


async def create_feedback(db: AsyncSession, user_id, data) -> Feedback:
    """提交用户反馈。"""
    item = Feedback(user_id=user_id, **data.model_dump())
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return item
