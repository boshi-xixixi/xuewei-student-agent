"""对象存储适配：本地开发与火山 TOS 共用同一接口。"""

import asyncio
import uuid
from pathlib import Path

import boto3
from botocore.config import Config

from app.core.config import settings
from app.core.errors import AppError


class StorageService:
    """按 object_key 保存和读取文件，禁止调用方使用原始文件名作为路径。"""

    def __init__(self) -> None:
        """根据配置初始化本地目录或 S3 兼容客户端。"""
        self.backend = settings.storage_backend
        self.local_root = Path(settings.local_storage_dir).resolve()
        self._s3 = None
        if self.backend == "tos":
            if not all(
                (settings.tos_bucket, settings.tos_access_key_id, settings.tos_secret_access_key)
            ):
                raise RuntimeError("TOS 存储缺少 bucket 或密钥配置")
            self._s3 = boto3.client(
                "s3",
                endpoint_url=settings.tos_endpoint_url,
                region_name=settings.tos_region,
                aws_access_key_id=settings.tos_access_key_id,
                aws_secret_access_key=settings.tos_secret_access_key,
                config=Config(signature_version="s3v4"),
            )

    def build_audio_key(self, user_id, recording_id, content_type: str | None) -> str:
        """生成按用户隔离的对象键，扩展名只由白名单 MIME 决定。"""
        extension = {
            "audio/aac": "aac",
            "audio/mp4": "m4a",
            "audio/m4a": "m4a",
            "audio/mpeg": "mp3",
            "audio/wav": "wav",
            "audio/x-wav": "wav",
            "audio/pcm": "pcm",
            "audio/ogg": "ogg",
        }.get(content_type or "", "audio")
        return f"recordings/{user_id}/{recording_id}/{uuid.uuid4().hex}.{extension}"

    def build_image_key(self, user_id, image_id, content_type: str | None) -> str:
        """生成通知/课表图片对象键，扩展名只由允许的 MIME 决定。"""
        extension = {
            "image/jpeg": "jpg",
            "image/png": "png",
            "image/webp": "webp",
        }.get(content_type or "", "img")
        return f"images/{user_id}/{image_id}/{uuid.uuid4().hex}.{extension}"

    async def save_file(self, object_key: str, source_path: Path, content_type: str | None) -> None:
        """保存临时文件到本地或 TOS；TOS 上传放到线程中避免阻塞事件循环。"""
        if self.backend == "local":
            target = self.local_root / object_key
            target.parent.mkdir(parents=True, exist_ok=True)

            def move_or_copy() -> None:
                """优先原子移动；跨文件系统时退化为复制后删除源文件。"""
                try:
                    source_path.replace(target)
                except OSError as exc:
                    if exc.errno != 18:  # EXDEV：跨设备链接
                        raise
                    import shutil

                    shutil.copyfile(source_path, target)
                    source_path.unlink(missing_ok=True)

            await asyncio.to_thread(move_or_copy)
            return
        await asyncio.to_thread(
            self._s3.upload_file,
            str(source_path),
            settings.tos_bucket,
            object_key,
            ExtraArgs={"ContentType": content_type or "application/octet-stream"},
        )

    async def read_file(self, object_key: str) -> bytes:
        """读取已保存对象用于合并分片；仅用于受控的小分片，不直接返回客户端。"""
        if self.backend == "local":
            target = (self.local_root / object_key).resolve()
            if self.local_root not in target.parents or not target.is_file():
                raise FileNotFoundError(object_key)
            return await asyncio.to_thread(target.read_bytes)
        response = await asyncio.to_thread(
            self._s3.get_object, Bucket=settings.tos_bucket, Key=object_key
        )
        return await asyncio.to_thread(response["Body"].read)

    async def delete_file(self, object_key: str) -> None:
        """删除对象；文件不存在视为成功，其余异常交给删除队列重试。"""
        if not object_key:
            return
        if self.backend == "local":
            target = (self.local_root / object_key).resolve()
            if self.local_root not in target.parents:
                raise ValueError("非法存储对象路径")
            try:
                await asyncio.to_thread(target.unlink)
            except FileNotFoundError:
                return
        else:
            await asyncio.to_thread(
                self._s3.delete_object, Bucket=settings.tos_bucket, Key=object_key
            )


_storage: StorageService | None = None


def get_storage() -> StorageService:
    """延迟初始化存储，避免测试导入时创建目录或读取云凭据。"""
    global _storage
    if _storage is None:
        _storage = StorageService()
    return _storage


async def read_upload_stream(upload_file, max_bytes: int) -> bytes:
    """读取受限图片字节，超过上限立即拒绝，不把大文件一次性读入内存。"""
    chunks = []
    total = 0
    while chunk := await upload_file.read(1024 * 1024):
        total += len(chunk)
        if total > max_bytes:
            raise AppError("IMAGE_TOO_LARGE", f"图片不能超过 {max_bytes // 1024 // 1024}MB", 413)
        chunks.append(chunk)
    return b"".join(chunks)


async def save_upload_stream(upload_file, object_key: str, max_bytes: int) -> int:
    """流式保存 UploadFile 到本地临时文件并限制大小，返回实际字节数。

    这里先写临时目录再交给具体后端，避免一次性把 200MB 音频读入内存。
    """
    temp_dir = Path(settings.local_storage_dir).resolve() / "tmp"
    temp_dir.mkdir(parents=True, exist_ok=True)
    temp_path = temp_dir / f"{uuid.uuid4().hex}.upload"
    total = 0
    try:
        with temp_path.open("wb") as buffer:
            while chunk := await upload_file.read(1024 * 1024):
                total += len(chunk)
                if total > max_bytes:
                    raise AppError(
                        "AUDIO_TOO_LARGE", f"音频不能超过 {max_bytes // 1024 // 1024}MB", 413
                    )
                buffer.write(chunk)
        await get_storage().save_file(object_key, temp_path, upload_file.content_type)
        return total
    finally:
        if temp_path.exists():
            temp_path.unlink()
