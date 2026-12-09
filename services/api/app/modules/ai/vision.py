"""图片理解客户端：用于课表/通知 OCR，输出仍需用户确认。"""

import base64
import mimetypes

import httpx

from app.core.config import settings
from app.core.errors import AppError


async def recognize_image_json(
    image_bytes: bytes, content_type: str, system_prompt: str, user_prompt: str
) -> dict:
    """调用支持视觉输入的 OpenAI 兼容模型并要求 JSON；不臆造看不清的字段。"""
    if not settings.ai_configured:
        raise AppError("AI_NOT_CONFIGURED", "图片识别尚未配置，请手动录入", 503)
    if not image_bytes:
        raise AppError("IMAGE_EMPTY", "图片内容为空", 400)
    mime = content_type if content_type.startswith("image/") else mimetypes.guess_type("x.png")[0]
    data_url = f"data:{mime};base64,{base64.b64encode(image_bytes).decode('ascii')}"
    payload = {
        "model": settings.ark_vision_model,
        "messages": [
            {"role": "system", "content": system_prompt},
            {
                "role": "user",
                "content": [
                    {"type": "text", "text": user_prompt},
                    {"type": "image_url", "image_url": {"url": data_url}},
                ],
            },
        ],
        "temperature": 0.1,
        "response_format": {"type": "json_object"},
    }
    try:
        async with httpx.AsyncClient(timeout=settings.ark_timeout_seconds) as client:
            response = await client.post(
                f"{settings.ark_base_url.rstrip('/')}/chat/completions",
                headers={"Authorization": f"Bearer {settings.ark_api_key}"},
                json=payload,
            )
            response.raise_for_status()
    except httpx.HTTPStatusError as exc:
        raise AppError(
            "VISION_UPSTREAM_ERROR", f"图片识别失败（HTTP {exc.response.status_code}）", 502
        ) from exc
    except httpx.HTTPError as exc:
        raise AppError("VISION_UNAVAILABLE", "图片识别服务暂不可用，请手动录入", 503) from exc
    content = response.json().get("choices", [{}])[0].get("message", {}).get("content", "")
    from app.modules.ai.client import parse_json_object

    return parse_json_object(content)
