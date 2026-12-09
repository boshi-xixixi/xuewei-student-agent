"""管理端 API：统一 /api/admin 前缀和 admin 权限。"""

import uuid
from datetime import date, timedelta

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import func, select

from app.core.database import get_db
from app.core.deps import AdminUser, PageParams
from app.core.responses import Page, PageMeta
from app.core.time import local_today
from app.modules.admin import service
from app.modules.auth.service import create_user as create_user_account
from app.schemas.admin import (
    AdminAuditLogOut,
    AdminEventOut,
    AdminUserDetail,
    AdminUserListItem,
    AdminUserUpdate,
    ErrorLogOut,
    ErrorSummaryOut,
    ExperimentAdminOut,
    ExperimentAdminUpdate,
    ExperimentStatsOut,
    FeedbackAdminUpdate,
    FlagOut,
    FlagUpdate,
    MaintenanceOut,
    MaintenanceUpdate,
    OverviewMetrics,
    ResetUserPasswordRequest,
    ResetUserPasswordResult,
    UsageSummary,
)
from app.schemas.auth import AdminCreateUserRequest, UserOut
from app.schemas.notification import FeedbackOut

router = APIRouter(tags=["管理端"])


def _client_ip(request: Request) -> str | None:
    """只取直连来源；部署在 Caddy 后应由可信代理配置 X-Forwarded-For。"""
    return request.client.host if request.client else None


@router.get("/overview", response_model=OverviewMetrics, summary="运营概览")
async def overview(admin: AdminUser, db=Depends(get_db)):
    """第一屏优先返回近 7 日主动建议采纳率与异常。"""
    return await service.overview(db)


@router.get("/users", response_model=Page[AdminUserListItem], summary="用户列表")
async def list_users(
    admin: AdminUser,
    page: PageParams,
    search: str | None = None,
    status: str | None = None,
    db=Depends(get_db),
):
    """按邮箱/昵称搜索，附今日转写秒数和累计录音数。"""
    users, total, extra = await service.list_users(db, search, status, page.page_size, page.offset)
    items = []
    for user in users:
        usage = extra["usage"].get(user.id)
        items.append(
            AdminUserListItem(
                **UserOut.model_validate(user).model_dump(),
                today_realtime_seconds=usage.realtime_seconds if usage else 0,
                today_batch_seconds=usage.batch_seconds if usage else 0,
                recording_count=extra["recordings"].get(user.id, 0),
            )
        )
    return Page(items=items, meta=PageMeta(page=page.page, page_size=page.page_size, total=total))


@router.post("/users", response_model=UserOut, status_code=201, summary="管理员发号")
async def create_user(data: AdminCreateUserRequest, admin: AdminUser, db=Depends(get_db)):
    """邀请制下发号，不受自助注册开关限制；初始密码应通过安全渠道交给用户。"""
    from app.schemas.auth import RegisterRequest

    register = RegisterRequest(
        email=data.email, password=data.password, display_name=data.display_name
    )
    user = await create_user_account(db, register, role=data.role)
    if data.daily_recording_minutes is not None or data.daily_push_limit is not None:
        user.daily_recording_minutes = data.daily_recording_minutes
        user.daily_push_limit = data.daily_push_limit
        await db.commit()
        await db.refresh(user)
    return user


@router.get("/users/{user_id}", response_model=AdminUserDetail, summary="用户详情")
async def get_user(user_id: uuid.UUID, admin: AdminUser, db=Depends(get_db)):
    """返回用户资料、今日用量、录音、课件和待处理反馈数量。"""
    user, stats = await service.get_user_detail(db, user_id)
    usage = stats["usage"]
    return AdminUserDetail(
        **UserOut.model_validate(user).model_dump(),
        today_realtime_seconds=usage.realtime_seconds if usage else 0,
        today_batch_seconds=usage.batch_seconds if usage else 0,
        recording_count=stats["recording_count"],
        material_count=stats["material_count"],
        open_feedback_count=stats["open_feedback_count"],
    )


