"""方舟原生 SSE 流式问答；增量提取 JSON answer，结束后统一校验来源。"""

import json
import re
from collections.abc import AsyncIterator

import httpx

from app.core.config import settings
from app.core.errors import AppError
from app.core.time import local_now
from app.modules.ai.assistant import SYSTEM_PROMPT, _build_context, _format_history
from app.modules.ai.client import parse_json_object
from app.modules.auth.learning_memory import format_learning_memory
from app.schemas.assistant import AssistantChatResponse, AssistantSource


class AnswerDeltaExtractor:
    """从不断增长的 JSON 文本中提取 answer 字符串的新增字符。"""

    def __init__(self) -> None:
        self.cursor = 0
        self.started = False
        self.finished = False

    def feed(self, raw: str) -> str:
        """处理新增原始文本；遇到未完整的 Unicode 转义时等待下一帧。"""
        if self.finished:
            return ""
        if not self.started:
            match = re.search(r'"answer"\s*:\s*"', raw)
            if not match:
                return ""
            self.cursor = match.end()
            self.started = True
        output = []
        while self.cursor < len(raw):
            char = raw[self.cursor]
            if char == '"':
                self.finished = True
                self.cursor += 1
                break
            if char != "\\":
                output.append(char)
                self.cursor += 1
                continue
            if self.cursor + 1 >= len(raw):
                break
            escaped = raw[self.cursor + 1]
            simple = {
                '"': '"',
                "\\": "\\",
                "/": "/",
                "b": "\b",
                "f": "\f",
                "n": "\n",
                "r": "\r",
                "t": "\t",
            }
            if escaped in simple:
                output.append(simple[escaped])
                self.cursor += 2
                continue
            if escaped == "u":
                if self.cursor + 6 > len(raw):
                    break
                try:
                    output.append(chr(int(raw[self.cursor + 2 : self.cursor + 6], 16)))
                except ValueError:
                    self.cursor += 2
                    continue
                self.cursor += 6
                continue
            self.cursor += 2
        return "".join(output)


async def stream_chat(db, user, data, history) -> AsyncIterator[tuple[str, object]]:
    """依次产生 ("delta", 文本) 和 ("done", AssistantChatResponse)。"""
    if not settings.ai_configured:
        raise AppError("AI_NOT_CONFIGURED", "AI 服务尚未配置", 503)
    context, source_map = await _build_context(db, user.id)
    if data.course_id is not None:
        from app.modules.material.service import search_course_materials

        hits = await search_course_materials(db, user.id, data.course_id, data.question)
        if hits:
            lines = []
            for hit in hits:
                ref = f"material:{hit['chunk_id']}"
                lines.append(
                    f"- ref_id={ref}；资料={hit['material_name']}；"
                    f"页码={hit['page_start']}；原文：{hit['content']}"
                )
                source_map[ref] = AssistantSource(
                    type="material",
                    id=hit["chunk_id"],
                    title=hit["material_name"],
                    detail=f"第 {hit['page_start']}-{hit['page_end']} 页",
                    material_id=hit["material_id"],
                    material_name=hit["material_name"],
                    page_start=hit["page_start"],
                    page_end=hit["page_end"],
                    quote=hit["content"][:500],
                    chunk_id=hit["chunk_id"],
                )
            context += "\n\n【课程课件】\n" + "\n".join(lines)
    memory_block = format_learning_memory(user)
    memory_prompt = f"\n\n{memory_block}" if memory_block else ""
    prompt = (
        f"当前本地时间：{local_now().isoformat()}\n用户昵称：{user.display_name or '同学'}\n"
        f"{memory_prompt}\n\n"
        f"【真实校园数据】\n{context}\n\n【最近对话】\n{_format_history(history)}\n\n"
        f"【本次问题】\n{data.question.strip()}\n\n"
        '请返回 JSON：{"answer":"...","source_refs":[]}。'
    )
    payload = {
        "model": settings.ark_llm_model,
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": prompt},
        ],
        "temperature": 0.1,
        "response_format": {"type": "json_object"},
        "thinking": {"type": "disabled"},
        "stream": True,
        "stream_options": {"include_usage": True},
    }
    raw_parts: list[str] = []
    usage: dict = {}
    extractor = AnswerDeltaExtractor()
    try:
        async with httpx.AsyncClient(timeout=settings.ark_timeout_seconds) as client:
            async with client.stream(
                "POST",
                f"{settings.ark_base_url.rstrip('/')}/chat/completions",
                headers={"Authorization": f"Bearer {settings.ark_api_key}"},
                json=payload,
            ) as response:
                response.raise_for_status()
                async for line in response.aiter_lines():
                    if not line.startswith("data:"):
                        continue
                    data_text = line[5:].strip()
                    if data_text == "[DONE]":
                        break
                    event = json.loads(data_text)
                    if isinstance(event.get("usage"), dict):
                        usage = event["usage"]
                    choices = event.get("choices") or []
                    if not choices:
                        continue
                    content = choices[0].get("delta", {}).get("content") or ""
                    if not content:
                        continue
                    raw_parts.append(content)
                    delta = extractor.feed("".join(raw_parts))
                    if delta:
                        yield "delta", delta
    except httpx.HTTPError as exc:
        raise AppError("AI_UNAVAILABLE", "AI 流式服务暂时不可用", 503) from exc

    result = parse_json_object("".join(raw_parts))
    answer = str(result.get("answer") or "").strip()
    if not answer:
        raise AppError("AI_INVALID_RESPONSE", "AI 没有生成有效回答", 502)
    valid_refs = []
    refs = result.get("source_refs")
    if isinstance(refs, list):
        for ref in refs:
            if isinstance(ref, str) and ref in source_map and ref not in valid_refs:
                valid_refs.append(ref)
    sources = [source_map[ref] for ref in valid_refs[:5]]
    if usage and user.id:
        from app.modules.ai.usage import record_llm_usage

        await record_llm_usage(
            db, user.id, usage.get("prompt_tokens"), usage.get("completion_tokens")
        )
    response = AssistantChatResponse(
        answer=answer[:4000], sources=sources, model=settings.ark_llm_model
    )
    await db.commit()
    yield "done", response
