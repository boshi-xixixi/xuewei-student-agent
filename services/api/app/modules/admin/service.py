"""管理端查询与运营操作；所有写操作记录审计日志。"""

from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.errors import AppError
from app.core.security import hash_password
from app.core.time import local_today, now_utc
from app.models.analytics import AnalyticsEvent
from app.models.material import CourseMaterial
from app.models.notification import AdminAuditLog, Feedback, Notification, SystemFlag
from app.models.recording import DailyUsage, Recording
from app.models.user import DeviceToken, User
from app.modules.auth.service import revoke_all_sessions
from app.schemas.admin import AdminUserUpdate


async def list_users(
    db: AsyncSession, search: str | None, status: str | None, limit: int, offset: int
) -> tuple[list[User], int, dict]:
    """搜索邮箱/昵称并统计总数，同时批量取今日用量避免逐用户查询。"""
    stmt = select(User)
    if search:
        keyword = f"%{search.strip().lower()}%"
        stmt = stmt.where(
            (func.lower(User.email).like(keyword)) | (func.lower(User.display_name).like(keyword))
        )
    if status:
        stmt = stmt.where(User.status == status)
    total = await db.scalar(select(func.count()).select_from(stmt.subquery())) or 0
    users = list(
        await db.scalars(stmt.order_by(User.created_at.desc()).offset(offset).limit(limit))
    )
    today = local_today()
    usage_rows = await db.execute(
        select(DailyUsage).where(
            DailyUsage.usage_date == today, DailyUsage.user_id.in_([u.id for u in users])
        )
    )
    usage_map = {row[0].user_id: row[0] for row in usage_rows}
    counts = await db.execute(
        select(Recording.user_id, func.count(Recording.id))
        .where(Recording.user_id.in_([u.id for u in users]))
        .group_by(Recording.user_id)
    )
    recording_counts = dict(counts.all())
    return users, total, {"usage": usage_map, "recordings": recording_counts}


async def get_user_detail(db: AsyncSession, user_id) -> tuple[User, dict]:
    """读取单个用户及今日用量、录音、课件和待处理反馈统计。"""
    user = await db.get(User, user_id)
    if user is None:
        raise AppError("USER_NOT_FOUND", "用户不存在", 404)
    usage = await db.scalar(
        select(DailyUsage).where(
            DailyUsage.user_id == user.id, DailyUsage.usage_date == local_today()
        )
    )
    recording_count = (
        await db.scalar(select(func.count(Recording.id)).where(Recording.user_id == user.id)) or 0
    )
    material_count = (
        await db.scalar(
            select(func.count(CourseMaterial.id)).where(CourseMaterial.user_id == user.id)
        )
        or 0
    )
    open_feedback_count = (
        await db.scalar(
            select(func.count(Feedback.id)).where(
                Feedback.user_id == user.id, Feedback.status == "open"
            )
        )
        or 0
    )
    stats = {
        "usage": usage,
        "recording_count": int(recording_count),
        "material_count": int(material_count),
        "open_feedback_count": int(open_feedback_count),
    }
    return user, stats


async def reset_user_password(
    db: AsyncSession, admin: User, user_id, new_password: str, ip: str | None
) -> None:
    """重置学生密码并吊销全部会话；禁止重置自己或其他管理员。"""
    user = await db.get(User, user_id)
    if user is None:
        raise AppError("USER_NOT_FOUND", "用户不存在", 404)
    if user.id == admin.id:
        raise AppError("CANNOT_RESET_SELF", "不能重置当前管理员账号的密码", 400)
    if user.role != "student":
        raise AppError("CANNOT_RESET_ADMIN_PASSWORD", "只能重置学生账号密码", 400)
    user.password_hash = hash_password(new_password)
    # 同一事务内递增版本并撤销会话，确保旧 access/refresh 令牌全部失效。
    await revoke_all_sessions(db, user, commit=False)
    db.add(
        AdminAuditLog(
            admin_id=admin.id,
            action="user.reset_password",
            target_type="user",
            target_id=str(user.id),
            meta={"sessions_revoked": True},
            request_ip=ip,
        )
    )
    await db.commit()