@router.post(
    "/users/{user_id}/reset-password",
    response_model=ResetUserPasswordResult,
    summary="重置学生密码",
)
async def reset_user_password(
    user_id: uuid.UUID,
    data: ResetUserPasswordRequest,
    request: Request,
    admin: AdminUser,
    db=Depends(get_db),
):
    """仅允许重置学生；成功后旧令牌全部失效，审计日志不记录密码或哈希。"""
    await service.reset_user_password(db, admin, user_id, data.new_password, _client_ip(request))
    return ResetUserPasswordResult()


@router.get("/audit-logs", response_model=Page[AdminAuditLogOut], summary="管理员审计日志")
async def list_audit_logs(
    admin: AdminUser,
    page: PageParams,
    action: str | None = None,
    target_type: str | None = None,
    target_id: str | None = None,
    admin_id: uuid.UUID | None = None,
    db=Depends(get_db),
):
    """按操作类型、目标和管理员筛选，结果按创建时间倒序分页。"""
    items, total = await service.list_audit_logs(
        db,
        action,
        target_type,
        target_id,
        admin_id,
        page.page_size,
        page.offset,
    )
    return Page(
        items=[AdminAuditLogOut.model_validate(item) for item in items],
        meta=PageMeta(page=page.page, page_size=page.page_size, total=total),
    )


@router.patch("/users/{user_id}", response_model=UserOut, summary="禁用/调整配额")
async def update_user(
    user_id: uuid.UUID,
    data: AdminUserUpdate,
    request: Request,
    admin: AdminUser,
    db=Depends(get_db),
):
    """禁用会立即失效现有登录；所有变更记录管理员审计日志。"""
    return await service.update_user(db, admin, user_id, data, _client_ip(request))


@router.get("/usage", response_model=UsageSummary, summary="用量与成本汇总")
async def usage(
    admin: AdminUser,
    start_date: date | None = None,
    end_date: date | None = None,
    user_id: uuid.UUID | None = None,
    db=Depends(get_db),
):
    """默认统计最近 7 个本地日期；成本仅为配置单价后的估算，最终以账单为准。"""
    end = end_date or local_today()
    start = start_date or (end - timedelta(days=6))
    if start > end:
        from app.core.errors import AppError

        raise AppError("INVALID_DATE_RANGE", "start_date 不能晚于 end_date")
    result = await service.usage_summary(db, start, end, user_id)
    return UsageSummary(start_date=start, end_date=end, **result)


@router.get("/file-jobs/stats", summary="文件任务失败统计（不含用户正文）")
async def file_job_stats(admin: AdminUser, db=Depends(get_db)):
    """按操作、状态和错误码聚合计数，不返回文件名、题干、OCR 文本或对象键。"""
    from sqlalchemy import func

    from app.models.file_tool import FileJob

    rows = await db.execute(
        select(FileJob.operation, FileJob.status, FileJob.error_code, func.count(FileJob.id))
        .group_by(FileJob.operation, FileJob.status, FileJob.error_code)
        .order_by(FileJob.operation, FileJob.status)
    )
    return {
        "items": [
            {"operation": operation, "status": status, "error_code": code, "count": count}
            for operation, status, code, count in rows.all()
        ]
    }


@router.get("/flags", response_model=list[FlagOut], summary="全局开关列表")
async def list_flags(admin: AdminUser, db=Depends(get_db)):
    """录音、实时转写、主动推送、纪要生成、注册等止血开关。"""
    return await service.list_flags(db)


@router.patch("/flags/{key}", response_model=FlagOut, summary="修改全局开关")
async def update_flag(
    key: str,
    data: FlagUpdate,
    request: Request,
    admin: AdminUser,
    db=Depends(get_db),
):
    """立即生效；用于 ASR 故障、成本异常或停止新注册。"""
    return await service.update_flag(db, admin, key, data.enabled, _client_ip(request))


