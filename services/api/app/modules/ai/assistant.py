"""学委问答：先读取当前用户的真实校园数据，再让模型基于资料组织回答。

与通知解析相同，模型只能表述已有事实，不能新增、修改或删除正式日程。
"""

from datetime import timedelta

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.errors import AppError
from app.core.time import local_now, to_local
from app.models.notice import Notice
from app.models.recording import Minute
from app.modules.academic.service import get_day_schedule
from app.modules.ai.client import chat_json
from app.modules.auth.learning_memory import format_learning_memory
from app.modules.ddl.service import list_ddls, serialize_ddls
from app.schemas.assistant import (
    AssistantChatRequest,
    AssistantChatResponse,
    AssistantSource,
)

SYSTEM_PROMPT = """你是“学委”，一个克制、可靠的大学生 AI 学习助手。
你只能依据用户提供的【真实校园数据】回答，不得编造课程、时间、地点、待办、通知内容或纪要。
规则：
1. 涉及截止时间、课程安排、教学周时，以数据中的本地时间和剩余时间为准，不要自行推算新的日期。
2. 数据不足时直接说“你的课表/待办/通知里没有相关信息”，并建议用户先补充或核对，不要猜测。
3. 可以帮助比较优先级、整理安排、拆解已有待办，
   但不能声称已经替用户完成、修改或创建了待办。
4. 回答使用简洁自然的中文，一般 2~5 段或短列表；
   不要输出 Markdown 表格，不要使用 emoji。
5. 只要回答使用了数据中的事实，就必须把对应 ref_id 放入 source_refs；
   提到“下一节课”时也要引用该课程。最多 4 个，只能从下方记录中选择；
   确实没有依据时才返回空数组。
6. 必须返回 JSON 对象：{"answer": "回答正文", "source_refs": ["ref_id"]}。
"""


async def chat(
    db: AsyncSession,
    user,
    data: AssistantChatRequest,
    *,
    history: list[dict[str, str]] | None = None,
) -> AssistantChatResponse:
    """汇总用户上下文、调用模型，并校验模型引用的来源 ID。"""
    context, source_map = await _build_context(db, user.id)
    if data.course_id is not None:
        from app.modules.material.service import search_course_materials

        hits = await search_course_materials(db, user.id, data.course_id, data.question)
        material_lines = []
        for hit in hits:
            ref = f"material:{hit['chunk_id']}"
            material_lines.append(
                f"- ref_id={ref}；资料={hit['material_name']}；"
                f"页码={hit['page_start']}-{hit['page_end']}；原文：{hit['content']}"
            )
            source_map[ref] = AssistantSource(
                type="material",
                id=hit["chunk_id"],
                title=hit["material_name"],
                detail=f"第 {hit['page_start']}-{hit['page_end']} 页",
                course_id=str(hit["course_id"]),
                material_id=hit["material_id"],
                material_name=hit["material_name"],
                page_start=hit["page_start"],
                page_end=hit["page_end"],
                quote=hit["content"][:500],
                chunk_id=hit["chunk_id"],
            )
        context += "\n\n【课程课件】\n" + ("\n".join(material_lines) or "暂无相关课件片段")
    history_text = _format_history(history or [])
    memory_block = format_learning_memory(user)
    memory_prompt = f"\n\n{memory_block}" if memory_block else ""
    user_prompt = (
        f"当前本地时间：{local_now().isoformat()}\n"
        f"用户昵称：{user.display_name or '同学'}\n"
        f"{memory_prompt}\n\n"
        f"【真实校园数据】\n{context}\n\n"
        f"【最近对话】\n{history_text}\n\n"
        f"【本次问题】\n{data.question.strip()}\n\n"
        "请依据上述数据回答，并给出直接引用的 source_refs。"
    )
    result = await chat_json(
        SYSTEM_PROMPT,
        user_prompt,
        user_id=user.id,
        db=db,
    )
    answer = str(result.get("answer") or "").strip()
    if not answer:
        raise AppError("AI_INVALID_RESPONSE", "AI 没有生成有效回答，请重试", 502)

    refs = result.get("source_refs")
    valid_refs: list[str] = []
    if isinstance(refs, list):
        for ref in refs:
            if isinstance(ref, str) and ref in source_map and ref not in valid_refs:
                valid_refs.append(ref)
    # 课件引用最多保留 5 条，其他校园来源仍限制 4 条。
    sources = [source_map[ref] for ref in valid_refs[:5]]
    await db.commit()
    return AssistantChatResponse(
        answer=answer[:4000],
        sources=sources,
        model=settings.ark_llm_model,
    )


