"""旧版 Office 转换：使用 LibreOffice 无头模式转为 OOXML 后复用现有解析器。"""

import asyncio
import os
import shutil
import tempfile
from pathlib import Path

from app.core.errors import AppError

CONVERT_TARGETS = {
    ".doc": ("docx", "docx"),
    ".ppt": ("pptx", "pptx"),
    ".xls": ("xlsx", "xlsx"),
}


async def convert_legacy_office(content: bytes, suffix: str) -> tuple[bytes, str]:
    """把 doc/ppt/xls 转为 docx/pptx/xlsx；返回新文件内容和扩展名。"""
    suffix = suffix.lower()
    if suffix not in CONVERT_TARGETS:
        raise AppError("LEGACY_OFFICE_NOT_SUPPORTED", "不支持的旧版 Office 格式", 422)
    binary, target_ext = CONVERT_TARGETS[suffix]
    executable = _find_libreoffice()
    if executable is None:
        raise AppError(
            "OFFICE_CONVERTER_NOT_AVAILABLE",
            "服务器未安装 LibreOffice，暂时无法解析旧版 Office；请另存为新格式后上传",
            503,
        )

    with tempfile.TemporaryDirectory(prefix="xuewei-office-") as temp_dir:
        root = Path(temp_dir)
        source = root / f"source{suffix}"
        output_dir = root / "out"
        profile_dir = root / "profile"
        output_dir.mkdir()
        profile_dir.mkdir()
        source.write_bytes(content)
        # 每次使用独立用户配置，避免并发转换共用 LibreOffice 进程和锁文件。
        command = [
            executable,
            f"-env:UserInstallation={profile_dir.as_uri()}",
            "--headless",
            "--nologo",
            "--nodefault",
            "--nolockcheck",
            "--nofirststartwizard",
            "--convert-to",
            target_ext,
            "--outdir",
            str(output_dir),
            str(source),
        ]
        try:
            process = await asyncio.create_subprocess_exec(
                *command,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
                env={**os.environ, "HOME": str(root)},
            )
            stdout, stderr = await asyncio.wait_for(process.communicate(), timeout=120)
        except TimeoutError as exc:
            process.kill()
            await process.wait()
            raise AppError(
                "OFFICE_CONVERT_TIMEOUT", "旧版 Office 转换超时，请另存为新格式", 422
            ) from exc
        except OSError as exc:
            raise AppError("OFFICE_CONVERT_FAILED", "无法启动 LibreOffice 转换组件", 503) from exc
        target = output_dir / f"source.{target_ext}"
        if process.returncode != 0 or not target.is_file():
            detail = (stderr or stdout).decode("utf-8", "replace")[-300:]
            raise AppError(
                "OFFICE_CONVERT_FAILED",
                f"旧版 Office 转换失败，请另存为新格式后上传：{detail}",
                422,
            )
        return await asyncio.to_thread(target.read_bytes), f".{target_ext}"


def _find_libreoffice() -> str | None:
    """在常见安装路径和 PATH 中查找 soffice/libreoffice。"""
    candidates = [
        os.environ.get("LIBREOFFICE_BIN"),
        shutil.which("soffice"),
        shutil.which("libreoffice"),
        "/Applications/LibreOffice.app/Contents/MacOS/soffice",
        "/usr/bin/soffice",
        "/usr/bin/libreoffice",
        "/opt/libreoffice/program/soffice",
    ]
    return next((path for path in candidates if path and Path(path).is_file()), None)
