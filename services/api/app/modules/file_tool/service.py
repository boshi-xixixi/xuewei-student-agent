"""文件工具箱的校验、上传、查询、下载与过期清理业务规则。"""

import io
import json
import uuid
from dataclasses import dataclass
from datetime import timedelta
from pathlib import Path
from typing import Any

from fastapi import UploadFile
from sqlalchemy import func, or_, select
from sqlalchemy.exc import IntegrityError

from app.core.errors import AppError
from app.core.time import now_utc
from app.models.file_tool import FileJob
from app.services.object_deletion import enqueue_object_deletions
from app.services.storage import get_storage

# 结果默认保留 24 小时；过期后只清除对象键，任务元数据仍供用户查看。
RESULT_RETENTION = timedelta(hours=24)

_IMAGE_MIME = {
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
}
_PDF_MIME = "application/pdf"
_ALLOWED_MIME = {**_IMAGE_MIME, ".pdf": _PDF_MIME}
_IMAGE_FORMATS = {".png": "PNG", ".jpg": "JPEG", ".jpeg": "JPEG", ".webp": "WEBP"}

# 各类操作的输入数量、大小和页数边界，避免一次任务耗尽 Worker 内存。
_RULES: dict[str, dict[str, Any]] = {
    "image_to_pdf": {
        "min_files": 1,
        "max_files": 20,
        "extensions": set(_IMAGE_MIME),
        "max_file_bytes": 15 * 1024 * 1024,
        "max_total_bytes": 50 * 1024 * 1024,
    },
    "pdf_merge": {
        "min_files": 2,
        "max_files": 10,
        "extensions": {".pdf"},
        "max_file_bytes": 50 * 1024 * 1024,
        "max_total_bytes": 100 * 1024 * 1024,
        "max_pdf_pages": 100,
        "max_total_pages": 300,
    },
    "pdf_split": {
        "min_files": 1,
        "max_files": 1,
        "extensions": {".pdf"},
        "max_file_bytes": 50 * 1024 * 1024,
        "max_total_bytes": 50 * 1024 * 1024,
        "max_pdf_pages": 100,
    },
    "ocr": {
        "min_files": 1,
        "max_files": 1,
        "extensions": {*_IMAGE_MIME, ".pdf"},
        "max_file_bytes": 50 * 1024 * 1024,
        "max_total_bytes": 50 * 1024 * 1024,
        "max_pdf_pages": 50,
    },
}


@dataclass(slots=True)
class ValidatedUpload:
    """已通过类型和内容校验的上传文件，仅在本次请求内使用。"""

    suffix: str
    content_type: str
    content: bytes
    page_count: int | None = None


def _operation_rule(operation: str) -> dict[str, Any]:
    """返回操作对应的限制；未知操作使用稳定错误码拒绝。"""
    rule = _RULES.get(operation)
    if rule is None:
        raise AppError(
            "FILE_OPERATION_UNSUPPORTED",
            "不支持的文件操作，可选 image_to_pdf、pdf_merge、pdf_split、ocr",
            422,
        )
    return rule