async def _build_context(db: AsyncSession, user_id) -> tuple[str, dict[str, AssistantSource]]:
    """读取近期课表、未完成待办、通知与纪要，生成带来源 ID 的受限上下文。"""
    now = local_now()
    today = now.date()
    blocks: list[str] = []
    source_map: dict[str, AssistantSource] = {}

    # 昨天到未来 7 天的真实日程，覆盖“今天/明天/这周有什么课”等常见问题。
    course_lines: list[str] = []
    for offset in range(-1, 8):
        day = today + timedelta(days=offset)
        schedule = await get_day_schedule(db, user_id, day)
        for course in schedule.courses:
            if course.status in {"cancelled", "moved"}:
                continue
            ref = f"course:{course.occurrence_key}"
            time_text = _time_range(course.start_time, course.end_time)
            course_lines.append(
                f"- ref_id={ref}；{day.isoformat()} 星期{course.weekday} {time_text} "
                f"{course.course_name}，教室 {course.room or '未填写'}，状态 {course.status}"
            )
            source_map[ref] = AssistantSource(
                type="course",
                id=str(course.course_id),
                course_id=str(course.course_id),
                title=course.course_name,
                detail=f"{day.isoformat()} {time_text} · {course.room or '教室未填写'}",
            )
    blocks.append("【近期课程】\n" + ("\n".join(course_lines[:40]) or "暂无课程"))

    # 未完成待办最多 40 条，包含已逾期和无截止时间事项。
    ddls = await list_ddls(db, user_id, status="pending", limit=40)
    ddl_out = await serialize_ddls(db, user_id, ddls)
    ddl_lines: list[str] = []
    for item in ddl_out:
        ref = f"ddl:{item.id}"
        due = to_local(item.due_at).isoformat() if item.due_at else "未设置"
        ddl_lines.append(
            f"- ref_id={ref}；{item.title}；课程 {item.course_name or '未关联'}；"
            f"截止 {due}；{item.remaining_text or '无时间'}；硬度 {item.hardness}；"
            f"优先级 {item.priority}"
        )
        source_map[ref] = AssistantSource(
            type="ddl",
            id=str(item.id),
            course_id=str(item.course_id) if item.course_id else None,
            title=item.title,
            detail=(
                f"{item.remaining_text or '未设置截止时间'} · {item.course_name or '未关联课程'}"
            ),
        )
    blocks.append("【未完成待办】\n" + ("\n".join(ddl_lines) or "暂无未完成待办"))

    notices = list(
        await db.scalars(
            select(Notice)
            .where(Notice.user_id == user_id)
            .order_by(Notice.created_at.desc())
            .limit(8)
        )
    )
    notice_lines: list[str] = []
    for notice in notices:
        ref = f"notice:{notice.id}"
        raw = (notice.raw_text or "").strip().replace("\n", " ")[:1200]
        notice_lines.append(
            f"- ref_id={ref}；状态 {notice.status}；来源 {notice.source_label or '通知'}；"
            f"原文：{raw or '无'}"
        )
        source_map[ref] = AssistantSource(
            type="notice",
            id=str(notice.id),
            title=notice.source_label or "通知原文",
            detail=raw[:120] if raw else None,
        )
    blocks.append("【近期通知】\n" + ("\n".join(notice_lines) or "暂无通知"))

    minutes = list(
        await db.scalars(
            select(Minute)
            .where(Minute.user_id == user_id, Minute.status == "ready")
            .order_by(Minute.generated_at.desc())
            .limit(5)
        )
    )
    minute_lines: list[str] = []
    for minute in minutes:
        ref = f"minutes:{minute.id}"
        summary = (minute.summary or "").strip()[:1000]
        minute_lines.append(f"- ref_id={ref}；主题 {minute.topic or '课堂纪要'}；摘要：{summary}")
        source_map[ref] = AssistantSource(
            type="minutes",
            id=str(minute.id),
            course_id=str(minute.course_id) if minute.course_id else None,
            recording_id=str(minute.recording_id),
            title=minute.topic or "课堂纪要",
            detail=summary[:120] if summary else None,
        )
    blocks.append("【已生成课堂纪要】\n" + ("\n".join(minute_lines) or "暂无已生成纪要"))
    return "\n\n".join(blocks), source_map


def _format_history(history: list[dict[str, str]]) -> str:
    """将最近对话压缩为纯文本；历史只帮助理解追问，不提供新事实。"""
    if not history:
        return "无"
    lines = []
    for message in history[-6:]:
        role = "用户" if message.get("role") == "user" else "学委"
        content = message.get("content", "").replace("\n", " ")[:1000]
        lines.append(f"{role}：{content}")
    return "\n".join(lines)


def _time_range(start, end) -> str:
    """把课程开始/结束时间格式化为本地 HH:MM-HH:MM。"""
    start_text = start.strftime("%H:%M") if start else "时间待定"
    end_text = end.strftime("%H:%M") if end else "待定"
    return f"{start_text}-{end_text}"
