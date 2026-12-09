"""文件工具箱 HTTP 接口：任务创建、分页查询、下载与删除。"""

import uuid
from typing import Annotated
from urllib.parse import quote

from fastapi import APIRouter, BackgroundTasks, File, Form, Query, UploadFile
from fastapi.responses import Response

from app.core.config import settings
from app.core.deps import CurrentUser, DbSession, PageParams, get_owned_or_404
from app.core.errors import AppError
from app.core.ratelimit import check_user_rate_limit
from app.core.time import now_utc
from app.modules.file_tool import service
from app.schemas.file_tool import FileJobListOut, FileJobOut
from app.services.queue import enqueue_job
from app.services.storage import get_storage

router = APIRouter(prefix="/file-tools", tags=["文件工具"])


@router.post(
    "/jobs",
    response_model=FileJobOut,
    status_code=201,
    summary="创建文件处理任务",
)
async def create_file_job(
    user: CurrentUser,
    db: DbSession,
    background_tasks: BackgroundTasks,
    operation: Annotated[str, Form(description="image_to_pdf/pdf_merge/pdf_split/ocr")],
    files: Annotated[list[UploadFile] | None, File(description="一个或多个待处理文件")] = None,
    options: Annotated[str | None, Form(description='JSON 字符串，例如 {"pages":"1-3,5"}')] = None,
    client_job_id: Annotated[str | None, Form(description="客户端幂等键，最长 120 字符")] = None,
):
    """上传输入并创建异步任务；ARQ 未启用时测试环境保留 queued 供显式执行。"""
    await check_user_rate_limit(user.id, "file_tool_create", 20, 60)
    job = await service.create_job(db, user.id, operation, files or [], options, client_job_id)

    # 已结束或已失败的幂等重试不重复入队；仍在排队的任务允许补偿入队，Worker 自身幂等。
    if job.status == "queued":
        if settings.arq_enabled:
            queue_job_id = await enqueue_job("process_file_job", str(job.id))
            if not queue_job_id:
                await service.mark_queue_unavailable(db, job)
                raise AppError(
                    "FILE_QUEUE_UNAVAILABLE",
                    "文件处理队列暂时不可用，任务未执行，请稍后重新创建",
                    503,
                )
        elif settings.app_env == "development":
            # 本地无 Redis 时在响应结束后执行，仍先返回 queued，不在请求内同步处理。
            from app.workers.file_tasks import process_file_job

            background_tasks.add_task(process_file_job, None, str(job.id))
        elif settings.app_env != "test":
            # 生产/预发布不能在队列关闭时返回一个永远不会执行的 queued 任务。
            await service.mark_queue_unavailable(db, job)
            raise AppError(
                "FILE_QUEUE_UNAVAILABLE",
                "文件处理队列未启用，任务未执行，请稍后重试",
                503,
            )
        # test 环境保留 queued，由测试显式调用 process_file_job 验证处理过程。
    return job


@router.get("/jobs", response_model=FileJobListOut, summary="分页查询本人文件任务")
async def list_file_jobs(
    user: CurrentUser,
    db: DbSession,
    page: PageParams,
    status: Annotated[str | None, Query(description="queued/processing/succeeded/failed")] = None,
    operation: Annotated[str | None, Query(description="按操作类型筛选")] = None,
):
    """按创建时间倒序返回任务，不包含输入/结果对象键和 OCR 全文。"""
    items, total = await service.list_jobs(
        db,
        user.id,
        status=status,
        operation=operation,
        limit=page.page_size,
        offset=page.offset,
    )
    return {
        "items": items,
        "meta": {"page": page.page, "page_size": page.page_size, "total": total},
    }


@router.get("/jobs/{job_id}", response_model=FileJobOut, summary="查询文件任务详情")
async def get_file_job(job_id: uuid.UUID, user: CurrentUser, db: DbSession):
    """查询本人任务状态、页数、错误码和结果元数据。"""
    return await service.get_owned_job(db, user.id, job_id)


@router.get("/jobs/{job_id}/download", summary="下载任务结果")
async def download_file_job(job_id: uuid.UUID, user: CurrentUser, db: DbSession):
    """从受控存储读取本人结果，不暴露本地路径或对象键。"""
    content, filename, content_type = await service.read_result(db, user.id, job_id)
    encoded_name = quote(filename)
    return Response(
        content=content,
        media_type=content_type,
        headers={"Content-Disposition": f"attachment; filename*=UTF-8''{encoded_name}"},
    )


@router.post("/jobs/{job_id}/import-material", summary="将结果加入课程资料")
async def import_job_result_to_material(
    job_id: uuid.UUID,
    course_id: uuid.UUID,
    user: CurrentUser,
    db: DbSession,
):
    """把成功结果复制为课程资料；复制后与临时文件任务生命周期分离。"""
    from pathlib import Path

    from app.models.academic import Course
    from app.models.material import CourseMaterial

    await get_owned_or_404(db, Course, course_id, user.id)
    job = await service.get_owned_job(db, user.id, job_id)
    if job.status != "succeeded" or not job.result_key:
        raise AppError("FILE_RESULT_NOT_READY", "只有成功生成的文件可以加入课程资料", 409)
    if job.expires_at is not None and job.expires_at <= now_utc():
        raise AppError("FILE_RESULT_EXPIRED", "文件结果已过期，请重新处理", 410)
    suffix = Path(job.result_name or "").suffix.lower()
    allowed = {".pdf": "application/pdf", ".txt": "text/plain"}
    if suffix not in allowed:
        raise AppError("FILE_RESULT_NOT_IMPORTABLE", "仅支持导入 PDF 或文本结果", 422)
    content, _, _ = await service.read_result(db, user.id, job_id)
    material_id = uuid.uuid4()
    object_key = f"materials/{user.id}/{course_id}/{material_id.hex}{suffix}"
    source_path = None
    try:
        import tempfile

        with tempfile.NamedTemporaryFile(delete=False) as temp:
            temp.write(content)
            source_path = Path(temp.name)
        await get_storage().save_file(object_key, source_path, allowed[suffix])
    finally:
        if source_path is not None:
            source_path.unlink(missing_ok=True)
    material = CourseMaterial(
        id=material_id,
        user_id=user.id,
        course_id=course_id,
        original_name=job.result_name or f"文件工具结果{suffix}",
        object_key=object_key,
        content_type=allowed[suffix],
        size_bytes=len(content),
    )
    db.add(material)
    await db.commit()
    await db.refresh(material)
    if settings.arq_enabled:
        from app.services.queue import enqueue_job

        await enqueue_job("parse_material_task", str(material.id), str(user.id))
    return {
        "material_id": str(material.id),
        "parse_status": material.parse_status,
        "message": "已加入课程资料，解析将按现有流程进行",
    }


@router.delete("/jobs/{job_id}", status_code=204, summary="删除文件任务")
async def delete_file_job(job_id: uuid.UUID, user: CurrentUser, db: DbSession):
    """删除任务记录，输入和结果对象进入可靠删除队列；处理中的任务暂不可删。"""
    await service.delete_job(db, user.id, job_id)
    return Response(status_code=204)