def parse_page_selection(value: Any, total_pages: int | None = None) -> list[int]:
    """解析并校验“1-3,5”形式的页码，返回按输入顺序排列的页码列表。"""
    if not isinstance(value, str) or not value.strip():
        raise AppError("FILE_PAGES_REQUIRED", "PDF 拆分必须提供 pages 页码范围", 422)
    if len(value) > 500:
        raise AppError("FILE_PAGES_INVALID", "页码范围过长", 422)
    selected: list[int] = []
    seen: set[int] = set()
    for raw_part in value.split(","):
        part = raw_part.strip()
        if not part:
            raise AppError("FILE_PAGES_INVALID", "页码范围中不能有空项", 422)
        bounds = part.split("-")
        if len(bounds) > 2 or any(not item.isdigit() for item in bounds):
            raise AppError("FILE_PAGES_INVALID", "页码格式应为 1-3,5 这样的正整数或范围", 422)
        start = int(bounds[0])
        end = int(bounds[-1])
        if start < 1 or end < 1 or start > end:
            raise AppError("FILE_PAGES_INVALID", "页码必须从 1 开始，且范围起点不能大于终点", 422)
        if total_pages is not None and end > total_pages:
            raise AppError(
                "FILE_PAGES_OUT_OF_RANGE",
                f"页码超出 PDF 总页数 {total_pages}",
                422,
                {"page_count": total_pages, "requested_end": end},
            )
        # 在展开范围前限制宽度，避免“1-999999999”这类输入耗尽内存。
        if end - start + 1 > 100 or len(selected) + end - start + 1 > 100:
            raise AppError("FILE_PAGES_LIMIT", "一次最多选择 100 页", 422)
        for page_number in range(start, end + 1):
            if page_number in seen:
                raise AppError("FILE_PAGES_DUPLICATED", f"页码 {page_number} 重复", 422)
            seen.add(page_number)
            selected.append(page_number)
    if not selected:
        raise AppError("FILE_PAGES_REQUIRED", "至少选择一页", 422)
    if len(selected) > 100:
        raise AppError("FILE_PAGES_LIMIT", "一次最多拆分 100 页", 422)
    return selected


def parse_options(operation: str, raw_options: str | None) -> dict[str, Any]:
    """解析 multipart 中的 options JSON；只接受当前操作明确支持的键。"""
    _operation_rule(operation)
    if not raw_options or not raw_options.strip():
        data: dict[str, Any] = {}
    else:
        try:
            parsed = json.loads(raw_options)
        except (json.JSONDecodeError, TypeError) as exc:
            raise AppError("FILE_OPTIONS_INVALID", "options 必须是合法的 JSON 对象", 422) from exc
        if not isinstance(parsed, dict):
            raise AppError("FILE_OPTIONS_INVALID", "options 必须是 JSON 对象", 422)
        data = parsed
    allowed = {"pages"} if operation == "pdf_split" else set()
    unknown = set(data) - allowed
    if unknown:
        raise AppError(
            "FILE_OPTIONS_INVALID", f"options 包含不支持的字段：{', '.join(sorted(unknown))}", 422
        )
    if operation == "pdf_split":
        # 先做语法校验；读取 PDF 得到总页数后还会校验上界。
        parse_page_selection(data.get("pages"))
    return data


async def _read_limited(upload: UploadFile, max_bytes: int) -> bytes:
    """分块读取上传文件并限制单文件大小，避免超大文件一次性进入内存。"""
    chunks: list[bytes] = []
    total = 0
    while chunk := await upload.read(1024 * 1024):
        total += len(chunk)
        if total > max_bytes:
            raise AppError("FILE_TOO_LARGE", f"单个文件不能超过 {max_bytes // 1024 // 1024}MB", 413)
        chunks.append(chunk)
    if total == 0:
        raise AppError("FILE_EMPTY", "上传文件不能为空", 422)
    return b"".join(chunks)


def inspect_pdf(content: bytes) -> int:
    """读取 PDF 页数并拒绝损坏、加密或空 PDF；pypdf 异常统一转换为业务错误。"""
    from pypdf import PdfReader

    try:
        reader = PdfReader(io.BytesIO(content), strict=False)
        if reader.is_encrypted:
            raise AppError("PDF_ENCRYPTED", "加密 PDF 无法处理，请先解除密码", 422)
        page_count = len(reader.pages)
    except AppError:
        raise
    except Exception as exc:
        raise AppError("PDF_INVALID", "PDF 文件损坏或格式不正确，无法读取", 422) from exc
    if page_count < 1:
        raise AppError("PDF_INVALID", "PDF 没有可处理的页面", 422)
    return page_count


