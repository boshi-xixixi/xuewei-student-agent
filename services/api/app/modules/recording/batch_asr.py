"""课后音频转写：音频探测/标准化、火山流式协议复用与结果持久化。

真实供应商未配置时抛出明确错误；测试通过 monkeypatch transcribe_audio 注入结果，
不会生成模拟字幕，也不会把协议单测当作真实识别准确率验收。
"""

import asyncio
import hashlib
import json
import ssl
import uuid
from dataclasses import dataclass
from pathlib import Path

import certifi
import websockets
from sqlalchemy import delete, text

from app.core.config import settings
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.recording import Recording, TranscriptSegment
from app.modules.recording import asr_protocol, service
from app.services.storage import get_storage


@dataclass(slots=True)
class AsrTranscriptItem:
    """一条最终 ASR 分句；时间单位为毫秒。"""

    text: str
    start_ms: int = 0
    end_ms: int = 0
    confidence: float | None = None


@dataclass(slots=True)
class AudioProbe:
    """音频真实时长与标准化后的 PCM 路径。"""

    duration_sec: int
    pcm_path: Path
    audio_hash: str


async def probe_and_convert_audio(recording: Recording, work_dir: Path) -> AudioProbe:
    """读取受控对象并用 ffprobe/ffmpeg 转成 16kHz、16bit、单声道 PCM。

    ffmpeg 在线程中执行，避免阻塞 API 事件循环；时长以容器探测结果为准，
    无法探测时回退录音停止时的客户端计时，但不会把缺失时长记成 0。
    """
    if not recording.audio_object_key:
        raise AppError("AUDIO_NOT_UPLOADED", "请先上传音频再开始转写", 409)
    work_dir.mkdir(parents=True, exist_ok=True)
    suffix = Path(recording.audio_object_key).suffix or ".audio"
    source_path = work_dir / f"source{suffix}"
    pcm_path = work_dir / "audio-16k-mono.pcm"
    data = await get_storage().read_file(recording.audio_object_key)
    if not data:
        raise AppError("AUDIO_EMPTY", "音频文件为空，请重新上传", 409)
    source_path.write_bytes(data)
    audio_hash = hashlib.sha256(data).hexdigest()

    duration = max(0, int(recording.duration_sec or 0))
    try:
        probe = await asyncio.create_subprocess_exec(
            "ffprobe",
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "json",
            str(source_path),
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        stdout, _ = await asyncio.wait_for(probe.communicate(), timeout=30)
        payload = json.loads(stdout.decode("utf-8") or "{}")
        duration = max(1, int(float(payload.get("format", {}).get("duration") or duration)))
    except (FileNotFoundError, TimeoutError, ValueError, json.JSONDecodeError):
        # 探测失败不阻塞转写；ffmpeg 仍会尝试解码，真实失败由下游明确返回。
        pass

    if duration > settings.asr_batch_max_duration_seconds:
        raise AppError(
            "ASR_AUDIO_TOO_LONG",
            f"单次转写不能超过 {settings.asr_batch_max_duration_seconds // 60} 分钟",
            413,
        )
    try:
        process = await asyncio.create_subprocess_exec(
            "ffmpeg",
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-i",
            str(source_path),
            "-vn",
            "-ac",
            "1",
            "-ar",
            "16000",
            "-sample_fmt",
            "s16",
            "-f",
            "s16le",
            str(pcm_path),
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        _, stderr = await asyncio.wait_for(process.communicate(), timeout=600)
    except FileNotFoundError as exc:
        raise AppError("FFMPEG_NOT_AVAILABLE", "服务器缺少音频解码组件，请联系管理员", 503) from exc
    except TimeoutError as exc:
        raise AppError("AUDIO_DECODE_TIMEOUT", "音频解码超时，请重试或上传更小的文件", 504) from exc
    if process.returncode != 0 or not pcm_path.exists() or pcm_path.stat().st_size == 0:
        detail = stderr.decode("utf-8", "replace")[-300:] if stderr else "无法解码音频"
        raise AppError("AUDIO_DECODE_FAILED", f"音频解码失败：{detail}", 415)
    return AudioProbe(duration_sec=duration, pcm_path=pcm_path, audio_hash=audio_hash)


def ensure_asr_configured() -> None:
    """在解码和发起任务前检查 ASR 基本配置，避免无意义的本地计算。"""
    if settings.asr_provider == "disabled" or not settings.asr_api_key:
        raise AppError("ASR_NOT_CONFIGURED", "课后转写尚未配置 ASR 服务", 503)
    if not settings.asr_resource_id:
        raise AppError("ASR_RESOURCE_NOT_CONFIGURED", "ASR Resource ID 未配置，请联系管理员", 503)


async def transcribe_audio(
    recording: Recording, probe: AudioProbe, user_id
) -> list[AsrTranscriptItem]:
    """通过火山大模型流式 ASR 识别完整 PCM，返回去重后的最终分句。

    复用实时连接的二进制帧格式，但使用独立函数便于课后任务重试和供应商扩展。
    """
    ensure_asr_configured()

    headers = {
        "X-Api-Key": settings.asr_api_key,
        "X-Api-Resource-Id": settings.asr_resource_id,
        "X-Api-Request-Id": str(uuid.uuid4()),
        "X-Api-Connect-Id": str(uuid.uuid4()),
        "X-Api-Sequence": "-1",
    }
    items: list[AsrTranscriptItem] = []
    seen: set[tuple[int, str]] = set()
    async with websockets.connect(
        settings.asr_ws_url,
        additional_headers=headers,
        max_size=10 * 1024 * 1024,
        open_timeout=20,
        close_timeout=10,
        ssl=ssl.create_default_context(cafile=certifi.where()),
    ) as upstream:
        await upstream.send(
            asr_protocol.build_full_request(
                str(user_id), enable_nonstream=True, model_name=settings.asr_model
            )
        )
        sequence = 2
        with probe.pcm_path.open("rb") as audio_file:
            while chunk := await asyncio.to_thread(audio_file.read, 3200):
                await upstream.send(asr_protocol.build_audio_request(chunk, sequence))
                sequence += 1
        await upstream.send(asr_protocol.build_audio_request(b"", sequence, is_last=True))

        while True:
            try:
                raw = await asyncio.wait_for(upstream.recv(), timeout=120)
            except (TimeoutError, websockets.ConnectionClosedOK):
                break
            if isinstance(raw, str):
                continue
            message = asr_protocol.parse_server_message(raw)
            if message.is_error:
                raise AppError(
                    "ASR_UPSTREAM_ERROR",
                    f"ASR 服务返回错误：{str(message.payload)[:300]}",
                    502,
                )
            for utterance in asr_protocol.extract_utterances(message.payload):
                # 只保存最终结果，避免流式中间结果反复替换正式字幕。
                if not utterance.get("definite", True):
                    continue
                key = (int(utterance["start_ms"]), utterance["text"])
                if key in seen:
                    continue
                seen.add(key)
                items.append(
                    AsrTranscriptItem(
                        text=utterance["text"],
                        start_ms=int(utterance["start_ms"]),
                        end_ms=int(utterance["end_ms"]),
                    )
                )
    items.sort(key=lambda item: (item.start_ms, item.text))
    if not items:
        raise AppError("ASR_EMPTY_RESULT", "没有识别到清晰语音，可手动填写转写文本", 422)
    return items


async def replace_asr_segments(db, recording: Recording, items: list[AsrTranscriptItem]) -> None:
    """替换上一轮 ASR 分句并保留用户手工校正；序号稳定从 0 开始。

    为避免与人工序号冲突，ASR 使用 1_000_000 起的保留序号段。
    同一录音重复执行前先删除旧 ASR 段，唯一约束不会因重试产生重复文本。
    """
    await db.execute(
        delete(TranscriptSegment).where(
            TranscriptSegment.recording_id == recording.id,
            TranscriptSegment.source == "asr",
            TranscriptSegment.segment_no >= 1_000_000,
        )
    )
    base = 1_000_000
    for index, item in enumerate(items):
        db.add(
            TranscriptSegment(
                recording_id=recording.id,
                user_id=recording.user_id,
                segment_no=base + index,
                start_ms=item.start_ms,
                end_ms=max(item.end_ms, item.start_ms),
                text=item.text,
                is_final=True,
                confidence=item.confidence,
                source="asr",
            )
        )


async def claim_transcription(db, recording_id: uuid.UUID, force: bool = False):
    """锁定录音行；返回（录音, 是否需要真正执行），防止重复任务调用供应商。"""
    await db.execute(
        text("SELECT pg_advisory_xact_lock(hashtextextended(:key, 0))"),
        {"key": f"asr:{recording_id}"},
    )
    recording = await db.get(Recording, recording_id, with_for_update=True)
    if recording is None:
        raise AppError("RECORDING_NOT_FOUND", "录音不存在", 404)
    if not recording.audio_object_key:
        raise AppError("AUDIO_NOT_UPLOADED", "请先上传音频再开始转写", 409)
    if recording.asr_status == "completed" and not force:
        await db.commit()
        return recording, False
    recording.asr_status = "transcribing"
    recording.asr_started_at = now_utc()
    recording.asr_attempts = (recording.asr_attempts or 0) + 1
    recording.failure_reason = None
    await db.commit()
    return recording, True


async def run_transcription(db, recording_id: uuid.UUID, user_id, force: bool = False) -> Recording:
    """执行一次可重试转写；成功后写入分句和实际用量，失败保存可展示原因。"""
    await service.get_recording(db, user_id, recording_id)
    ensure_asr_configured()
    recording, should_run = await claim_transcription(db, recording_id, force)
    if not should_run:
        return recording
    work_dir = Path(settings.local_storage_dir).resolve() / "tmp" / f"asr-{recording.id}"
    probe: AudioProbe | None = None
    try:
        probe = await probe_and_convert_audio(recording, work_dir)
        if recording.asr_audio_hash and recording.asr_audio_hash != probe.audio_hash:
            # 新音频内容不同，允许重新按一次识别计费；同一音频重试不重复结账。
            recording.asr_usage_recorded = False
        items = await transcribe_audio(recording, probe, user_id)
        await replace_asr_segments(db, recording, items)
        recording.duration_sec = max(recording.duration_sec or 0, probe.duration_sec)
        recording.asr_audio_hash = probe.audio_hash
        recording.asr_provider = settings.asr_provider
        recording.asr_status = "completed"
        recording.asr_completed_at = now_utc()
        recording.failure_reason = None
        await service.record_batch_asr_usage(db, recording, probe.duration_sec)
        await db.commit()
        await db.refresh(recording)
        return recording
    except AppError as exc:
        await db.rollback()
        current = await db.get(Recording, recording_id)
        if current is not None:
            current.asr_status = "failed"
            current.failure_reason = f"{exc.code}: {exc.message}"[:500]
            await db.commit()
        raise
    except Exception as exc:
        await db.rollback()
        current = await db.get(Recording, recording_id)
        if current is not None:
            current.asr_status = "failed"
            current.failure_reason = f"ASR_INTERNAL_ERROR: {type(exc).__name__}"[:500]
            await db.commit()
        raise
    finally:
        if probe is not None:
            for path in (probe.pcm_path, probe.pcm_path.parent / "source"):
                try:
                    if path.is_file():
                        path.unlink()
                except OSError:
                    pass
        # source 文件名带扩展名，清理整个本次任务临时目录中的已知文件。
        for file in work_dir.glob("source*") if work_dir.exists() else []:
            try:
                file.unlink()
            except OSError:
                pass
