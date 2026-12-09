"""火山方舟文本模型客户端：只负责调用与 JSON 提取，不包含业务规则。"""

import json
import re
from typing import Any

import httpx

from app.core.config import settings
from app.core.errors import AppError


async def chat_json(
    system_prompt: str, user_prompt: str, *, user_id=None, db=None
) -> dict[str, Any]:
    """调用 OpenAI 兼容的 chat/completions 并要求 JSON 对象输出。

    未配置 Key 时抛出明确错误；调用失败不伪造模型结果。
    """
    if not settings.ai_configured:
        raise AppError("AI_NOT_CONFIGURED", "AI 服务尚未配置，请手动填写或联系管理员", 503)
    url = f"{settings.ark_base_url.rstrip('/')}/chat/completions"
    headers = {
        "Authorization": f"Bearer {settings.ark_api_key}",
        "Content-Type": "application/json",
    }
    payload = {
        "model": settings.ark_llm_model,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt},
        ],
        "temperature": 0.1,
        "response_format": {"type": "json_object"},
        # 结构化提取与校园问答不需要长推理，关闭后可把首屏等待从数十秒降到数秒。
        "thinking": {"type": "disabled"},
    }
    try:
        async with httpx.AsyncClient(timeout=settings.ark_timeout_seconds) as client:
            response = await client.post(url, headers=headers, json=payload)
            response.raise_for_status()
    except httpx.HTTPStatusError as exc:
        raise AppError(
            "AI_UPSTREAM_ERROR",
            f"AI 服务返回错误（HTTP {exc.response.status_code}）",
            502,
        ) from exc
    except httpx.HTTPError as exc:
        raise AppError("AI_UNAVAILABLE", "AI 服务暂时不可用，请稍后重试或手动填写", 503) from exc
    data = response.json()
    usage = data.get("usage") if isinstance(data.get("usage"), dict) else {}
    if db is not None and user_id is not None:
        from app.modules.ai.usage import record_llm_usage

        await record_llm_usage(
            db,
            user_id,
            usage.get("prompt_tokens"),
            usage.get("completion_tokens"),
            independent_commit=settings.app_env in {"production", "staging"},
        )
    content = data.get("choices", [{}])[0].get("message", {}).get("content", "")
    return parse_json_object(content)


def parse_json_object(content: str) -> dict[str, Any]:
    """解析模型返回的 JSON，兼容代码块；解析失败抛出可追踪的业务错误。"""
    text = content.strip()
    fenced = re.search(r"```(?:json)?\s*(\{.*\})\s*```", text, re.DOTALL)
    if fenced:
        text = fenced.group(1)
    try:
        value = json.loads(text)
    except json.JSONDecodeError as exc:
        raise AppError("AI_INVALID_JSON", "AI 返回格式无法解析，请手动修正", 502) from exc
    if not isinstance(value, dict):
        raise AppError("AI_INVALID_JSON", "AI 返回结构不正确，请手动修正", 502)
    return value