async def list_audit_logs(
    db: AsyncSession,
    action: str | None,
    target_type: str | None,
    target_id: str | None,
    admin_id,
    limit: int,
    offset: int,
) -> tuple[list[AdminAuditLog], int]:
    """按操作、目标和管理员筛选审计日志，并按创建时间倒序分页。"""
    stmt = select(AdminAuditLog)
    if action:
        stmt = stmt.where(AdminAuditLog.action == action)
    if target_type:
        stmt = stmt.where(AdminAuditLog.target_type == target_type)
    if target_id:
        stmt = stmt.where(AdminAuditLog.target_id == target_id)
    if admin_id is not None:
        stmt = stmt.where(AdminAuditLog.admin_id == admin_id)
    total = await db.scalar(select(func.count()).select_from(stmt.subquery())) or 0
    items = list(
        await db.scalars(
            stmt.order_by(AdminAuditLog.created_at.desc(), AdminAuditLog.id.desc())
            .offset(offset)
            .limit(limit)
        )
    )
    return items, total


async def update_user(
    db: AsyncSession, admin: User, user_id, data: AdminUserUpdate, ip: str | None
) -> User:
    """修改账号状态或配额；停用时撤销会话和设备，恢复时保留历史数据。"""
    user = await db.get(User, user_id)
    if user is None:
        raise AppError("USER_NOT_FOUND", "用户不存在", 404)
    values = data.model_dump(exclude_unset=True)
    new_status = values.get("status")
    if user.id == admin.id and new_status in {"disabled", "deactivated"}:
        raise AppError("CANNOT_DISABLE_SELF", "不能停用当前管理员账号", 400)
    if new_status in {"disabled", "deactivated"} and user.status == "active":
        await revoke_all_sessions(db, user, commit=False)
        devices = list(await db.scalars(select(DeviceToken).where(DeviceToken.user_id == user.id)))
        for device in devices:
            device.active = False
        user.deactivated_at = now_utc()
        user.deactivation_reason = values.get("deactivation_reason") or (
            "管理员停用" if new_status == "disabled" else "用户自助停用"
        )
    if new_status == "active" and user.status != "active":
        user.deactivated_at = None
        user.deactivation_reason = None
    for field, value in values.items():
        if field == "deactivation_reason" and new_status == "active":
            continue
        setattr(user, field, value)
    db.add(
        AdminAuditLog(
            admin_id=admin.id,
            action="user.update",
            target_type="user",
            target_id=str(user.id),
            meta={"fields": sorted(values.keys())},
            request_ip=ip,
        )
    )
    await db.commit()
    await db.refresh(user)
    return user


async def usage_summary(db: AsyncSession, start_date, end_date, user_id=None):
    """按本地日期汇总转写与模型成本估算。"""
    stmt = select(
        func.coalesce(func.sum(DailyUsage.realtime_seconds), 0),
        func.coalesce(func.sum(DailyUsage.batch_seconds), 0),
        func.coalesce(func.sum(DailyUsage.llm_input_tokens), 0),
        func.coalesce(func.sum(DailyUsage.llm_output_tokens), 0),
        func.coalesce(func.sum(DailyUsage.asr_cost_estimate), 0.0),
        func.coalesce(func.sum(DailyUsage.llm_cost_estimate), 0.0),
    ).where(DailyUsage.usage_date >= start_date, DailyUsage.usage_date <= end_date)
    if user_id:
        stmt = stmt.where(DailyUsage.user_id == user_id)
    row = (await db.execute(stmt)).one()
    return {
        "realtime_seconds": int(row[0]),
        "batch_seconds": int(row[1]),
        "llm_input_tokens": int(row[2]),
        "llm_output_tokens": int(row[3]),
        "asr_cost_estimate": float(row[4]),
        "llm_cost_estimate": float(row[5]),
    }


