"""课程资料上传、列表、下载与删除。"""

import uuid
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, File, Query, UploadFile
from fastapi.responses import Response
from sqlalchemy import select

from app.core.config import settings
from app.core.deps import CurrentUser, DbSession, get_owned_or_404
from app.core.errors import AppError
from app.models.academic import Course
from app.models.material import CourseMaterial, MaterialChunk
from app.modules.material.qa import answer_course_question
from app.modules.material.service import parse_material
from app.schemas.material import (
    CourseQARequest,
    CourseQAResponse,
    MaterialChunkOut,
    MaterialOut,
)
from app.services.flags import require_enabled
from app.services.queue import enqueue_job
from app.services.storage import get_storage, save_upload_stream

router = APIRouter(tags=["课程资料"])

# 仅允许常见学习资料；扩展名与 MIME 必须同时匹配，避免上传可执行文件。
_ALLOWED_TYPES = {
    ".pdf": "application/pdf",
    ".doc": "application/msword",
    ".docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    ".ppt": "application/vnd.ms-powerpoint",
    ".pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    ".xls": "application/vnd.ms-excel",
    ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    ".txt": "text/plain",
    ".md": "text/markdown",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
}


@router.get("/courses/{course_id}/materials", response_model=list[MaterialOut])
async def list_materials(course_id: uuid.UUID, user: CurrentUser, db: DbSession):
    """列出某门课程的资料，最新上传在前。"""
    await get_owned_or_404(db, Course, course_id, user.id)
    items = await db.scalars(
        select(CourseMaterial)
        .where(CourseMaterial.user_id == user.id, CourseMaterial.course_id == course_id)
        .order_by(CourseMaterial.created_at.desc())
    )
    return list(items)


@router.post(
    "/courses/{course_id}/materials",
    response_model=MaterialOut,
    status_code=201,
    summary="上传课程资料",
)
async def upload_material(
    course_id: uuid.UUID,
    user: CurrentUser,
    db: DbSession,
    file: UploadFile = File(...),
):
    """流式保存资料并写入元数据；对象键由服务端生成。"""
    await get_owned_or_404(db, Course, course_id, user.id)
    from app.core.ratelimit import check_user_rate_limit

    await check_user_rate_limit(user.id, "material_upload", 30, 60)
    original_name = Path(file.filename or "").name
    suffix = Path(original_name).suffix.lower()
    if suffix not in _ALLOWED_TYPES:
        raise AppError("MATERIAL_TYPE_NOT_ALLOWED", "仅支持 PDF、Office、TXT、Markdown 和图片")
    expected_mime = _ALLOWED_TYPES[suffix]
    # 部分 Android 文件选择器使用 application/octet-stream，因此只拒绝明显不符的 MIME。
    if file.content_type and file.content_type not in {expected_mime, "application/octet-stream"}:
        raise AppError("MATERIAL_MIME_MISMATCH", "文件类型与扩展名不一致")

    material_id = uuid.uuid4()
    object_key = f"materials/{user.id}/{course_id}/{material_id.hex}{suffix}"
    max_bytes = settings.max_material_upload_mb * 1024 * 1024
    try:
        size = await save_upload_stream(file, object_key, max_bytes)
    except AppError as exc:
        if exc.code == "AUDIO_TOO_LARGE":
            raise AppError(
                "MATERIAL_TOO_LARGE",
                f"资料不能超过 {settings.max_material_upload_mb}MB",
                413,
            ) from exc
        raise
    if size == 0:
        await get_storage().delete_file(object_key)
        raise AppError("EMPTY_FILE", "不能上传空文件")

    material = CourseMaterial(
        id=material_id,
        user_id=user.id,
        course_id=course_id,
        original_name=original_name or f"资料{suffix}",
        object_key=object_key,
        content_type=expected_mime,
        size_bytes=size,
    )
    db.add(material)
    await db.commit()
    await db.refresh(material)
    # 上传成功只代表文件已保存；解析/向量化由独立任务推进。
    if await _material_parsing_enabled(db) and settings.arq_enabled:
        await enqueue_job("parse_material_task", str(material.id), str(user.id))
    return material


async def _material_parsing_enabled(db) -> bool:
    """读取资料解析开关；关闭时资料保留 uploaded，不影响下载和删除。"""
    from app.services.flags import is_enabled

    return await is_enabled(db, "material_parsing_enabled")


