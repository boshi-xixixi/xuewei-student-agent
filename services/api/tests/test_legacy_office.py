"""旧版 Office 转换解析测试，不依赖本机必须安装 LibreOffice。"""

import io
from unittest.mock import patch

from app.core.errors import AppError
from app.modules.material.parser import extract_pages


async def test_doc_converts_and_extracts_text():
    """doc 转换为 docx 后复用 Word 解析，正文可进入后续分块。"""
    from docx import Document

    document = Document()
    document.add_paragraph("第三章 偏导数")
    output = io.BytesIO()
    document.save(output)
    converted = output.getvalue()

    async def fake_convert(content, suffix):
        """返回内存中的 docx，模拟 LibreOffice 转换成功。"""
        assert suffix == ".doc"
        return converted, ".docx"

    with patch("app.modules.material.legacy_office.convert_legacy_office", new=fake_convert):
        pages = await extract_pages(b"legacy-doc", ".doc")
    assert len(pages) == 1
    assert "偏导数" in pages[0].text


async def test_missing_converter_has_clear_error():
    """没有 LibreOffice 时返回明确的 503，而不是卡在解析中。"""
    from app.modules.material.legacy_office import convert_legacy_office

    with patch("app.modules.material.legacy_office._find_libreoffice", return_value=None):
        try:
            await convert_legacy_office(b"legacy-xls", ".xls")
        except AppError as exc:
            assert exc.code == "OFFICE_CONVERTER_NOT_AVAILABLE"
            assert exc.status_code == 503
        else:
            raise AssertionError("缺少转换器时必须失败")
