"""学习技能注册表与课件限定的结构化生成流程。"""

from copy import deepcopy

from fastapi import APIRouter, Depends, Request
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.core.ratelimit import check_rate_limit
from app.models.academic import Course
from app.models.material import CourseMaterial, MaterialChunk
from app.modules.ai.client import chat_json
from app.modules.material.service import search_course_materials
from app.schemas.assistant import AssistantSource
from app.schemas.learning import (
    FeynmanGuideOut,
    LearningContentOut,
    LearningSkillOut,
    LearningSkillRequest,
    LearningSkillResponse,
    QuizQuestionOut,
)

router = APIRouter(prefix="/assistant/skills", tags=["学习技能"])

SKILL_VERSION = "2026.12-v1"

SKILLS: list[LearningSkillOut] = [
    LearningSkillOut(
        id="quiz",
        name="课件主动自测",
        description="根据本课资料出题，先自己回忆，再翻答案和页码依据。",
        method="主动回忆",
        input_placeholder="想测哪一章、哪个概念？也可以直接说“测第三章”",
        suggested_prompt="根据本课已解析课件，出 3 道覆盖核心概念的自测题。",
        version=SKILL_VERSION,
    ),
    LearningSkillOut(
        id="feynman",
        name="费曼讲解",
        description="用通俗语言解释概念，再通过几个问题检查是否真正讲清楚。",
        method="费曼学习法",
        input_placeholder="选一个你想弄懂的概念，例如“偏导数和导数有什么区别”",
        suggested_prompt="请用费曼方式讲解这个概念，并追问我是否真正理解。",
        version=SKILL_VERSION,
    ),
]

SYSTEM_PROMPT = """你是严谨的学习教练，只能依据【本课课件片段】设计学习活动。
你不是在替学生完成作业，也不能补充课件没有依据的定义、公式、考试范围或事实。
通用学习方法可以使用，但涉及具体学科知识时必须能从片段中找到依据。

输出必须是 JSON 对象，格式为：
{
  "answer": "给学生的简短引导，2~4 句，不要重复整段题目或答案",
  "title": "本次学习活动标题，最多 30 字",
  "instruction": "学生现在应该怎么做，1~2 句",
  "source_refs": ["material:真实chunk_id"],
  "questions": [
    {
      "prompt": "题干",
      "answer": "参考答案",
      "explanation": "简短解析，可为空字符串",
      "knowledge_point": "知识点，可为空字符串",
      "source_ref": "material:本题依据的真实chunk_id"
    }
  ],
  "feynman": {
    "concept": "概念名",
    "checks": ["用于检查理解的问题"],
    "follow_up_prompt": "学生回答后可继续追问的提示"
  }
}

技能要求：
1. quiz：生成指定数量的问题，优先覆盖不同片段和核心概念；问题应适合主动回忆，
   不要照抄答案，也不要出脱离原文的偏题。feynman 设为 null。
2. feynman：answer 用通俗、准确的方式解释，可给一个贴近学生生活的类比，
   但类比不能替代严谨定义；questions 为空数组；feynman 给 2~3 个由浅入深的检查问题。
3. 每道 quiz 题必须给 source_ref；feynman 的 source_refs 至少包含主要讲解依据。
4. source_refs 只能使用用户消息中给出的 ref_id，不得编造。
5. 不使用 Markdown 表格和 emoji；答案与解析保持简洁，中文自然。
"""


@router.get("", response_model=list[LearningSkillOut], summary="可用学习技能目录")
async def list_skills(user: CurrentUser):
    """返回内置技能；目录公开给登录用户，暂不加载第三方可执行代码。"""
    return deepcopy(SKILLS)