@router.post(
    "/materials/{material_id}/parse", response_model=MaterialOut, summary="开始或重试课件解析"
)
async def parse_material_endpoint(
    material_id: uuid.UUID,
    user: CurrentUser,
    db: DbSession,
    sync: Annotated[bool, Query(description="小文件或排障时同步解析")] = False,
):
    """解析正文、生成向量索引；扫描件等无文本资料会返回明确失败原因。"""
    material = await get_owned_or_404(db, CourseMaterial, material_id, user.id)
    await require_enabled(
        db, "material_parsing_enabled", "MATERIAL_PARSING_DISABLED", "课件解析功能暂时关闭"
    )
    if material.parse_status == "parsing":
        raise AppError("MATERIAL_PARSING", "资料正在解析，请稍后刷新", 409)
    from app.core.ratelimit import check_user_rate_limit

    await check_user_rate_limit(user.id, "material_parse", 20, 60)
    if sync or not settings.arq_enabled:
        return await parse_material(db, material_id, user.id)
    material.parse_status = "uploaded"
    material.parse_error = None
    await db.commit()
    job_id = await enqueue_job("parse_material_task", str(material_id), str(user.id))
    if not job_id:
        return await parse_material(db, material_id, user.id)
    await db.refresh(material)
    return material


@router.get("/materials/{material_id}/chunks", response_model=list[MaterialChunkOut])
async def list_material_chunks(
    material_id: uuid.UUID,
    user: CurrentUser,
    db: DbSession,
    limit: Annotated[int, Query(ge=1, le=200)] = 100,
):
    """返回已建立索引的文本块及页码，便于客户端展示解析结果和问题定位。"""
    await get_owned_or_404(db, CourseMaterial, material_id, user.id)
    return list(
        await db.scalars(
            select(MaterialChunk)
            .where(MaterialChunk.material_id == material_id, MaterialChunk.user_id == user.id)
            .order_by(MaterialChunk.chunk_index)
            .limit(limit)
        )
    )


@router.post(
    "/courses/{course_id}/qa",
    response_model=CourseQAResponse,
    summary="基于本课程课件回答并引用页码",
)
async def course_qa(course_id: uuid.UUID, data: CourseQARequest, user: CurrentUser, db: DbSession):
    """只检索本人本课程资料；无依据时明确回答不知道，不使用通用知识替代。"""
    await get_owned_or_404(db, Course, course_id, user.id)
    await require_enabled(db, "course_qa_enabled", "COURSE_QA_DISABLED", "课程答疑暂时关闭")
    from app.core.ratelimit import check_user_rate_limit

    await check_user_rate_limit(user.id, "course_qa", 15, 60)
    material_ids = data.material_ids or None
    if material_ids:
        owned = list(
            await db.scalars(
                select(CourseMaterial.id).where(
                    CourseMaterial.user_id == user.id,
                    CourseMaterial.course_id == course_id,
                    CourseMaterial.id.in_(material_ids),
                )
            )
        )
        if len(owned) != len(set(material_ids)):
            raise AppError("MATERIAL_NOT_FOUND", "包含不属于本课程的资料", 404)
    return await answer_course_question(
        db,
        user,
        course_id,
        data.question.strip(),
        [message.model_dump() for message in data.history],
        material_ids,
    )


@router.get("/materials/{material_id}/download", summary="下载课程资料")
async def download_material(material_id: uuid.UUID, user: CurrentUser, db: DbSession):
    """读取本人资料并返回原始文件名；移动端保存后交给系统应用打开。"""
    material = await get_owned_or_404(db, CourseMaterial, material_id, user.id)
    content = await get_storage().read_file(material.object_key)
    from urllib.parse import quote

    filename = quote(material.original_name)
    return Response(
        content=content,
        media_type=material.content_type,
        headers={"Content-Disposition": f"attachment; filename*=UTF-8''{filename}"},
    )


@router.delete("/materials/{material_id}", status_code=204, summary="删除课程资料")
async def delete_material(material_id: uuid.UUID, user: CurrentUser, db: DbSession):
    """删除数据库记录和实际对象，且只能删除本人资料。"""
    material = await get_owned_or_404(db, CourseMaterial, material_id, user.id)
    object_key = material.object_key
    from app.modules.material.service import delete_material_index

    await delete_material_index(db, material)
    from app.services.object_deletion import enqueue_object_deletions

    await enqueue_object_deletions(db, [object_key], user.id, commit=False)
    await db.delete(material)
    await db.commit()
    return Response(status_code=204)
