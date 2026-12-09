"""Web Push 订阅管理与 VAPID 发送适配。"""

import asyncio
import ipaddress
import json
import socket
from urllib.parse import urlsplit

import requests
from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from requests.exceptions import RequestException
from sqlalchemy import delete, select

from app.core.config import settings
from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.models.account import WebPushSubscription

router = APIRouter(prefix="/push/web", tags=["Web Push"])


class WebPushKeys(BaseModel):
    """浏览器 PushSubscription 的公钥与认证密钥。"""

    p256dh: str = Field(min_length=20, max_length=500)
    auth: str = Field(min_length=8, max_length=500)


class WebPushSubscribeRequest(BaseModel):
    """订阅信息由浏览器 PushManager 生成，endpoint 必须为 HTTPS。"""

    endpoint: str = Field(min_length=20, max_length=2000)
    keys: WebPushKeys
    user_agent: str | None = Field(default=None, max_length=300)


class WebPushPublicKey(BaseModel):
    """供前端 applicationServerKey 使用的 VAPID 公钥。"""

    public_key: str
    configured: bool


@router.get("/vapid-key", response_model=WebPushPublicKey, summary="获取 Web Push VAPID 公钥")
async def vapid_key():
    """公钥可公开；未配置时 configured=false，前端不应盲目订阅。"""
    return WebPushPublicKey(
        public_key=settings.webpush_vapid_public_key,
        configured=bool(settings.webpush_vapid_public_key and settings.webpush_vapid_private_key),
    )


@router.post("/subscribe", status_code=204, summary="注册或更新浏览器推送订阅")
async def subscribe(data: WebPushSubscribeRequest, user: CurrentUser, db=Depends(get_db)) -> None:
    """同一 endpoint 重复订阅更新密钥和归属；不允许 HTTP endpoint。"""
    await validate_push_endpoint(data.endpoint)
    subscription = await db.scalar(
        select(WebPushSubscription).where(WebPushSubscription.endpoint == data.endpoint)
    )
    if subscription is None:
        subscription = WebPushSubscription(
            user_id=user.id,
            endpoint=data.endpoint,
            p256dh=data.keys.p256dh,
            auth=data.keys.auth,
        )
        db.add(subscription)
    elif subscription.user_id != user.id:
        # endpoint 是浏览器实例标识；重新登录到另一账号时转移，避免继续推给旧账号。
        subscription.user_id = user.id
    subscription.p256dh = data.keys.p256dh
    subscription.auth = data.keys.auth
    subscription.user_agent = data.user_agent
    await db.commit()


@router.post("/unsubscribe", status_code=204, summary="停用浏览器推送订阅")
async def unsubscribe(data: WebPushSubscribeRequest, user: CurrentUser, db=Depends(get_db)) -> None:
    """只删除本人 endpoint；不存在时按幂等成功处理。"""
    await db.execute(
        delete(WebPushSubscription).where(
            WebPushSubscription.user_id == user.id,
            WebPushSubscription.endpoint == data.endpoint,
        )
    )
    await db.commit()


def _is_public_ip(address: str) -> bool:
    """判断解析后的地址是否为公网单播地址，拒绝内网和特殊用途网段。"""
    try:
        ip = ipaddress.ip_address(address)
    except ValueError:
        return False
    return ip.is_global and not (
        ip.is_private
        or ip.is_loopback
        or ip.is_link_local
        or ip.is_multicast
        or ip.is_reserved
        or ip.is_unspecified
    )


async def validate_push_endpoint(endpoint: str) -> None:
    """校验 HTTPS 与公网解析结果，避免用户把推送服务指向内网地址。"""
    try:
        parsed = urlsplit(endpoint)
        hostname = parsed.hostname
        port = parsed.port or 443
    except ValueError as exc:
        raise AppError("WEBPUSH_ENDPOINT_INVALID", "推送地址格式不正确", 400) from exc
    if (
        parsed.scheme != "https"
        or not hostname
        or parsed.username
        or parsed.password
        or port != 443
    ):
        raise AppError(
            "WEBPUSH_ENDPOINT_INVALID",
            "Web Push endpoint 必须是 443 端口的 HTTPS 公网地址，且不能包含用户信息",
            400,
        )
    try:
        infos = await asyncio.to_thread(socket.getaddrinfo, hostname, port, type=socket.SOCK_STREAM)
    except OSError as exc:
        raise AppError("WEBPUSH_ENDPOINT_INVALID", "推送地址域名无法解析", 400) from exc
    addresses = {info[4][0] for info in infos}
    # 只要任一解析结果是内网/特殊地址就拒绝，避免混合解析时连接到内网。
    if not addresses or not all(_is_public_ip(address) for address in addresses):
        raise AppError("WEBPUSH_ENDPOINT_INVALID", "推送地址不能指向内网或保留网段", 400)


async def send_web_push(db, notification, subscriptions) -> dict:
    """向浏览器订阅发送 JSON；未配置 VAPID 时明确 skipped/failed，不伪造送达。"""
    if not subscriptions:
        return {"status": "skipped", "error": "没有有效 Web 订阅"}
    if not settings.webpush_vapid_private_key or not settings.webpush_vapid_public_key:
        return {"status": "failed", "error": "Web Push VAPID 未配置"}
    try:
        from pywebpush import WebPushException, webpush
    except ImportError:
        return {"status": "failed", "error": "Web Push 依赖未安装"}

    payload = json.dumps(
        {
            "title": notification.title,
            "body": notification.body,
            "data": {
                "notification_id": str(notification.id),
                **(notification.payload or {}),
            },
        },
        ensure_ascii=False,
    )
    sent = 0
    failures = 0
    # requests 默认跟随重定向；推送端点不可信，必须禁止跳到内网或非 HTTPS 地址。
    with requests.Session() as requests_session:
        requests_session.max_redirects = 0
        for item in subscriptions:
            try:
                # 订阅后 DNS 可能变化，发送前再校验一次，降低 DNS 重绑定窗口。
                await validate_push_endpoint(item.endpoint)
                webpush(
                    subscription_info={
                        "endpoint": item.endpoint,
                        "keys": {"p256dh": item.p256dh, "auth": item.auth},
                    },
                    data=payload,
                    vapid_private_key=settings.webpush_vapid_private_key,
                    vapid_claims={"sub": settings.webpush_vapid_subject},
                    timeout=10,
                    requests_session=requests_session,
                )
                sent += 1
            except WebPushException as exc:
                # 不把上游响应正文写入通知错误，避免推送服务返回的敏感信息进入日志。
                status_code = getattr(getattr(exc, "response", None), "status_code", None)
                if status_code in {404, 410}:
                    await db.execute(
                        delete(WebPushSubscription).where(
                            WebPushSubscription.endpoint == item.endpoint
                        )
                    )
                failures += 1
            except (AppError, RequestException):
                # 端点复验失败或网络异常只影响该订阅，不中断其他设备的推送。
                failures += 1
    await db.commit()
    if sent:
        return {"status": "sent", "error": f"failed={failures}" if failures else None}
    return {"status": "failed", "error": f"Web Push 全部失败（{failures}）"}