@router.post("/chat", response_model=LearningSkillResponse, summary="基于本课课件开展学习活动")
async def skill_chat(
    data: LearningSkillRequest,
    request: Request,
    user: CurrentUser,
    db: AsyncSession = Depends(get_db),
):
    """校验课程和资料归属后生成结构化练习；模型不能直接写复习卡或计划。"""
    await check_rate_limit(request, "learning_skill_chat", limit=12, window_seconds=60)
    course = await db.get(Course, data.course_id)
    if course is None or course.user_id != user.id:
        raise AppError("COURSE_NOT_FOUND", "课程不存在", 404)

    if data.material_ids:
        owned = list(
            await db.scalars(
                select(CourseMaterial.id).where(
                    CourseMaterial.user_id == user.id,
                    CourseMaterial.course_id == data.course_id,
                    CourseMaterial.id.in_(data.material_ids),
                )
            )
        )
        if len(set(owned)) != len(set(data.material_ids)):
            raise AppError("MATERIAL_NOT_FOUND", "指定资料不存在或不属于当前课程", 404)

    hits = await search_course_materials(
        db,
        user.id,
        data.course_id,
        data.question,
        limit=8,
        material_ids=data.material_ids or None,
    )
    if not hits:
        # 宽泛的“测第三章”可能没有精确关键词；仅在同一课程、同一用户和已就绪资料内
        # 降级选取部分片段，不扩大资料范围，也不调用模型补写不存在的知识。
        hits = await _fallback_chunks(db, user.id, data.course_id, data.material_ids)
    if not hits:
        raise AppError(
            "LEARNING_MATERIAL_NOT_READY",
            "这门课还没有可检索的课件。请先上传并成功解析相关资料，再开始练习。",
            409,
        )

    source_map = _build_sources(hits)
    context = "\n\n".join(
        f"- ref_id=material:{hit['chunk_id']}；资料={hit['material_name']}；"
        f"页码={hit['page_start']}-{hit['page_end']}；标题={hit['heading'] or '无'}；"
        f"原文：{hit['content'][:5000]}"
        for hit in hits
    )
    history_text = _format_history([item.model_dump() for item in data.history])
    skill = next(item for item in SKILLS if item.id == data.skill_id)
    prompt = (
        f"当前技能：{skill.name}（{skill.method}，版本 {skill.version}）\n"
        f"课程：{course.name}\n"
        f"需要题目数量：{data.question_count}\n"
        f"最近对话（只用于理解追问，不是学科事实来源）：\n{history_text}\n\n"
        f"【本课课件片段】\n{context}\n\n"
        f"【本次学习请求】\n{data.question.strip()}\n"
    )
    result = await chat_json(SYSTEM_PROMPT, prompt, user_id=user.id, db=db)

    answer = str(result.get("answer") or "").strip()
    if not answer:
        raise AppError("AI_INVALID_RESPONSE", "学习技能没有生成有效引导，请重试", 502)
    valid_refs = _valid_refs(result.get("source_refs"), source_map)
    raw_questions = result.get("questions")
    questions: list[QuizQuestionOut] = []
    if data.skill_id == "quiz":
        if not isinstance(raw_questions, list):
            raise AppError("AI_INVALID_RESPONSE", "自测题结构不完整，请重试", 502)
        questions = _parse_questions(raw_questions, source_map)
        if not questions:
            raise AppError("AI_INVALID_RESPONSE", "没有生成有依据的自测题，请重试", 502)
        valid_refs = list(dict.fromkeys([*valid_refs, *(q.source_ref for q in questions)]))
    else:
        questions = []

    feynman = None
    if data.skill_id == "feynman":
        feynman = _parse_feynman(result.get("feynman"), data.question)
        if not valid_refs:
            raise AppError("AI_INVALID_RESPONSE", "讲解缺少课件依据，请重试", 502)

    learning = LearningContentOut(
        skill_id=data.skill_id,
        title=str(result.get("title") or skill.name).strip()[:60],
        instruction=str(result.get("instruction") or skill.suggested_prompt).strip()[:500],
        questions=questions[: data.question_count],
        feynman=feynman,
    )
    await db.commit()
    return LearningSkillResponse(
        answer=answer[:4000],
        sources=[source_map[ref] for ref in valid_refs[:8]],
        model=settings.ark_llm_model,
        skill_id=data.skill_id,
        course_id=data.course_id,
        learning=learning,
    )


