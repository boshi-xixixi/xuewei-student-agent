"""课件 OCR：视觉模型图片识别与扫描 PDF 逐页渲染。"""

import asyncio
import io
import re
import tempfile
from pathlib import Path

from app.core.errors import AppError


async def recognize_image_ocr(content: bytes, content_type: str) -> list[dict]:
    """识别一张图片中的全部可见文字；返回单页结构，不补充图中没有的内容。"""
    from app.modules.ai.vision import recognize_image_json

    parsed = await recognize_image_json(
        content,
        content_type,
        "你是严谨的课件 OCR 引擎，只输出图片中真实可见的文字，不总结、不补充。",
        '请识别图片中的全部文字，保留标题、公式说明和条目顺序。只返回 JSON：{"text":"..."}。',
    )
    text = str(parsed.get("text") or "").strip()
    if not text:
        raise AppError("OCR_EMPTY", "图片中没有识别到文字", 422)
    return [{"page": 1, "text": text, "heading": None}]


async def recognize_scanned_pdf(content: bytes) -> list[dict]:
    """用 pdftoppm 将无文本层 PDF 渲染为 PNG，再逐页 OCR，保留页码。"""
    if not await _command_exists("pdftoppm"):
        raise AppError(
            "OCR_ENGINE_NOT_AVAILABLE", "服务器缺少 PDF 渲染组件 pdftoppm，请联系管理员安装", 503
        )
    from pypdf import PdfReader

    try:
        page_count = len(PdfReader(io.BytesIO(content)).pages)
    except Exception as exc:
        raise AppError("PDF_INVALID", "PDF 文件损坏或已加密，无法读取", 422) from exc
    if page_count > 50:
        raise AppError("OCR_PAGE_LIMIT", "扫描 PDF 最多支持 50 页，请拆分后重试", 422)

    pages = []
    with tempfile.TemporaryDirectory(prefix="xuewei-ocr-") as temp_dir:
        root = Path(temp_dir)
        pdf_path = root / "scan.pdf"
        pdf_path.write_bytes(content)
        process = await asyncio.create_subprocess_exec(
            "pdftoppm",
            "-png",
            "-r",
            "150",
            "-f",
            "1",
            "-l",
            "50",
            str(pdf_path),
            str(root / "page"),
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        _, stderr = await process.communicate()
        if process.returncode != 0:
            detail = stderr.decode("utf-8", "replace")[-300:]
            raise AppError("PDF_RENDER_FAILED", f"PDF 渲染失败：{detail}", 422)

        def page_number(path: Path) -> int:
            """从 pdftoppm 文件名提取数字，保证第 2 页排在第 10 页前。"""
            match = re.search(r"(\d+)$", path.stem)
            return int(match.group(1)) if match else 0

        images = sorted(root.glob("page-*.png"), key=page_number)
        for index, image in enumerate(images, start=1):
            try:
                pages.extend(await recognize_image_ocr(image.read_bytes(), "image/png"))
            except AppError as exc:
                raise AppError(
                    "OCR_PAGE_FAILED", f"第 {index} 页 OCR 失败：{exc.message}", 422
                ) from exc
            pages[-1]["page"] = index
    return pages


async def _command_exists(command: str) -> bool:
    """检查系统命令是否在 PATH 中，避免直接抛出 FileNotFoundError。"""
    process = await asyncio.create_subprocess_exec(
        "which", command, stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL
    )
    return await process.wait() == 0