def _validate_image(content: bytes, expected_format: str) -> None:
    """使用 Pillow 完整识别图片格式并限制像素量，拒绝伪造扩展名和超大像素图。"""
    from PIL import Image, UnidentifiedImageError

    try:
        with Image.open(io.BytesIO(content)) as image:
            if image.format != expected_format:
                raise AppError("FILE_CONTENT_MISMATCH", "图片真实格式与扩展名不一致", 422)
            width, height = image.size
            if width < 1 or height < 1 or width * height > 40_000_000:
                raise AppError("IMAGE_INVALID", "图片像素无效或超过 4000 万像素限制", 422)
            image.verify()
    except AppError:
        raise
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError) as exc:
        raise AppError("IMAGE_INVALID", "图片文件损坏或格式不正确", 422) from exc


async def validate_uploads(operation: str, files: list[UploadFile]) -> list[ValidatedUpload]:
    """按操作校验文件数量、扩展名、MIME、大小、PDF 页数和图片真实性。"""
    rule = _operation_rule(operation)
    if len(files) < rule["min_files"] or len(files) > rule["max_files"]:
        if rule["min_files"] == rule["max_files"] == 1:
            message = "该操作只能上传 1 个文件"
        else:
            message = f"该操作需要 {rule['min_files']}–{rule['max_files']} 个文件"
        raise AppError("FILE_COUNT_INVALID", message, 422)

    validated: list[ValidatedUpload] = []
    total_size = 0
    total_pdf_pages = 0
    for index, upload in enumerate(files, start=1):
        original_name = Path(upload.filename or "").name
        suffix = Path(original_name).suffix.lower()
        if suffix not in rule["extensions"]:
            raise AppError(
                "FILE_TYPE_NOT_ALLOWED", f"第 {index} 个文件的类型 {suffix or '未知'} 不受支持", 415
            )
        expected_mime = _ALLOWED_MIME[suffix]
        # 部分 Android/iOS 文件选择器会使用 octet-stream，因此仅拒绝明显不符的 MIME。
        if upload.content_type and upload.content_type not in {
            expected_mime,
            "application/octet-stream",
        }:
            raise AppError(
                "FILE_MIME_MISMATCH", f"第 {index} 个文件的 MIME 类型与扩展名不一致", 415
            )
        content = await _read_limited(upload, rule["max_file_bytes"])
        total_size += len(content)
        if total_size > rule["max_total_bytes"]:
            raise AppError(
                "FILE_TOTAL_TOO_LARGE",
                f"文件总大小不能超过 {rule['max_total_bytes'] // 1024 // 1024}MB",
                413,
            )

        page_count = None
        if suffix == ".pdf":
            page_count = inspect_pdf(content)
            max_pages = rule.get("max_pdf_pages")
            if max_pages and page_count > max_pages:
                raise AppError(
                    "PDF_PAGE_LIMIT",
                    f"单个 PDF 最多 {max_pages} 页，当前为 {page_count} 页",
                    422,
                    {"page_count": page_count, "max_pages": max_pages},
                )
            total_pdf_pages += page_count
        else:
            import asyncio

            await asyncio.to_thread(_validate_image, content, _IMAGE_FORMATS[suffix])
        validated.append(ValidatedUpload(suffix, expected_mime, content, page_count))

    if total_pdf_pages > rule.get("max_total_pages", 300):
        raise AppError("PDF_TOTAL_PAGE_LIMIT", "合并后的总页数不能超过 300 页", 422)
    return validated


def validate_options_against_pdf(
    operation: str, options: dict[str, Any], files: list[ValidatedUpload]
) -> None:
    """在 PDF 页数已知后校验拆分上界，避免重复解析同一份 PDF。"""
    if operation != "pdf_split":
        return
    parse_page_selection(options.get("pages"), files[0].page_count)