async def _fallback_chunks(db, user_id, course_id, material_ids) -> list[dict]:
    """检索为空时读取本课少量已就绪片段，保证宽泛学习请求仍有真实依据。"""
    query = (
        select(MaterialChunk, CourseMaterial.original_name)
        .join(CourseMaterial, CourseMaterial.id == MaterialChunk.material_id)
        .where(
            MaterialChunk.user_id == user_id,
            MaterialChunk.course_id == course_id,
            CourseMaterial.parse_status == "ready",
        )
        .order_by(MaterialChunk.material_id, MaterialChunk.chunk_index)
        .limit(8)
    )
    if material_ids:
        query = query.where(MaterialChunk.material_id.in_(material_ids))
    rows = (await db.execute(query)).all()
    return [
        {
            "chunk_id": str(chunk.id),
            "course_id": str(chunk.course_id),
            "material_id": str(chunk.material_id),
            "material_name": name,
            "content": chunk.content,
            "page_start": chunk.page_start,
            "page_end": chunk.page_end,
            "heading": chunk.heading,
        }
        for chunk, name in rows
    ]


def _build_sources(hits: list[dict]) -> dict[str, AssistantSource]:
    """把真实检索片段转换为带来源 ID、资料 ID 和页码的可跳转结构。"""
    source_map = {}
    for hit in hits:
        ref = f"material:{hit['chunk_id']}"
        source_map[ref] = AssistantSource(
            type="material",
            id=hit["chunk_id"],
            title=hit["material_name"],
            detail=f"第 {hit['page_start']}-{hit['page_end']} 页",
            course_id=hit["course_id"],
            material_id=hit["material_id"],
            material_name=hit["material_name"],
            page_start=hit["page_start"],
            page_end=hit["page_end"],
            quote=hit["content"][:500],
            chunk_id=hit["chunk_id"],
        )
    return source_map


def _valid_refs(raw, source_map: dict[str, AssistantSource]) -> list[str]:
    """过滤模型伪造或不属于本次检索范围的来源，保持顺序并去重。"""
    if not isinstance(raw, list):
        return []
    return [ref for ref in dict.fromkeys(str(item) for item in raw) if ref in source_map]


def _parse_questions(raw_questions: list, source_map) -> list[QuizQuestionOut]:
    """逐题校验来源；无有效依据的题直接丢弃，不允许前端保存为课件卡。"""
    questions = []
    for index, raw in enumerate(raw_questions, start=1):
        if not isinstance(raw, dict):
            continue
        prompt = str(raw.get("prompt") or "").strip()
        answer = str(raw.get("answer") or "").strip()
        ref = str(raw.get("source_ref") or "")
        if not prompt or not answer or ref not in source_map:
            continue
        explanation = str(raw.get("explanation") or "").strip()
        knowledge_point = str(raw.get("knowledge_point") or "").strip()
        questions.append(
            QuizQuestionOut(
                id=f"q{index}",
                prompt=prompt[:2000],
                answer=answer[:4000],
                explanation=explanation[:2000] or None,
                knowledge_point=knowledge_point[:120] or None,
                source_ref=ref,
            )
        )
    return questions


def _parse_feynman(raw, question: str) -> FeynmanGuideOut:
    """整理费曼追问；模型未给检查问题时使用通用但不提供知识答案的追问。"""
    checks = []
    if isinstance(raw, dict) and isinstance(raw.get("checks"), list):
        checks = [str(item).strip()[:500] for item in raw["checks"] if str(item).strip()]
    if not checks:
        checks = ["你能用自己的话解释这个概念，并举一个例子吗？"]
    concept = question.strip()[:120]
    follow_up = None
    if isinstance(raw, dict):
        concept = str(raw.get("concept") or concept).strip()[:120] or concept
        follow_up = str(raw.get("follow_up_prompt") or "").strip()[:500] or None
    return FeynmanGuideOut(concept=concept, checks=checks[:5], follow_up_prompt=follow_up)


def _format_history(history: list[dict[str, str]]) -> str:
    """只保留最近六条文本用于追问；历史中的模型回答不能作为来源。"""
    if not history:
        return "无"
    lines = []
    for item in history[-6:]:
        role = "用户" if item.get("role") == "user" else "学委"
        lines.append(f"{role}：{item.get('content', '')[:1000]}")
    return "\n".join(lines)
