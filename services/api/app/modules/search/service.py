"""本人数据全局搜索：课程、课件、通知、待办与纪要。"""

import uuid

from sqlalchemy import String, cast, func, or_, select

from app.models.academic import Course
from app.models.ddl import Ddl
from app.models.material import CourseMaterial, MaterialChunk
from app.models.notice import Notice
from app.models.notification import Notification
from app.models.question import Question
from app.models.recording import Minute
from app.modules.search.schemas import SearchResultOut


def _like(keyword: str) -> str:
    """转义 LIKE 通配符，避免用户搜索 % 或 _ 时扫描全表。"""
    escaped = keyword.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return f"%{escaped}%"


def _item(**values) -> SearchResultOut:
    """补齐搜索结果的可选字段，统一路由跳转信息。"""
    return SearchResultOut(**values)


def _uuid_or_none(value):
    """校验通知载荷中的历史 ID；非法值不进入 UUID 响应字段。"""
    try:
        return uuid.UUID(str(value)) if value else None
    except (ValueError, TypeError):
        return None


async def search_all(db, user_id, keyword: str, kind: str, limit: int, offset: int):
    """各类型分别取最新记录并统计；合并后按更新时间排序做内存分页。

    单用户数据量有限，这种实现可保证跨类型 total 准确；数据量增大后可改为 UNION ALL。
    """
    pattern = _like(keyword)
    all_results: list[SearchResultOut] = []
    total = 0
    types = (
        [
            "course",
            "material",
            "notice",
            "notification",
            "ddl",
            "minute",
            "exam",
            "review_card",
            "question",
            "file_job",
        ]
        if kind == "all"
        else [kind]
    )

    if "course" in types:
        stmt = select(Course).where(
            Course.user_id == user_id,
            or_(
                Course.name.ilike(pattern, escape="\\"),
                Course.teacher.ilike(pattern, escape="\\"),
                Course.room.ilike(pattern, escape="\\"),
            ),
        )
        rows = list(await db.scalars(stmt.order_by(Course.updated_at.desc()).limit(500)))
        total += len(rows)
        all_results.extend(
            _item(
                type="course",
                id=row.id,
                title=row.name,
                summary=" · ".join(filter(None, [row.teacher, row.room])) or "课程",
                route=f"/courses/{row.id}",
                course_id=row.id,
                updated_at=row.updated_at,
            )
            for row in rows
        )

    if "material" in types:
        chunk_matches = select(MaterialChunk.id).where(
            MaterialChunk.material_id == CourseMaterial.id,
            MaterialChunk.content.ilike(pattern, escape="\\"),
        )
        conditions = [
            CourseMaterial.user_id == user_id,
            or_(
                CourseMaterial.original_name.ilike(pattern, escape="\\"),
                chunk_matches.exists(),
            ),
        ]
        total += await db.scalar(select(func.count(CourseMaterial.id)).where(*conditions)) or 0
        # 每门资料只返回一条；摘要和页码取第一个命中分块，避免重复结果。
        match_order = (
            select(MaterialChunk.id)
            .where(
                MaterialChunk.material_id == CourseMaterial.id,
                MaterialChunk.content.ilike(pattern, escape="\\"),
            )
            .order_by(MaterialChunk.page_start, MaterialChunk.chunk_index)
            .limit(1)
            .scalar_subquery()
        )
        snippet = (
            select(MaterialChunk.content).where(MaterialChunk.id == match_order).scalar_subquery()
        )
        page = (
            select(MaterialChunk.page_start)
            .where(MaterialChunk.id == match_order)
            .scalar_subquery()
        )
        stmt = (
            select(CourseMaterial, snippet, page)
            .where(*conditions)
            .order_by(CourseMaterial.updated_at.desc())
            .limit(500)
        )
        rows = (await db.execute(stmt)).all()
        all_results.extend(
            _item(
                type="material",
                id=material.id,
                title=material.original_name,
                summary=(hit_content or "课件资料")[:240],
                route=f"/courses/{material.course_id}?material={material.id}",
                course_id=material.course_id,
                material_id=material.id,
                page_start=hit_page,
                page_end=hit_page,
                updated_at=material.updated_at,
            )
            for material, hit_content, hit_page in rows
        )

    if "notice" in types:
        stmt = select(Notice).where(
            Notice.user_id == user_id,
            or_(
                Notice.raw_text.ilike(pattern, escape="\\"),
                Notice.source_label.ilike(pattern, escape="\\"),
            ),
        )
        rows = list(await db.scalars(stmt.order_by(Notice.updated_at.desc()).limit(500)))
        total += len(rows)
        all_results.extend(
            _item(
                type="notice",
                id=row.id,
                title=row.source_label or "通知原文",
                summary=(row.raw_text or row.parse_error or "")[:240],
                route=f"/notices/{row.id}",
                course_id=row.course_id,
                updated_at=row.updated_at,
            )
            for row in rows
        )

    if "notification" in types:
        stmt = select(Notification).where(
            Notification.user_id == user_id,
            or_(
                Notification.title.ilike(pattern, escape="\\"),
                Notification.body.ilike(pattern, escape="\\"),
            ),
        )
        rows = list(await db.scalars(stmt.order_by(Notification.updated_at.desc()).limit(500)))
        total += len(rows)
        for row in rows:
            payload = row.payload if isinstance(row.payload, dict) else {}
            notice_id = _uuid_or_none(payload.get("notice_id"))
            ddl_id = _uuid_or_none(payload.get("ddl_id"))
            recording_id = _uuid_or_none(payload.get("recording_id"))
            if notice_id:
                route = f"/notices/{notice_id}?notification={row.id}"
            elif ddl_id:
                route = f"/todos?ddl={ddl_id}&notification={row.id}"
            elif recording_id:
                route = f"/minutes/{recording_id}?notification={row.id}"
            else:
                route = f"/today?notification={row.id}"
            all_results.append(
                _item(
                    type="notification",
                    id=row.id,
                    title=row.title,
                    summary=row.body[:240],
                    route=route,
                    course_id=_uuid_or_none(payload.get("course_id")),
                    recording_id=recording_id,
                    updated_at=row.updated_at,
                )
            )

    if "ddl" in types:
        stmt = select(Ddl).where(
            Ddl.user_id == user_id,
            or_(
                Ddl.title.ilike(pattern, escape="\\"),
                Ddl.description.ilike(pattern, escape="\\"),
                Ddl.evidence.ilike(pattern, escape="\\"),
            ),
        )
        rows = list(await db.scalars(stmt.order_by(Ddl.updated_at.desc()).limit(500)))
        total += len(rows)
        all_results.extend(
            _item(
                type="ddl",
                id=row.id,
                title=row.title,
                summary=(row.description or row.evidence or row.status)[:240],
                route=f"/todos?ddl={row.id}",
                course_id=row.course_id,
                updated_at=row.updated_at,
            )
            for row in rows
        )

    if "minute" in types:
        stmt = select(Minute).where(
            Minute.user_id == user_id,
            or_(
                Minute.topic.ilike(pattern, escape="\\"),
                Minute.summary.ilike(pattern, escape="\\"),
                cast(Minute.key_points, String).ilike(pattern, escape="\\"),
            ),
        )
        rows = list(await db.scalars(stmt.order_by(Minute.updated_at.desc()).limit(500)))
        total += len(rows)
        all_results.extend(
            _item(
                type="minute",
                id=row.id,
                title=row.topic or "课堂纪要",
                summary=(row.summary or "")[:240],
                route=f"/minutes/{row.recording_id}",
                course_id=row.course_id,
                recording_id=row.recording_id,
                updated_at=row.updated_at,
            )
            for row in rows
        )

    if "exam" in types:
        from app.models.exam import Exam

        rows = list(
            await db.scalars(
                select(Exam)
                .where(
                    Exam.user_id == user_id,
                    or_(
                        Exam.title.ilike(pattern, escape="\\"),
                        Exam.location.ilike(pattern, escape="\\"),
                        Exam.scope_text.ilike(pattern, escape="\\"),
                    ),
                )
                .order_by(Exam.updated_at.desc())
                .limit(500)
            )
        )
        total += len(rows)
        all_results.extend(
            _item(
                type="exam",
                id=row.id,
                title=row.title,
                summary=f"考试 · {row.location or '地点待定'} · {row.scope_text or ''}"[:240],
                route=f"/courses/{row.course_id}?tab=exams&exam={row.id}",
                course_id=row.course_id,
                updated_at=row.updated_at,
            )
            for row in rows
        )

    if "review_card" in types:
        from app.models.review import ReviewCard

        rows = list(
            await db.scalars(
                select(ReviewCard)
                .where(
                    ReviewCard.user_id == user_id,
                    ReviewCard.status != "archived",
                    or_(
                        ReviewCard.question.ilike(pattern, escape="\\"),
                        ReviewCard.answer.ilike(pattern, escape="\\"),
                    ),
                )
                .order_by(ReviewCard.updated_at.desc())
                .limit(500)
            )
        )
        total += len(rows)
        all_results.extend(
            _item(
                type="review_card",
                id=row.id,
                title=row.question[:120],
                summary=row.answer[:240],
                route=f"/courses/{row.course_id}?tab=review&card={row.id}"
                if row.course_id
                else f"/review?card={row.id}",
                course_id=row.course_id,
                updated_at=row.updated_at,
            )
            for row in rows
        )

    if "question" in types:
        rows = list(
            await db.scalars(
                select(Question)
                .where(
                    Question.user_id == user_id,
                    or_(
                        Question.stem.ilike(pattern, escape="\\"),
                        Question.analysis.ilike(pattern, escape="\\"),
                        cast(Question.tags, String).ilike(pattern, escape="\\"),
                    ),
                )
                .order_by(Question.updated_at.desc())
                .limit(500)
            )
        )
        total += len(rows)
        all_results.extend(
            _item(
                type="question",
                id=row.id,
                title=(row.stem or "图片题目")[:120],
                summary=(row.analysis or row.answer or row.source_exam or "错题收藏")[:240],
                route=f"/courses/{row.course_id}?tab=questions&question={row.id}"
                if row.course_id
                else f"/questions/{row.id}",
                course_id=row.course_id,
                updated_at=row.updated_at,
            )
            for row in rows
        )

    if "file_job" in types:
        from app.models.file_tool import FileJob

        rows = list(
            await db.scalars(
                select(FileJob)
                .where(
                    FileJob.user_id == user_id,
                    FileJob.result_name.ilike(pattern, escape="\\"),
                )
                .order_by(FileJob.updated_at.desc())
                .limit(500)
            )
        )
        total += len(rows)
        all_results.extend(
            _item(
                type="file_job",
                id=row.id,
                title=row.result_name or f"文件任务 {row.operation}",
                summary=f"{row.operation} · {row.status}",
                route=f"/tools/files?job={row.id}",
                updated_at=row.updated_at,
            )
            for row in rows
        )

    all_results.sort(key=lambda item: item.updated_at, reverse=True)
    return all_results[offset : offset + limit], total
