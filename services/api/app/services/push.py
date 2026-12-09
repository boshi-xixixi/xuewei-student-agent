"""厂商推送适配。未配置时不伪造发送成功；当前实现极光推送 REST API。"""

import httpx

from app.core.config import settings


async def send_notification_push(notification, devices) -> dict:
    """按设备平台发送通知，返回 queued/sent/failed 与脱敏错误。

    极光配置缺失时返回 skipped，通知保留在应用内；不把 skipped 写成送达。
    """
    if settings.push_provider == "disabled":
        return {"status": "skipped", "error": None}
    if settings.push_provider != "jpush":
        return {"status": "failed", "error": f"不支持的推送通道：{settings.push_provider}"}
    if not settings.jpush_app_key or not settings.jpush_master_secret:
        return {"status": "failed", "error": "极光推送密钥未配置"}
    tokens = [item.token for item in devices if item.platform in {"ios", "android"}]
    if not tokens:
        return {"status": "skipped", "error": "没有有效设备令牌"}
    payload = {
        "platform": ["ios", "android"],
        "audience": {"registration_id": tokens[:1000]},
        "notification": {
            "alert": notification.body,
            "extras": {"notification_id": str(notification.id), **(notification.payload or {})},
            "ios": {
                "alert": {"title": notification.title, "body": notification.body},
                "sound": "default",
                "badge": "+1",
                "extras": {
                    "notification_id": str(notification.id),
                    **(notification.payload or {}),
                },
            },
            "android": {
                "alert": notification.body,
                "title": notification.title,
                "style": 0,
                "extras": {
                    "notification_id": str(notification.id),
                    **(notification.payload or {}),
                },
            },
        },
        "options": {
            "time_to_live": 86400,
            # 测试包可用 JPUSH_APNS_PRODUCTION=false 指向开发 APNs；未配置时跟随环境。
            "apns_production": (
                settings.jpush_apns_production
                if settings.jpush_apns_production is not None
                else settings.is_production
            ),
        },
    }
    try:
        async with httpx.AsyncClient(timeout=10) as client:
            response = await client.post(
                "https://api.jpush.cn/v3/push",
                auth=(settings.jpush_app_key, settings.jpush_master_secret),
                json=payload,
            )
            response.raise_for_status()
            data = response.json()
    except httpx.HTTPStatusError as exc:
        # 记录错误码但不回显可能包含敏感信息的完整响应。
        return {"status": "failed", "error": f"JPush HTTP {exc.response.status_code}"}
    except (httpx.HTTPError, ValueError) as exc:
        return {"status": "failed", "error": f"JPush 响应异常：{type(exc).__name__}"}
    # msg_id 只代表厂商已受理；设备送达仍需回执，因此状态为 sent 而非 delivered。
    return {"status": "sent", "error": None, "provider_message_id": str(data.get("msg_id") or "")}