@router.get("/maintenance", response_model=MaintenanceOut, summary="读取维护模式")
async def get_maintenance_status(admin: AdminUser, db=Depends(get_db)):
    """返回维护开关与公告，供管理端无需从全部开关中查找。"""
    from app.models.notification import SystemFlag
    from app.modules.ops.service import DEFAULT_MAINTENANCE_MESSAGE, get_maintenance

    enabled, message = await get_maintenance(db)
    flag = await db.scalar(select(SystemFlag).where(SystemFlag.key == "maintenance_enabled"))
    return {
        "enabled": enabled,
        "message": message or DEFAULT_MAINTENANCE_MESSAGE,
        "updated_at": flag.updated_at if flag else None,
    }


@router.put("/maintenance", response_model=MaintenanceOut, summary="更新维护模式")
async def update_maintenance(
    data: MaintenanceUpdate,
    request: Request,
    admin: AdminUser,
    db=Depends(get_db),
):
    """开启后立即拦截学生业务 API；管理员接口和健康检查保持可用。"""
    from app.models.notification import AdminAuditLog, SystemFlag
    from app.modules.ops.service import MAINTENANCE_KEY

    flag = await db.scalar(select(SystemFlag).where(SystemFlag.key == MAINTENANCE_KEY))
    if flag is None:
        flag = SystemFlag(
            key=MAINTENANCE_KEY,
            description="维护模式：开启后普通学生业务 API 返回 503，管理员与健康检查不受影响",
        )
        db.add(flag)
    flag.enabled = data.enabled
    flag.message = data.message
    flag.updated_by = admin.id
    db.add(
        AdminAuditLog(
            admin_id=admin.id,
            action="maintenance.update",
            target_type="system_flag",
            target_id=MAINTENANCE_KEY,
            meta={"enabled": data.enabled, "message": data.message},
            request_ip=_client_ip(request),
        )
    )
    await db.commit()
    await db.refresh(flag)
    from app.modules.ops.service import invalidate_maintenance_cache

    invalidate_maintenance_cache()
    return {"enabled": flag.enabled, "message": flag.message, "updated_at": flag.updated_at}


@router.get("/errors/summary", response_model=ErrorSummaryOut, summary="错误看板汇总")
async def error_summary(
    admin: AdminUser,
    days: int = Query(default=7, ge=1, le=30),
    db=Depends(get_db),
):
    """返回近 1/7/30 天错误趋势、状态码和高频路径。"""
    from app.modules.ops.service import error_summary as build_summary

    window = days if days in {1, 7, 30} else 7
    return await build_summary(db, window)


@router.get("/errors", response_model=Page[ErrorLogOut], summary="错误日志列表")
async def list_errors(
    admin: AdminUser,
    page: PageParams,
    days: int = Query(default=7, ge=1, le=30),
    source: str | None = None,
    status_code: int | None = None,
    path: str | None = None,
    db=Depends(get_db),
):
    """按来源、状态码和路径筛选错误；不返回请求体、查询串或用户正文。"""
    from datetime import timedelta

    from app.core.time import now_utc
    from app.models.ops import ErrorLog

    window = days if days in {1, 7, 30} else 7
    conditions = [ErrorLog.created_at >= now_utc() - timedelta(days=window)]
    if source in {"server", "client"}:
        conditions.append(ErrorLog.source == source)
    if status_code is not None:
        conditions.append(ErrorLog.status_code == status_code)
    if path:
        conditions.append(ErrorLog.path == path[:300])
    total = await db.scalar(select(func.count(ErrorLog.id)).where(*conditions))
    items = list(
        await db.scalars(
            select(ErrorLog)
            .where(*conditions)
            .order_by(ErrorLog.created_at.desc())
            .offset(page.offset)
            .limit(page.page_size)
        )
    )
    return Page(
        items=[ErrorLogOut.model_validate(item) for item in items],
        meta=PageMeta(page=page.page, page_size=page.page_size, total=total or 0),
    )


