"""课程课件问答：检索受限上下文、校验引用并强制无依据时回答不知道。"""

from app.core.config import settings
from app.core.errors import AppError
from app.modules.ai.client import chat_json
from app.modules.material.service import search_course_materials

SYSTEM_PROMPT = """你是“学委”的课件答疑功能。你只能使用【课件片段】中的内容回答。
严格规则：
1. 不得使用模型的通用知识补充课件没有写明的定义、公式、例题或考试范围。
2. 如果课件片段不足以回答，answer 必须明确说“课件中没有找到足够依据”，source_chunk_ids 返回空数组。
3. 只要使用了某个片段，必须把它的 chunk_id 放入 source_chunk_ids；只能从给定 ID 中选择。
4. 回答简洁，可分点；不得声称看过未提供的页码或章节。
5. 返回 JSON 对象：{"answer":"...","source_chunk_ids":["..."]}。
"""


async def answer_course_question(
    db, user, course_id, question: str, history: list[dict], material_ids=None
) -> dict:
    """检索本课程资料并生成回答；来源在服务端二次校验，防止模型编造引用。"""
    hits = await search_course_materials(
        db, user.id, course_id, question, limit=6, material_ids=material_ids
    )
    if not hits:
        return {
            "answer": (
                "这门课已解析的课件中没有找到相关依据。你可以上传相关课件，或换一个更具体的问法。"
            ),
            "sources": [],
            "model": settings.ark_llm_model,
            "scope": "仅依据本课程已解析课件中的相关片段回答",
        }
    context = "\n\n".join(
        f"[chunk_id={hit['chunk_id']}；资料={hit['material_name']}；"
        f"第 {hit['page_start']}-{hit['page_end']} 页]\n{hit['content']}"
        for hit in hits
    )
    history_text = (
        "\n".join(
            f"{'用户' if item.get('role') == 'user' else '学委'}：{item.get('content', '')[:800]}"
            for item in history[-6:]
        )
        or "无"
    )
    result = await chat_json(
        SYSTEM_PROMPT,
        f"【最近对话】\n{history_text}\n\n【课件片段】\n{context}\n\n【问题】\n{question}",
        user_id=user.id,
        db=db,
    )
    answer = str(result.get("answer") or "").strip()
    if not answer:
        raise AppError("AI_INVALID_RESPONSE", "AI 没有生成有效回答，请重试", 502)
    requested = result.get("source_chunk_ids")
    valid_ids = set()
    if isinstance(requested, list):
        valid_ids = {str(value) for value in requested if isinstance(value, str)}
    selected = [hit for hit in hits if hit["chunk_id"] in valid_ids]
    # 有依据但模型漏选 ID 时，不凭空推断它使用了哪一段；宁可返回空来源让客户端提示核对。
    sources = [_to_source(hit) for hit in selected[:5]]
    await db.commit()
    return {
        "answer": answer[:5000],
        "sources": sources,
        "model": settings.ark_llm_model,
        "scope": "仅依据本课程已解析课件中的相关片段回答",
    }


def _to_source(hit: dict) -> dict:
    """把检索命中转换为稳定的课件引用结构。"""
    detail = f"第 {hit['page_start']}-{hit['page_end']} 页"
    if hit.get("heading"):
        detail += f" · {hit['heading']}"
    return {
        "type": "material",
        "id": hit["chunk_id"],
        "title": hit["material_name"],
        "detail": detail,
        "course_id": hit["course_id"],
        "material_id": hit["material_id"],
        "material_name": hit["material_name"],
        "page_start": hit["page_start"],
        "page_end": hit["page_end"],
        "quote": hit["content"][:500],
        "chunk_id": hit["chunk_id"],
        "score": hit.get("score"),
    }
