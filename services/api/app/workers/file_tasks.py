"""文件工具箱 ARQ 任务：图片转 PDF、PDF 合并/拆分与 OCR。

主 Agent 可将 process_file_job、cleanup_expired_file_jobs 注册进 WorkerSettings；
本模块不修改现有 Worker 入口，避免与其他并行任务冲突。
"""

import asyncio
import io
import tempfile
import uuid
from datetime import UTC, timedelta
from pathlib import Path
from typing import Any

import structlog

from app.core.database import SessionFactory
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.file_tool import FileJob
from app.modules.file_tool import service
from app.services.object_deletion import enqueue_object_deletions
from app.services.storage import get_storage

logger = structlog.get_logger(__name__)

# 超过该时长仍处于 processing 才允许补偿执行，避免 ARQ 重复投递并发处理同一文件。
_PROCESSING_STALE_AFTER = timedelta(minutes=10)


def _flatten_pdf_pages(content: bytes) -> list[Any]:
    """读取 PDF 全部页对象，供合并和按选择复制使用。"""
    from pypdf import PdfReader

    try:
        reader = PdfReader(io.BytesIO(content), strict=False)
        if reader.is_encrypted:
            raise AppError("PDF_ENCRYPTED", "加密 PDF 无法处理，请先解除密码", 422)
        return list(reader.pages)
    except AppError:
        raise
    except Exception as exc:
        raise AppError("PDF_INVALID", "PDF 文件损坏，无法继续处理", 422) from exc


def _images_to_pdf(contents: list[bytes]) -> tuple[bytes, int]:
    """把多张图片按输入顺序转换为一个 PDF，透明区域铺白以避免黑底。"""
    from PIL import Image, ImageOps

    images = []
    try:
        for content in contents:
            try:
                image = Image.open(io.BytesIO(content))
                image = ImageOps.exif_transpose(image)
                if image.mode in {"RGBA", "LA"} or "transparency" in image.info:
                    rgba = image.convert("RGBA")
                    background = Image.new("RGB", rgba.size, "white")
                    background.paste(rgba, mask=rgba.getchannel("A"))
                    image = background
                else:
                    image = image.convert("RGB")
            except Exception as exc:
                raise AppError("IMAGE_INVALID", "图片损坏或无法解码，请重新上传", 422) from exc
            images.append(image)

        output = io.BytesIO()
        first, rest = images[0], images[1:]
        first.save(output, format="PDF", save_all=True, append_images=rest, resolution=150.0)
        return output.getvalue(), len(images)
    finally:
        for image in images:
            image.close()


def _merge_pdfs(contents: list[bytes]) -> tuple[bytes, int]:
    """按上传顺序合并多个 PDF，并返回合并后的总页数。"""
    from pypdf import PdfWriter

    writer = PdfWriter()
    try:
        total_pages = 0
        for content in contents:
            pages = _flatten_pdf_pages(content)
            for page in pages:
                writer.add_page(page)
            total_pages += len(pages)
        output = io.BytesIO()
        writer.write(output)
        return output.getvalue(), total_pages
    finally:
        writer.close()


def _split_pdf(content: bytes, options: dict[str, Any]) -> tuple[bytes, int]:
    """按已校验的页码顺序拆分/提取页面到一个新 PDF。"""
    from pypdf import PdfWriter

    pages = _flatten_pdf_pages(content)
    selected = service.parse_page_selection(options.get("pages"), len(pages))
    writer = PdfWriter()
    try:
        for page_number in selected:
            writer.add_page(pages[page_number - 1])
        output = io.BytesIO()
        writer.write(output)
        return output.getvalue(), len(selected)
    finally:
        writer.close()


def _render_sync_result(
    operation: str, contents: list[bytes], options: dict[str, Any]
) -> tuple[bytes, int, str, str, str]:
    """在线程中执行 CPU 密集型文件处理，返回内容、页数、后缀、MIME 和文件名。"""
    if operation == "image_to_pdf":
        data, page_count = _images_to_pdf(contents)
        return data, page_count, ".pdf", "application/pdf", "images.pdf"
    if operation == "pdf_merge":
        data, page_count = _merge_pdfs(contents)
        return data, page_count, ".pdf", "application/pdf", "merged.pdf"
    if operation == "pdf_split":
        data, page_count = _split_pdf(contents[0], options)
        return data, page_count, ".pdf", "application/pdf", "split.pdf"
    raise AppError("FILE_OPERATION_UNSUPPORTED", "不支持的文件处理操作", 422)


def _ocr_text(pages: list[dict[str, Any]]) -> str:
    """把 OCR 页结构转换为带页码的纯文本，不补写模型未识别的内容。"""
    lines = ["学委 OCR 识别结果", ""]
    for page in pages:
        lines.extend([f"## 第 {page['page']} 页", "", str(page.get("text") or "").strip(), ""])
    return "\n".join(lines).strip() + "\n"