@router.get("/feedback", response_model=Page[FeedbackOut], summary="反馈列表")
async def list_feedback(
    admin: AdminUser,
    page: PageParams,
    status: str | None = "open",
    db=Depends(get_db),
):
    """默认只看未处理反馈，status=all 时返回全部。"""
    items, total = await service.list_feedback(
        db, None if status == "all" else status, page.page_size, page.offset
    )
    return Page(items=items, meta=PageMeta(page=page.page, page_size=page.page_size, total=total))


@router.patch("/feedback/{feedback_id}", response_model=FeedbackOut, summary="处理反馈")
async def handle_feedback(
    feedback_id: uuid.UUID,
    data: FeedbackAdminUpdate,
    admin: AdminUser,
    db=Depends(get_db),
):
    """更新处理状态和管理员备注。"""
    return await service.handle_feedback(db, admin, feedback_id, data.status, data.admin_note)


def _experiment_out(experiment) -> dict:
    """把逗号分隔的变体列表转换为管理端契约。"""
    return {
        "key": experiment.key,
        "name": experiment.name,
        "description": experiment.description,
        "enabled": experiment.enabled,
        "traffic_percent": experiment.traffic_percent,
        "variants": [item for item in experiment.variants.split(",") if item],
        "updated_at": experiment.updated_at,
    }


@router.get("/experiments", response_model=list[ExperimentAdminOut], summary="实验列表")
async def list_experiments(admin: AdminUser, db=Depends(get_db)):
    """返回内置实验及当前流量配置。"""
    from app.modules.experiment import service as experiment_service

    experiments = await experiment_service.list_experiments(db)
    return [_experiment_out(item) for item in experiments]


@router.patch(
    "/experiments/{experiment_key}", response_model=ExperimentAdminOut, summary="更新实验"
)
async def update_experiment(
    experiment_key: str,
    data: ExperimentAdminUpdate,
    request: Request,
    admin: AdminUser,
    db=Depends(get_db),
):
    """启停实验或调整流量，并记录管理员审计日志。"""
    from app.models.notification import AdminAuditLog
    from app.modules.experiment import service as experiment_service

    experiment = await experiment_service.update_experiment(
        db, data.enabled, data.traffic_percent, experiment_key
    )
    experiment.updated_by = admin.id
    db.add(
        AdminAuditLog(
            admin_id=admin.id,
            action="experiment.update",
            target_type="experiment",
            target_id=experiment.key,
            meta={"enabled": experiment.enabled, "traffic_percent": experiment.traffic_percent},
            request_ip=_client_ip(request),
        )
    )
    await db.commit()
    return _experiment_out(experiment)


@router.get(
    "/experiments/{experiment_key}/stats",
    response_model=ExperimentStatsOut,
    summary="实验指标",
)
async def experiment_stats(
    experiment_key: str,
    admin: AdminUser,
    days: int = 7,
    db=Depends(get_db),
):
    """查询近 1/7/30 天真实曝光与转化；手动预览不计入自动实验。"""
    from app.modules.experiment import service as experiment_service

    window = days if days in {1, 7, 30} else 7
    totals = await experiment_service.experiment_stats(db, window, experiment_key)
    return {
        "key": experiment_key,
        "window_days": window,
        "conversions": experiment_service.CONVERSION_EVENTS,
        "totals": totals,
        "note": "仅统计自动分组用户；转化率=近 N 日转化用户/曝光用户，不代表统计显著或长期留存。",
    }


@router.get("/events", response_model=Page[AdminEventOut], summary="事件浏览器")
async def list_events(
    admin: AdminUser,
    page: PageParams,
    name: str | None = None,
    user_id: uuid.UUID | None = None,
    db=Depends(get_db),
):
    """按事件名和用户检索原始埋点。"""
    items, total = await service.list_events(db, name, user_id, page.page_size, page.offset)
    return Page(items=items, meta=PageMeta(page=page.page, page_size=page.page_size, total=total))
