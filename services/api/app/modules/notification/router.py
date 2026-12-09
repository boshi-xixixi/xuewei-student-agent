"""通知中心与提醒规则路由。"""

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Query

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.core.time import now_utc
from app.modules.notification import service
from app.schemas.notification import (
    DeviceTokenRequest,
    FeedbackCreate,
    FeedbackOut,
    NotificationFeedback,
    NotificationOut,
    NotificationReadBatchRequest,
    RuleOut,
    RuleUpdate,
)

router = APIRouter(tags=["通知与规则"])


@router.get("/notifications", response_model=list[NotificationOut], summary="通知列表")
async def list_notifications(
    user: CurrentUser,
    unread_only: bool = False,
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
    db=Depends(get_db),
):
    """返回提醒与系统通知；今日页高亮只取 priority>=60 的前三条。"""
    return await service.list_notifications(db, user.id, unread_only, limit)


@router.post("/notifications/read-batch", summary="批量或全部标记已读")
async def read_notifications_batch(
    data: NotificationReadBatchRequest, user: CurrentUser, db=Depends(get_db)
):
    """只更新本人未读通知；重复调用返回 updated_count=0。"""
    from sqlalchemy import update

    from app.models.notification import Notification
    from app.schemas.notification import NotificationReadBatchResult

    if not data.all and not data.ids:
        raise AppError("NOTIFICATION_IDS_REQUIRED", "请提供通知 ID 或设置 all=true", 422)
    conditions = [Notification.user_id == user.id, Notification.read_at.is_(None)]
    if not data.all:
        if len(data.ids) > 200:
            raise AppError("NOTIFICATION_BATCH_TOO_LARGE", "单次最多操作 200 条", 422)
        conditions.append(Notification.id.in_(data.ids))
    result = await db.execute(update(Notification).where(*conditions).values(read_at=now_utc()))
    await db.commit()
    return NotificationReadBatchResult(updated_count=result.rowcount or 0)


@router.post(
    "/notifications/{notification_id}/read", response_model=NotificationOut, summary="标记已读"
)
async def read_notification(notification_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """记录首次阅读时间。"""
    return await service.mark_read(db, user.id, notification_id)


@router.post(
    "/notifications/{notification_id}/action",
    response_model=NotificationOut,
    summary="记录已采纳/已执行",
)
async def action_notification(notification_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """从提醒进入对应事项并完成动作时调用，是采纳率分子的关键事件。"""
    return await service.mark_actioned(db, user.id, notification_id)


@router.post(
    "/notifications/{notification_id}/dismiss", response_model=NotificationOut, summary="忽略提醒"
)
async def dismiss_notification(notification_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """忽略但保留记录，用于统计低价值提醒。"""
    return await service.dismiss(db, user.id, notification_id)


@router.post(
    "/notifications/{notification_id}/feedback",
    response_model=NotificationOut,
    summary="提醒有用/没用",
)
async def notification_feedback(
    notification_id: uuid.UUID,
    data: NotificationFeedback,
    user: CurrentUser,
    db=Depends(get_db),
):
    """提交对某条提醒的反馈。"""
    return await service.feedback(db, user.id, notification_id, data.feedback)


@router.get("/rules", response_model=list[RuleOut], summary="我的提醒规则")
async def list_rules(user: CurrentUser, db=Depends(get_db)):
    """返回全局规则和个人覆盖规则。"""
    return await service.list_rules(db, user.id)


@router.patch("/rules/{rule_id}", response_model=RuleOut, summary="调整提醒规则")
async def update_rule(rule_id: uuid.UUID, data: RuleUpdate, user: CurrentUser, db=Depends(get_db)):
    """修改全局规则时会复制一份个人覆盖，不影响其他用户。"""
    return await service.update_rule(db, user.id, rule_id, data)


@router.post("/devices", status_code=204, summary="注册推送设备")
async def register_device(data: DeviceTokenRequest, user: CurrentUser, db=Depends(get_db)):
    """登录后或设备令牌变化时调用；未配置推送服务时仍保存令牌。"""
    await service.register_device(db, user.id, data.platform, data.token)


@router.delete("/devices/{token}", status_code=204, summary="停用当前推送设备")
async def unregister_device(token: str, user: CurrentUser, db=Depends(get_db)):
    """退出登录时调用；路径参数需对 token 做 URL 编码。"""
    await service.deactivate_device(db, user.id, token)


@router.post("/feedback", response_model=FeedbackOut, status_code=201, summary="提交产品反馈")
async def submit_feedback(data: FeedbackCreate, user: CurrentUser, db=Depends(get_db)):
    """提交使用问题或建议。"""
    return await service.create_feedback(db, user.id, data)
