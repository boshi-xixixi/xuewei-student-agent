"""课件解析、向量索引和按课程检索。"""

import uuid

from sqlalchemy import delete, or_, select

from app.core.config import settings
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.material import CourseMaterial, MaterialChunk
from app.modules.material.embeddings import embed_texts
from app.modules.material.parser import chunk_pages, extract_pages
from app.services.storage import get_storage


async def parse_material(db, material_id: uuid.UUID, user_id=None) -> CourseMaterial:
    """提取正文、生成向量并原子替换旧分块；重复解析不会产生重复索引。"""
    material = await db.get(CourseMaterial, material_id, with_for_update=True)
    if material is None or (user_id is not None and material.user_id != user_id):
        raise AppError("MATERIAL_NOT_FOUND", "资料不存在", 404)
    if material.parse_status == "parsing":
        raise AppError("MATERIAL_PARSING", "资料正在解析，请稍后刷新", 409)
    material.parse_status = "parsing"
    material.parse_error = None
    await db.commit()

    try:
        content = await get_storage().read_file(material.object_key)
        pages = await extract_pages(content, "." + material.object_key.rsplit(".", 1)[-1].lower())
        chunks = chunk_pages(pages)
        if not chunks:
            raise AppError("MATERIAL_EMPTY_TEXT", "没有提取到可用正文", 422)
        vectors = await embed_texts(
            [item["content"] for item in chunks], user_id=material.user_id, db=db
        )
        await db.execute(delete(MaterialChunk).where(MaterialChunk.material_id == material.id))
        for index, (item, vector) in enumerate(zip(chunks, vectors, strict=True)):
            db.add(
                MaterialChunk(
                    material_id=material.id,
                    user_id=material.user_id,
                    course_id=material.course_id,
                    chunk_index=index,
                    content=item["content"],
                    page_start=item["page_start"],
                    page_end=item["page_end"],
                    heading=item["heading"],
                    embedding=vector,
                    token_count=item["token_count"],
                )
            )
        material.parse_status = "ready"
        material.parse_error = None
        material.page_count = max(page.page for page in pages)
        material.chunk_count = len(chunks)
        material.parsed_at = now_utc()
        material.embedding_model = settings.ark_embedding_model
        await db.commit()
        await db.refresh(material)
        return material
    except AppError as exc:
        await db.rollback()
        current = await db.get(CourseMaterial, material_id)
        if current is not None:
            current.parse_status = "failed"
            current.parse_error = f"{exc.code}: {exc.message}"[:2000]
            await db.commit()
        raise
    except Exception as exc:
        await db.rollback()
        current = await db.get(CourseMaterial, material_id)
        if current is not None:
            current.parse_status = "failed"
            current.parse_error = f"MATERIAL_PARSE_FAILED: {type(exc).__name__}"[:2000]
            await db.commit()
        raise


async def search_course_materials(
    db,
    user_id,
    course_id: uuid.UUID,
    question: str,
    *,
    limit: int = 5,
    material_ids: list[uuid.UUID] | None = None,
) -> list[dict]:
    """只检索本人、本课程、已就绪资料；向量不可用时可由关键词结果降级。"""
    query = select(MaterialChunk, CourseMaterial.original_name).join(
        CourseMaterial, CourseMaterial.id == MaterialChunk.material_id
    )
    conditions = [
        MaterialChunk.user_id == user_id,
        MaterialChunk.course_id == course_id,
        CourseMaterial.parse_status == "ready",
    ]
    if material_ids:
        conditions.append(MaterialChunk.material_id.in_(material_ids))
    query = query.where(*conditions)
    try:
        query_vector = (await embed_texts([question]))[0]
        distance = MaterialChunk.embedding.cosine_distance(query_vector).label("distance")
        rows = (
            await db.execute(
                query.add_columns(distance).order_by(distance).limit(max(limit * 3, 12))
            )
        ).all()
        candidates = []
        for chunk, name, score in rows:
            # pgvector cosine distance 越小越相似；阈值过宽时由关键词结果补充。
            if float(score) <= settings.rag_similarity_threshold or _keyword_score(
                question, chunk.content
            ):
                candidates.append(_chunk_hit(chunk, name, float(score)))
        if candidates:
            return candidates[:limit]
    except AppError:
        # Embedding 故障时不伪造语义分数；继续尝试 PostgreSQL 关键词检索。
        pass

    keywords = [part for part in question.strip().split() if len(part) >= 2]
    if not keywords:
        keywords = [question.strip()[:50]] if question.strip() else []
    keyword_query = query.where(
        or_(*[MaterialChunk.content.ilike(f"%{keyword[:100]}%") for keyword in keywords])
    )
    rows = (await db.execute(keyword_query.order_by(MaterialChunk.chunk_index).limit(limit))).all()
    return [_chunk_hit(chunk, name, None) for chunk, name in rows]


def _keyword_score(question: str, content: str) -> int:
    """计算简单关键词命中数，作为向量阈值过严时的召回兜底。"""
    terms = [term for term in question.split() if len(term) >= 2]
    if not terms and len(question.strip()) >= 2:
        terms = [question.strip()]
    return sum(1 for term in terms if term[:100] in content)


def _chunk_hit(chunk: MaterialChunk, material_name: str, score: float | None) -> dict:
    """统一检索结果结构，供 QA 上下文和来源引用使用。"""
    return {
        "chunk_id": str(chunk.id),
        "course_id": str(chunk.course_id),
        "material_id": str(chunk.material_id),
        "material_name": material_name,
        "content": chunk.content,
        "page_start": chunk.page_start,
        "page_end": chunk.page_end,
        "heading": chunk.heading,
        "score": score,
    }


async def delete_material_index(db, material: CourseMaterial) -> None:
    """删除资料的向量分块；数据库外键也会级联，显式删除保证旧库行为一致。"""
    await db.execute(delete(MaterialChunk).where(MaterialChunk.material_id == material.id))
