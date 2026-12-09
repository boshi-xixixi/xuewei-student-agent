"""Embedding 供应商适配；未配置或响应异常时明确失败，不生成随机向量。"""

import asyncio

import httpx

from app.core.config import settings
from app.core.errors import AppError


async def embed_texts(texts: list[str], user_id=None, db=None) -> list[list[float]]:
    """逐条调用多模态向量接口，保持输入顺序并限制并发。

    当前 Agent Plan 实测一次只返回一个 data.embedding；不能假定批量 input 会返回数组。
    """
    if not texts:
        return []
    if not settings.ark_api_key or not settings.ark_embedding_model:
        raise AppError("EMBEDDING_NOT_CONFIGURED", "向量模型尚未配置，暂时无法建立课件索引", 503)
    semaphore = asyncio.Semaphore(3)

    async def one(text: str) -> tuple[list[float], int]:
        """在并发闸内生成单条文本向量及 token 数。"""
        async with semaphore:
            return await _embed_one(text)

    results = await asyncio.gather(*(one(text) for text in texts))
    if db is not None and user_id is not None:
        from app.modules.ai.usage import record_embedding_usage

        # 所有请求结束后在同一个 AsyncSession 中串行记账，避免并发会话操作。
        await record_embedding_usage(db, user_id, sum(tokens for _, tokens in results))
    return [vector for vector, _ in results]


async def _embed_one(text: str) -> tuple[list[float], int]:
    """请求一条文本的 1024 维向量，并记录上游真实 token 用量。"""
    url = f"{settings.ark_base_url.rstrip('/')}{settings.ark_embedding_path}"
    headers = {
        "Authorization": f"Bearer {settings.ark_api_key}",
        "Content-Type": "application/json",
    }
    payload = {
        "model": settings.ark_embedding_model,
        "input": [{"type": "text", "text": text[:8000]}],
        "dimensions": settings.embedding_dimensions,
    }
    try:
        async with httpx.AsyncClient(timeout=settings.ark_timeout_seconds) as client:
            response = await client.post(url, headers=headers, json=payload)
            response.raise_for_status()
    except httpx.HTTPStatusError as exc:
        raise AppError(
            "EMBEDDING_UPSTREAM_ERROR",
            f"向量服务返回 HTTP {exc.response.status_code}，请检查模型和接口路径",
            502,
        ) from exc
    except httpx.HTTPError as exc:
        raise AppError("EMBEDDING_UNAVAILABLE", "向量服务暂时不可用，请稍后重试", 503) from exc

    data = response.json()
    row = data.get("data") if isinstance(data, dict) else None
    if isinstance(row, list) and len(row) == 1:
        row = row[0]
    vector = row.get("embedding") if isinstance(row, dict) else None
    if not isinstance(vector, list) or len(vector) != settings.embedding_dimensions:
        raise AppError(
            "EMBEDDING_DIMENSION_MISMATCH",
            f"向量维度不是 {settings.embedding_dimensions}，请固定模型和维度配置",
            502,
        )
    usage = data.get("usage") if isinstance(data.get("usage"), dict) else {}
    tokens = int(usage.get("total_tokens") or usage.get("prompt_tokens") or 0)
    return [float(value) for value in vector], tokens