async def overview(db: AsyncSession) -> dict:
    """计算北极星指标和异常列表；所有比率都有零分母保护。"""
    current = now_utc()
    today_start = current.replace(hour=0, minute=0, second=0, microsecond=0)
    dau = (
        await db.scalar(select(func.count(User.id)).where(User.last_active_at >= today_start)) or 0
    )
    wau = (
        await db.scalar(
            select(func.count(User.id)).where(User.last_active_at >= current - timedelta(days=7))
        )
        or 0
    )
    # 口径：近 7 天实际创建的应用内通知；厂商受理时间 sent_at 可晚于创建。
    receive = (
        await db.scalar(
            select(func.count(Notification.id)).where(
                Notification.created_at >= current - timedelta(days=7),
                Notification.status != "filtered",
            )
        )
        or 0
    )
    action = (
        await db.scalar(
            select(func.count(Notification.id)).where(
                Notification.actioned_at >= current - timedelta(days=7)
            )
        )
        or 0
    )
    feedback_open = (
        await db.scalar(select(func.count(Feedback.id)).where(Feedback.status == "open")) or 0
    )
    today_usage = (
        await db.scalar(
            select(func.coalesce(func.sum(DailyUsage.realtime_seconds), 0)).where(
                DailyUsage.usage_date == local_today()
            )
        )
        or 0
    )
    anomalies: list[dict] = []
    interrupted = (
        await db.scalar(
            select(func.count(Recording.id)).where(
                Recording.status.in_({"failed", "interrupted"}),
                Recording.created_at >= current - timedelta(days=1),
            )
        )
        or 0
    )
    if interrupted:
        anomalies.append(
            {
                "type": "recording_interrupted",
                "count": interrupted,
                "message": "近 24 小时有录音异常中断",
            }
        )
    quota_exhausted = (
        await db.scalar(
            select(func.count(User.id))
            .join(DailyUsage, DailyUsage.user_id == User.id)
            .where(
                User.status == "active",
                DailyUsage.usage_date == local_today(),
                DailyUsage.realtime_seconds + DailyUsage.batch_seconds
                >= func.coalesce(
                    User.daily_recording_minutes * 60,
                    settings.default_daily_recording_minutes * 60,
                ),
            )
        )
        or 0
    )
    return {
        "active_users_today": dau,
        "active_users_7d": wau,
        "notify_receive": receive,
        "notify_action": action,
        "adoption_rate": round(action / receive, 4) if receive else 0.0,
        "recording_minutes_today": round(int(today_usage) / 60, 1),
        "quota_exhausted_users": quota_exhausted,
        "open_feedback": feedback_open,
        "anomalies": anomalies,
    }


async def list_flags(db: AsyncSession) -> list[SystemFlag]:
    """返回全部系统开关；缺失的内置开关由初始化命令补齐。"""
    return list(await db.scalars(select(SystemFlag).order_by(SystemFlag.key)))


async def update_flag(
    db: AsyncSession, admin: User, key: str, enabled: bool, ip: str | None
) -> SystemFlag:
    """更新全局止血开关并写审计日志。"""
    flag = await db.scalar(select(SystemFlag).where(SystemFlag.key == key))
    if flag is None:
        raise AppError("FLAG_NOT_FOUND", "开关不存在", 404)
    flag.enabled = enabled
    db.add(
        AdminAuditLog(
            admin_id=admin.id,
            action="flag.update",
            target_type="system_flag",
            target_id=key,
            meta={"enabled": enabled},
            request_ip=ip,
        )
    )
    await db.commit()
    await db.refresh(flag)
    return flag


async def list_feedback(db: AsyncSession, status: str | None, limit: int, offset: int):
    """分页查看用户反馈。"""
    stmt = select(Feedback)
    if status:
        stmt = stmt.where(Feedback.status == status)
    total = await db.scalar(select(func.count()).select_from(stmt.subquery())) or 0
    items = list(
        await db.scalars(stmt.order_by(Feedback.created_at.desc()).offset(offset).limit(limit))
    )
    return items, total


async def handle_feedback(
    db: AsyncSession, admin: User, feedback_id, status: str, note: str | None
):
    """更新反馈处理状态。"""
    item = await db.get(Feedback, feedback_id)
    if item is None:
        raise AppError("FEEDBACK_NOT_FOUND", "反馈不存在", 404)
    item.status = status
    item.admin_note = note
    if status in {"resolved", "closed"}:
        item.handled_at = now_utc()
    db.add(
        AdminAuditLog(
            admin_id=admin.id,
            action="feedback.update",
            target_type="feedback",
            target_id=str(item.id),
            meta={"status": status},
        )
    )
    await db.commit()
    await db.refresh(item)
    return item


async def list_events(db: AsyncSession, event_name: str | None, user_id, limit: int, offset: int):
    """按事件名和用户查询原始事件，保留 props 供排查。"""
    stmt = select(AnalyticsEvent)
    if event_name:
        stmt = stmt.where(AnalyticsEvent.name == event_name)
    if user_id:
        stmt = stmt.where(AnalyticsEvent.user_id == user_id)
    total = await db.scalar(select(func.count()).select_from(stmt.subquery())) or 0
    items = list(
        await db.scalars(stmt.order_by(AnalyticsEvent.id.desc()).offset(offset).limit(limit))
    )
    return items, total