async def _save_inputs(
    db, user_id: uuid.UUID, job_id: uuid.UUID, files: list[ValidatedUpload]
) -> list[str]:
    """把已校验输入写入服务端生成的对象键；失败时把已写对象加入删除队列。"""
    import tempfile

    storage = get_storage()
    object_keys: list[str] = []
    try:
        with tempfile.TemporaryDirectory(prefix="xuewei-file-input-") as temp_dir:
            root = Path(temp_dir)
            for index, item in enumerate(files):
                object_key = f"file-tools/{user_id}/{job_id}/inputs/{index:02d}{item.suffix}"
                source_path = root / f"input-{index}{item.suffix}"
                source_path.write_bytes(item.content)
                await storage.save_file(object_key, source_path, item.content_type)
                object_keys.append(object_key)
    except Exception as exc:
        # 任务行尚未创建，先把已写对象持久化到删除队列，避免存储孤儿。
        if object_keys:
            await enqueue_object_deletions(db, object_keys, user_id, commit=True)
        raise AppError("FILE_STORAGE_UNAVAILABLE", "文件保存失败，请稍后重试", 503) from exc
    return object_keys


async def create_job(
    db,
    user_id: uuid.UUID,
    operation: str,
    files: list[UploadFile],
    raw_options: str | None,
    client_job_id: str | None,
) -> FileJob:
    """幂等创建任务：先查重，再校验/保存输入，最后提交 queued 任务记录。"""
    if client_job_id is not None:
        client_job_id = client_job_id.strip()
        if not client_job_id or len(client_job_id) > 120:
            raise AppError("FILE_CLIENT_JOB_ID_INVALID", "client_job_id 长度应为 1–120", 422)
        existing = await _find_client_job(db, user_id, client_job_id)
        if existing is not None:
            return _ensure_same_operation(existing, operation)

    options = parse_options(operation, raw_options)
    validated_files = await validate_uploads(operation, files)
    validate_options_against_pdf(operation, options, validated_files)

    job_id = uuid.uuid4()
    input_keys = await _save_inputs(db, user_id, job_id, validated_files)
    current_time = now_utc()
    job = FileJob(
        id=job_id,
        user_id=user_id,
        client_job_id=client_job_id,
        operation=operation,
        status="queued",
        input_keys=input_keys,
        options=options,
        expires_at=current_time + RESULT_RETENTION,
    )
    db.add(job)
    try:
        await db.commit()
    except IntegrityError as exc:
        # 并发相同 client_job_id 时唯一约束兜底；本次新上传的输入成为孤儿，需排队删除。
        await db.rollback()
        await enqueue_object_deletions(db, input_keys, user_id, commit=True)
        if client_job_id:
            existing = await _find_client_job(db, user_id, client_job_id)
            if existing is not None:
                return _ensure_same_operation(existing, operation)
        raise AppError("FILE_JOB_CREATE_CONFLICT", "任务创建冲突，请重试", 409) from exc
    await db.refresh(job)
    return job


async def _find_client_job(db, user_id: uuid.UUID, client_job_id: str) -> FileJob | None:
    """按用户和客户端幂等键查询已有任务。"""
    return await db.scalar(
        select(FileJob)
        .where(FileJob.user_id == user_id, FileJob.client_job_id == client_job_id)
        .execution_options(populate_existing=True)
    )


def _ensure_same_operation(job: FileJob, operation: str) -> FileJob:
    """同一幂等键若对应不同操作，拒绝返回另一个任务，避免客户端误用结果。"""
    if job.operation != operation:
        raise AppError(
            "FILE_JOB_IDEMPOTENCY_CONFLICT",
            "相同 client_job_id 已用于其他文件操作",
            409,
        )
    return job


async def mark_queue_unavailable(db, job: FileJob) -> None:
    """入队失败时把任务置为 failed，避免任务永远停留在 queued 形成假成功。"""
    current_time = now_utc()
    job.status = "failed"
    job.error_code = "FILE_QUEUE_UNAVAILABLE"
    job.error_message = "文件处理队列暂时不可用，任务未开始执行，请重新创建"
    job.finished_at = current_time
    await db.commit()


async def get_owned_job(db, user_id: uuid.UUID, job_id: uuid.UUID) -> FileJob:
    """按任务 ID 和 user_id 读取；他人任务与不存在统一返回 404。"""
    job = await db.get(FileJob, job_id, populate_existing=True)
    if job is None or job.user_id != user_id:
        raise AppError("FILE_JOB_NOT_FOUND", "文件任务不存在", 404)
    return job