async def _run_ocr(content: bytes, suffix: str) -> tuple[bytes, int, str, str, str]:
    """复用课件 OCR 服务识别图片或扫描 PDF，并生成可下载的 UTF-8 文本。"""
    from app.modules.material.ocr import recognize_image_ocr, recognize_scanned_pdf

    if suffix == ".pdf":
        pages = await recognize_scanned_pdf(content)
    else:
        content_type = {
            ".png": "image/png",
            ".jpg": "image/jpeg",
            ".jpeg": "image/jpeg",
            ".webp": "image/webp",
        }[suffix]
        pages = await recognize_image_ocr(content, content_type)
    if not pages or not any(str(page.get("text") or "").strip() for page in pages):
        raise AppError("OCR_EMPTY", "没有识别到任何文字，未生成空白结果", 422)
    text = _ocr_text(pages)
    return (
        text.encode("utf-8"),
        len(pages),
        ".txt",
        "text/plain; charset=utf-8",
        "ocr-result.txt",
    )


async def _save_result(
    user_id: uuid.UUID, job_id: uuid.UUID, data: bytes, suffix: str, content_type: str
) -> str:
    """把结果写入服务端确定的对象键；同一任务重试会覆盖同一结果。"""
    result_key = f"file-tools/{user_id}/{job_id}/result/result{suffix}"
    with tempfile.TemporaryDirectory(prefix="xuewei-file-result-") as temp_dir:
        source_path = Path(temp_dir) / f"result{suffix}"
        source_path.write_bytes(data)
        await get_storage().save_file(result_key, source_path, content_type)
    return result_key


async def _mark_failed(db, job: FileJob, code: str, message: str, result_key: str | None) -> None:
    """持久化稳定失败码；若已写入过结果，则同时排队删除，避免下载到假结果。"""
    job_id, user_id = job.id, job.user_id
    await db.rollback()
    current = await db.get(FileJob, job_id)
    if current is None:
        return
    if result_key:
        await enqueue_object_deletions(db, [result_key], user_id, commit=False)
    current.status = "failed"
    current.error_code = code[:80]
    current.error_message = message[:500]
    current.result_key = None
    current.result_name = None
    current.result_content_type = None
    current.finished_at = now_utc()
    await db.commit()


async def process_file_job(ctx, job_id: str) -> dict[str, Any]:
    """执行一个文件任务；成功或业务失败均返回结构化状态，重复执行不重复产出。"""
    try:
        parsed_job_id = uuid.UUID(job_id)
    except (ValueError, TypeError):
        return {"status": "rejected", "code": "FILE_JOB_ID_INVALID"}

    async with SessionFactory() as db:
        # 行锁让并发投递串行检查状态，避免两个 Worker 同时处理同一排队任务。
        job = await db.get(FileJob, parsed_job_id, with_for_update=True)
        if job is None:
            return {"status": "rejected", "code": "FILE_JOB_NOT_FOUND"}
        if job.status in {"succeeded", "failed"}:
            return {"status": "ignored", "job_status": job.status}
        if job.status == "processing" and job.started_at:
            started_at = job.started_at
            if started_at.tzinfo is None:
                started_at = started_at.replace(tzinfo=UTC)
            if now_utc() - started_at < _PROCESSING_STALE_AFTER:
                return {"status": "ignored", "job_status": "processing"}

        job.status = "processing"
        job.started_at = now_utc()
        job.finished_at = None
        job.error_code = None
        job.error_message = None
        job.result_key = None
        await db.commit()

        result_key: str | None = None
        try:
            storage = get_storage()
            contents = [await storage.read_file(key) for key in job.input_keys]
            if not contents:
                raise AppError("FILE_INPUT_MISSING", "任务没有可处理的输入文件", 422)
            suffix = Path(job.input_keys[0]).suffix.lower()
            if job.operation == "ocr":
                data, page_count, result_suffix, content_type, result_name = await _run_ocr(
                    contents[0], suffix
                )
            else:
                (
                    data,
                    page_count,
                    result_suffix,
                    content_type,
                    result_name,
                ) = await asyncio.to_thread(
                    _render_sync_result, job.operation, contents, job.options
                )

            result_key = f"file-tools/{job.user_id}/{job.id}/result/result{result_suffix}"
            await _save_result(job.user_id, job.id, data, result_suffix, content_type)
            job.status = "succeeded"
            job.result_key = result_key
            job.result_name = result_name
            job.result_content_type = content_type
            job.page_count = page_count
            job.error_code = None
            job.error_message = None
            job.finished_at = now_utc()
            job.expires_at = job.finished_at + service.RESULT_RETENTION
            await db.commit()
            return {"status": "succeeded", "job_id": str(job.id), "page_count": page_count}
        except AppError as exc:
            logger.info("file_job_rejected", job_id=str(job.id), code=exc.code)
            await _mark_failed(db, job, exc.code, exc.message, result_key)
            return {"status": "failed", "code": exc.code}
        except FileNotFoundError:
            await _mark_failed(
                db, job, "FILE_INPUT_MISSING", "输入文件已丢失，请重新上传并创建任务", result_key
            )
            return {"status": "failed", "code": "FILE_INPUT_MISSING"}
        except Exception as exc:
            logger.exception("file_job_failed", job_id=str(job.id), error_type=type(exc).__name__)
            await _mark_failed(
                db,
                job,
                "FILE_PROCESSING_FAILED",
                "文件处理失败，请确认文件未损坏或稍后重试",
                result_key,
            )
            return {"status": "failed", "code": "FILE_PROCESSING_FAILED"}


async def cleanup_expired_file_jobs(ctx=None, limit: int = 100) -> dict[str, int]:
    """清理过期文件对象键并保留任务状态；建议由 Worker 每日定时调用。"""
    async with SessionFactory() as db:
        return await service.cleanup_expired_jobs(db, limit=limit)
