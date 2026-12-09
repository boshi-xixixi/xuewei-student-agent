"""课件正文提取与分块：按页/幻灯片/工作表保留来源定位。"""

import io
import re
from dataclasses import dataclass

from app.core.config import settings
from app.core.errors import AppError


@dataclass(slots=True)
class ParsedPage:
    """一页、一张幻灯片或一个工作表的可读文本。"""

    page: int
    text: str
    heading: str | None = None


async def extract_pages(content: bytes, suffix: str) -> list[ParsedPage]:
    """按文件类型提取正文；图片和扫描 PDF 走 OCR，保留页码。"""
    suffix = suffix.lower()
    if suffix in {".txt", ".md"}:
        text = decode_text(content)
        return [ParsedPage(1, text)] if text.strip() else []
    if suffix == ".pdf":
        pages = _extract_pdf_text_or_empty(content)
        if any(page.text.strip() for page in pages):
            return pages
        from app.modules.material.ocr import recognize_scanned_pdf

        ocr_pages = await recognize_scanned_pdf(content)
        return [ParsedPage(item["page"], item["text"], item.get("heading")) for item in ocr_pages]
    if suffix == ".docx":
        return _extract_docx(content)
    if suffix == ".pptx":
        return _extract_pptx(content)
    if suffix == ".xlsx":
        return _extract_xlsx(content)
    if suffix in {".png", ".jpg", ".jpeg", ".webp"}:
        mime = {
            ".png": "image/png",
            ".jpg": "image/jpeg",
            ".jpeg": "image/jpeg",
            ".webp": "image/webp",
        }[suffix]
        from app.modules.material.ocr import recognize_image_ocr

        pages = await recognize_image_ocr(content, mime)
        return [ParsedPage(item["page"], item["text"], item.get("heading")) for item in pages]
    if suffix in {".doc", ".ppt", ".xls"}:
        from app.modules.material.legacy_office import convert_legacy_office

        converted, converted_suffix = await convert_legacy_office(content, suffix)
        if converted_suffix == ".docx":
            return _extract_docx(converted)
        if converted_suffix == ".pptx":
            return _extract_pptx(converted)
        return _extract_xlsx(converted)
    raise AppError("MATERIAL_PARSE_UNSUPPORTED", "该文件类型暂不支持正文提取", 415)


def decode_text(content: bytes) -> str:
    """优先 UTF-8，其次尝试常见中文编码，避免 GBK 课件直接乱码。"""
    for encoding in ("utf-8-sig", "utf-8", "gb18030"):
        try:
            return content.decode(encoding)
        except UnicodeDecodeError:
            continue
    raise AppError("TEXT_ENCODING_UNSUPPORTED", "文本编码无法识别，请另存为 UTF-8", 422)


def _extract_pdf_text_or_empty(content: bytes) -> list[ParsedPage]:
    """使用 pypdf 逐页提取文本；无文本层时返回空文本页，由调用方决定 OCR。"""
    from pypdf import PdfReader

    try:
        reader = PdfReader(io.BytesIO(content))
    except Exception as exc:
        raise AppError("PDF_INVALID", "PDF 文件损坏或已加密，无法读取", 422) from exc
    pages = [
        ParsedPage(index + 1, page.extract_text() or "") for index, page in enumerate(reader.pages)
    ]
    return pages


def _extract_docx(content: bytes) -> list[ParsedPage]:
    """提取 Word 段落和表格；Word 不保留稳定页码，统一记为第 1 页。"""
    from docx import Document

    try:
        document = Document(io.BytesIO(content))
    except Exception as exc:
        raise AppError("DOCX_INVALID", "Word 文件损坏或格式不正确", 422) from exc
    lines = [paragraph.text for paragraph in document.paragraphs if paragraph.text.strip()]
    for table in document.tables:
        for row in table.rows:
            cells = [cell.text.strip() for cell in row.cells if cell.text.strip()]
            if cells:
                lines.append(" | ".join(cells))
    return [ParsedPage(1, "\n".join(lines))]


def _extract_pptx(content: bytes) -> list[ParsedPage]:
    """按幻灯片提取标题、正文、备注和表格内容。"""
    from pptx import Presentation

    try:
        presentation = Presentation(io.BytesIO(content))
    except Exception as exc:
        raise AppError("PPTX_INVALID", "PPT 文件损坏或格式不正确", 422) from exc
    pages = []
    for index, slide in enumerate(presentation.slides, start=1):
        texts = []
        heading = None
        for shape in slide.shapes:
            if not getattr(shape, "has_text_frame", False):
                continue
            value = shape.text.strip()
            if not value:
                continue
            if getattr(shape, "is_placeholder", False) and shape.placeholder_format.type in {
                1,
                3,
            }:
                heading = heading or value[:200]
            texts.append(value)
        if slide.has_notes_slide:
            notes = slide.notes_slide.notes_text_frame.text.strip()
            if notes:
                texts.append(f"备注：{notes}")
        pages.append(ParsedPage(index, "\n".join(texts), heading))
    return pages


def _extract_xlsx(content: bytes) -> list[ParsedPage]:
    """按工作表提取非空单元格，保留工作表序号作为定位。"""
    from openpyxl import load_workbook

    try:
        workbook = load_workbook(io.BytesIO(content), read_only=True, data_only=True)
    except Exception as exc:
        raise AppError("XLSX_INVALID", "Excel 文件损坏或格式不正确", 422) from exc
    pages = []
    for index, sheet in enumerate(workbook.worksheets, start=1):
        rows = []
        for row in sheet.iter_rows(values_only=True):
            values = [
                str(value).strip() for value in row if value is not None and str(value).strip()
            ]
            if values:
                rows.append(" | ".join(values))
        pages.append(ParsedPage(index, "\n".join(rows), sheet.title[:200]))
    workbook.close()
    return pages


def chunk_pages(pages: list[ParsedPage]) -> list[dict]:
    """把每页文本切成约 1000 字符的块，保留真实页码和页内标题。"""
    size = settings.rag_chunk_size
    overlap = min(settings.rag_chunk_overlap, size // 3)
    chunks: list[dict] = []
    for page in pages:
        text = re.sub(r"[ \t]+", " ", page.text).strip()
        if not text:
            continue
        start = 0
        while start < len(text):
            end = min(len(text), start + size)
            # 优先在换行或句号附近断开，避免把一句话从中间截断。
            if end < len(text):
                boundary = max(text.rfind("\n", start, end), text.rfind("。", start, end))
                if boundary > start + size // 2:
                    end = boundary + 1
            content = text[start:end].strip()
            if content:
                chunks.append(
                    {
                        "content": content,
                        "page_start": page.page,
                        "page_end": page.page,
                        "heading": page.heading,
                        "token_count": max(1, len(content) // 2),
                    }
                )
            if end >= len(text):
                break
            start = max(start + 1, end - overlap)
    return chunks