async def list_jobs(
    db,
    user_id: uuid.UUID,
    *,
    status: str | None,
    operation: str | None,
    limit: int,
    offset: int,
) -> tuple[list[FileJob], int]:
    """分页返回本人任务并按创建时间倒序；总数用于客户端分页。"""
    conditions = [FileJob.user_id == user_id]
    if status:
        if status not in _STATUSES:
            raise AppError("FILE_STATUS_INVALID", "任务状态筛选值不受支持", 422)
        conditions.append(FileJob.status == status)
    if operation:
        _operation_rule(operation)
        conditions.append(FileJob.operation == operation)
    total = await db.scalar(select(func.count()).select_from(FileJob).where(*conditions)) or 0
    items = list(
        await db.scalars(
            select(FileJob)
            .where(*conditions)
            .order_by(FileJob.created_at.desc(), FileJob.id.desc())
            .limit(limit)
            .offset(offset)
            .execution_options(populate_existing=True)
        )
    )
    return items, int(total)


_STATUSES = {"queued", "processing", "succeeded", "failed"}


async def delete_job(db, user_id: uuid.UUID, job_id: uuid.UUID) -> None:
    """删除任务元数据，并把全部输入/结果对象交给可靠删除队列。"""
    job = await get_owned_job(db, user_id, job_id)
    if job.status == "processing":
        raise AppError("FILE_JOB_PROCESSING", "任务正在处理，请完成后再删除", 409)
    object_keys = [*job.input_keys]
    if job.result_key:
        object_keys.append(job.result_key)
    await enqueue_object_deletions(db, object_keys, user_id, commit=False)
    await db.delete(job)
    await db.commit()


async def read_result(db, user_id: uuid.UUID, job_id: uuid.UUID) -> tuple[bytes, str, str]:
    """读取本人任务结果；未完成、失败、过期或对象缺失均返回明确错误。"""
    job = await get_owned_job(db, user_id, job_id)
    if job.expires_at is not None and job.expires_at <= now_utc():
        raise AppError("FILE_RESULT_EXPIRED", "结果已超过 24 小时保留期，请重新创建任务", 410)
    if job.status != "succeeded" or not job.result_key:
        raise AppError("FILE_RESULT_NOT_READY", "任务尚未生成可下载结果", 409)
    try:
        content = await get_storage().read_file(job.result_key)
    except FileNotFoundError as exc:
        raise AppError("FILE_RESULT_MISSING", "结果文件已不存在，请重新创建任务", 410) from exc
    content_type = job.result_content_type or "application/octet-stream"
    return content, job.result_name or "result", content_type


async def cleanup_expired_jobs(db, limit: int = 100) -> dict[str, int]:
    """清理过期任务的输入和结果对象键；正在处理的任务不在此批清理。"""
    current_time = now_utc()
    has_objects = or_(
        FileJob.result_key.is_not(None),
        func.jsonb_array_length(FileJob.input_keys) > 0,
    )
    jobs = list(
        await db.scalars(
            select(FileJob)
            .where(
                FileJob.expires_at <= current_time,
                FileJob.status != "processing",
                has_objects,
            )
            .order_by(FileJob.expires_at)
            .limit(limit)
        )
    )
    object_count = 0
    for job in jobs:
        keys = [*job.input_keys]
        if job.result_key:
            keys.append(job.result_key)
        object_count += await enqueue_object_deletions(db, keys, job.user_id, commit=False)
        job.input_keys = []
        if job.result_key:
            job.result_key = None
            job.result_name = None
            job.result_content_type = None
            if job.status == "succeeded":
                job.error_code = "FILE_RESULT_EXPIRED"
                job.error_message = "结果已超过保留期并清理，请重新创建任务"
        if job.status == "queued":
            job.status = "failed"
            job.error_code = "FILE_JOB_EXPIRED"
            job.error_message = "任务排队超时，已取消，请重新创建"
            job.finished_at = current_time
    await db.commit()
    return {"jobs": len(jobs), "objects": object_count}
