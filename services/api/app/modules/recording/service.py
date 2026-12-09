"""录音业务：会话、配额、音频、转写与纪要。"""

import math
import uuid
from datetime import datetime, timedelta
from pathlib import Path

from sqlalchemy import select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import local_today, now_utc, to_local
from app.models.academic import Course
from app.models.ddl import Ddl
from app.models.recording import (
    DailyUsage,
    Minute,
    Recording,
    RecordingChunk,
    TranscriptSegment,
)
from app.modules.ai.client import chat_json
from app.schemas.recording import RecordingCreate, TranscriptBulkUpdate
from app.services.flags import require_enabled
from app.services.storage import get_storage, save_upload_stream

ALLOWED_AUDIO_TYPES = {
    "audio/aac",
    "audio/mp4",
    "audio/m4a",
    "audio/x-m4a",
    "audio/mpeg",
    "audio/mp3",
    "audio/wav",
    "audio/x-wav",
    "audio/pcm",
    "audio/ogg",
    "application/octet-stream",
}


async def get_recording(db: AsyncSession, user_id, recording_id) -> Recording:
    """读取本人录音；他人资源统一按不存在处理。"""
    return await get_owned_or_404(db, Recording, recording_id, user_id)


def get_storage_key_for_upload(user_id, recording_id, content_type: str | None) -> str:
    """生成隔离的音频对象键，供路由在接收上传流之前调用。"""
    return get_storage().build_audio_key(user_id, recording_id, content_type)


async def get_quota(db: AsyncSession, user) -> tuple[int, DailyUsage]:
    """返回用户今日实时转写额度与用量；用户覆盖值优先于全局默认。"""
    limit = user.daily_recording_minutes
    if limit is None:
        limit = settings.default_daily_recording_minutes
    today = local_today()
    usage = await db.scalar(
        select(DailyUsage).where(DailyUsage.user_id == user.id, DailyUsage.usage_date == today)
    )
    if usage is None:
        usage = DailyUsage(user_id=user.id, usage_date=today)
        db.add(usage)
        await db.flush()
    return limit, usage


async def quota_out(db: AsyncSession, user):
    """组装配额响应，剩余分钟不为负数。"""
    from app.schemas.recording import QuotaOut

    limit, usage = await get_quota(db, user)
    used_minutes = math.ceil(usage.realtime_seconds / 60)
    remaining = max(0, limit - used_minutes)
    total_seconds = (
        (usage.realtime_seconds or 0)
        + (usage.batch_seconds or 0)
        + (usage.voice_question_seconds or 0)
    )
    total_minutes = math.ceil(total_seconds / 60)
    total_remaining = max(0, limit - total_minutes)
    return QuotaOut(
        date=local_today().isoformat(),
        daily_limit_minutes=limit,
        realtime_used_seconds=usage.realtime_seconds,
        realtime_used_minutes=used_minutes,
        realtime_remaining_minutes=remaining,
        realtime_allowed=remaining > 0,
        batch_used_seconds=usage.batch_seconds,
        voice_question_seconds=usage.voice_question_seconds,
        total_used_seconds=total_seconds,
        total_used_minutes=total_minutes,
        total_remaining_minutes=total_remaining,
        batch_allowed=total_remaining > 0,
    )


async def create_recording(db: AsyncSession, user, data: RecordingCreate) -> Recording:
    """创建录音会话并检查授权、全局开关、课程归属和实时配额。"""
    await require_enabled(db, "recording_enabled", "RECORDING_DISABLED", "课堂录音功能暂时关闭")
    if data.asr_mode == "realtime":
        await require_enabled(
            db,
            "realtime_transcription_enabled",
            "REALTIME_ASR_DISABLED",
            "实时转写暂时关闭，可选择仅录音或课后转写",
        )
    if not data.consent_confirmed:
        raise AppError("CONSENT_REQUIRED", "请先确认录音与上传识别授权", 400)
    legacy_consent = data.participants_confirmed is None
    participants_confirmed = True if legacy_consent else bool(data.participants_confirmed)
    upload_confirmed = True if legacy_consent else bool(data.upload_confirmed)
    ai_confirmed = (
        data.asr_mode != "audio_only"
        if data.ai_processing_confirmed is None
        else bool(data.ai_processing_confirmed)
    )
    if not participants_confirmed or not upload_confirmed:
        raise AppError(
            "RECORDING_CONSENT_REQUIRED",
            "请确认已取得必要许可，并同意上传和保存录音",
            400,
        )
    if data.asr_mode == "realtime" and not ai_confirmed:
        raise AppError(
            "AI_CONSENT_REQUIRED",
            "实时转写需要单独同意 AI 处理；也可以选择仅录音",
            400,
        )
    existing = await db.scalar(
        select(Recording).where(
            Recording.user_id == user.id,
            Recording.client_recording_id == data.client_recording_id,
        )
    )
    if existing:
        return existing
    if data.course_id:
        await get_owned_or_404(db, Course, data.course_id, user.id)
    if data.asr_mode == "realtime":
        quota = await quota_out(db, user)
        if not quota.realtime_allowed:
            raise AppError(
                "REALTIME_QUOTA_EXHAUSTED",
                "今日实时转写额度已用完，请选择仅录音或课后转写",
                429,
            )
    started_at = data.started_at or now_utc()
    if started_at.tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "started_at 必须包含时区")
    recording = Recording(
        user_id=user.id,
        course_id=data.course_id,
        session_id=data.session_id,
        client_recording_id=data.client_recording_id,
        asr_mode=data.asr_mode,
        purpose=data.purpose,
        started_at=started_at,
        consent_confirmed=True,
        retention_expires_at=now_utc() + timedelta(days=settings.audio_retention_days),
        status="created",
    )
    db.add(recording)
    await db.flush()
    from app.models.legal import RecordingConsent
    from app.modules.legal.documents import PRIVACY_VERSION, RECORDING_SCOPE_VERSION

    db.add(
        RecordingConsent(
            recording_id=recording.id,
            user_id=user.id,
            scope_version=data.consent_scope_version
            or ("legacy-v1" if legacy_consent else RECORDING_SCOPE_VERSION),
            privacy_version=data.privacy_version or PRIVACY_VERSION,
            participants_confirmed=participants_confirmed,
            upload_confirmed=upload_confirmed,
            ai_processing_confirmed=ai_confirmed,
            confirmed_at=now_utc(),
            ai_confirmed_at=now_utc() if ai_confirmed else None,
        )
    )
    await db.commit()
    await db.refresh(recording)
    return recording


async def stop_recording(db: AsyncSession, user_id, recording_id, data) -> Recording:
    """结束录音并进行一次幂等用量结账；重复 stop 不重复计分钟。"""
    recording = await get_recording(db, user_id, recording_id)
    if recording.ended_at is None:
        ended_at = data.ended_at or now_utc()
        if ended_at.tzinfo is None:
            raise AppError("TIMEZONE_REQUIRED", "ended_at 必须包含时区")
        recording.ended_at = ended_at
        elapsed = max(0, int((ended_at - recording.started_at).total_seconds()))
        recording.duration_sec = data.duration_sec if data.duration_sec is not None else elapsed
        if data.client_last_seq is not None:
            recording.last_seq = max(recording.last_seq, data.client_last_seq)
        recording.status = "ended" if recording.audio_uploaded_at is None else "uploaded"
        await record_usage(db, recording)
        await db.commit()
        await db.refresh(recording)
    return recording


async def ensure_ai_processing_consent(db: AsyncSession, recording: Recording) -> None:
    """转写或生成纪要前确认 AI 授权；历史录音无记录时要求用户补充确认。"""
    from app.models.legal import RecordingConsent

    consent = await db.scalar(
        select(RecordingConsent).where(RecordingConsent.recording_id == recording.id)
    )
    if consent is None:
        if recording.consent_confirmed:
            # 迁移前的历史数据只有合并同意标记；首次 AI 处理仍需新的明确确认。
            raise AppError(
                "AI_CONSENT_REQUIRED",
                "请再次确认同意将录音和转写用于 AI 识别与纪要生成",
                409,
            )
        raise AppError("AI_CONSENT_REQUIRED", "请先同意 AI 处理录音", 409)
    if not consent.ai_processing_confirmed:
        raise AppError(
            "AI_CONSENT_REQUIRED",
            "你尚未同意对该录音进行 AI 识别或生成纪要",
            409,
        )


async def grant_ai_processing_consent(db: AsyncSession, recording: Recording) -> None:
    """记录用户事后补充的 AI 处理授权及协议版本。"""
    from app.models.legal import RecordingConsent
    from app.modules.legal.documents import PRIVACY_VERSION, RECORDING_SCOPE_VERSION

    consent = await db.scalar(
        select(RecordingConsent).where(RecordingConsent.recording_id == recording.id)
    )
    timestamp = now_utc()
    if consent is None:
        consent = RecordingConsent(
            recording_id=recording.id,
            user_id=recording.user_id,
            scope_version=RECORDING_SCOPE_VERSION,
            privacy_version=PRIVACY_VERSION,
            participants_confirmed=recording.consent_confirmed,
            upload_confirmed=recording.consent_confirmed,
            ai_processing_confirmed=True,
            confirmed_at=timestamp,
            ai_confirmed_at=timestamp,
        )
        db.add(consent)
    else:
        consent.ai_processing_confirmed = True
        consent.ai_confirmed_at = timestamp
    await db.commit()


async def record_usage(db: AsyncSession, recording: Recording) -> None:
    """把一次录音的时长计入当日用量；usage_recorded 防止重试重复扣费。"""
    if recording.usage_recorded:
        return
    usage_date = to_local(recording.started_at).date()
    usage = await db.scalar(
        select(DailyUsage).where(
            DailyUsage.user_id == recording.user_id, DailyUsage.usage_date == usage_date
        )
    )
    if usage is None:
        usage = DailyUsage(user_id=recording.user_id, usage_date=usage_date)
        db.add(usage)
    seconds = max(0, recording.duration_sec)
    # 新对象尚未 flush 时 SQLAlchemy 的 default 还没填充，必须显式兜底为 0。
    if recording.asr_mode == "realtime":
        if recording.purpose == "voice_question":
            usage.voice_question_seconds = (usage.voice_question_seconds or 0) + seconds
        else:
            usage.realtime_seconds = (usage.realtime_seconds or 0) + seconds
    # 课后 ASR 在实际识别成功后按音频时长单独结账；仅录音不等于已消耗 ASR。
    recording.usage_recorded = True


async def record_batch_asr_usage(db: AsyncSession, recording: Recording, seconds: int) -> None:
    """按音频实际时长登记课后 ASR 用量；同一录音的重试不重复计费。"""
    if recording.asr_usage_recorded:
        return
    usage_date = to_local(recording.started_at).date()
    usage = await db.scalar(
        select(DailyUsage).where(
            DailyUsage.user_id == recording.user_id, DailyUsage.usage_date == usage_date
        )
    )
    if usage is None:
        usage = DailyUsage(user_id=recording.user_id, usage_date=usage_date)
        db.add(usage)
    if recording.purpose == "voice_question":
        usage.voice_question_seconds = (usage.voice_question_seconds or 0) + max(0, seconds)
    else:
        usage.batch_seconds = (usage.batch_seconds or 0) + max(0, seconds)
    recording.asr_usage_recorded = True
    await db.flush()


async def mark_uploaded(
    db: AsyncSession,
    recording: Recording,
    object_key: str,
    size: int,
    content_type: str | None,
) -> Recording:
    """音频上传完成后更新状态；重复上传保留最新对象并清理旧对象。"""
    old_key = recording.audio_object_key
    recording.audio_object_key = object_key
    recording.audio_content_type = content_type
    recording.uploaded_bytes = size
    recording.audio_uploaded_at = now_utc()
    if recording.ended_at:
        recording.status = "uploaded"
    else:
        recording.status = "recording"
    await db.commit()
    await db.refresh(recording)
    if old_key and old_key != object_key:
        from app.services.object_deletion import enqueue_object_deletions

        await enqueue_object_deletions(db, [old_key], recording.user_id, commit=True)
    return recording


async def list_recordings(
    db: AsyncSession, user_id, course_id=None, limit=50, purpose: str | None = "class"
) -> list[Recording]:
    """按开始时间倒序列出录音；默认仅课堂录音，purpose=all 可查全部。"""
    stmt = select(Recording).where(Recording.user_id == user_id)
    if course_id:
        stmt = stmt.where(Recording.course_id == course_id)
    if purpose and purpose != "all":
        stmt = stmt.where(Recording.purpose == purpose)
    return list(await db.scalars(stmt.order_by(Recording.started_at.desc()).limit(limit)))


async def save_audio_chunk(
    db: AsyncSession,
    user_id,
    recording_id,
    seq: int,
    file,
    max_bytes: int,
    start_ms: int = 0,
    end_ms: int = 0,
) -> tuple[RecordingChunk, int]:
    """保存单个音频分片；同一 seq 重试直接返回已有记录，不重复写对象。"""
    recording = await get_recording(db, user_id, recording_id)
    existing = await db.scalar(
        select(RecordingChunk).where(
            RecordingChunk.recording_id == recording.id, RecordingChunk.seq == seq
        )
    )
    total = len(
        (
            await db.scalars(
                select(RecordingChunk).where(RecordingChunk.recording_id == recording.id)
            )
        ).all()
    )
    if existing:
        return existing, total
    object_key = f"recordings/{user_id}/{recording_id}/chunks/{seq:06d}.part"
    actual_size = await save_upload_stream(file, object_key, max_bytes)
    chunk = RecordingChunk(
        recording_id=recording.id,
        user_id=user_id,
        seq=seq,
        start_ms=start_ms,
        end_ms=end_ms,
        size_bytes=actual_size,
        object_key=object_key,
    )
    db.add(chunk)
    try:
        await db.commit()
    except IntegrityError:
        # 两个相同 seq 并发上传时，唯一约束保证只有一条元数据；对象可能为同内容副本。
        await db.rollback()
        existing = await db.scalar(
            select(RecordingChunk).where(
                RecordingChunk.recording_id == recording.id, RecordingChunk.seq == seq
            )
        )
        if existing is None:
            raise
        return existing, total
    await db.refresh(chunk)
    return chunk, total + 1


async def complete_audio_chunks(
    db: AsyncSession, user_id, recording_id, total_chunks: int, content_type: str
) -> Recording:
    """按序号合并全部分片并复用完整音频状态；缺片时返回 409 和缺失序号。"""
    recording = await get_recording(db, user_id, recording_id)
    if recording.audio_object_key and recording.status == "uploaded":
        # 合并成功后的响应可能丢失；相同完成请求直接返回当前录音，避免重复合并。
        return recording
    chunks = list(
        await db.scalars(
            select(RecordingChunk)
            .where(RecordingChunk.recording_id == recording.id)
            .order_by(RecordingChunk.seq)
        )
    )
    by_seq = {chunk.seq: chunk for chunk in chunks}
    missing = [seq for seq in range(total_chunks) if seq not in by_seq]
    unexpected = sorted(seq for seq in by_seq if seq >= total_chunks)
    if missing or unexpected:
        raise AppError(
            "AUDIO_CHUNKS_INCOMPLETE",
            f"音频分片不完整，缺少 {len(missing)} 片，越界 {len(unexpected)} 片",
            409,
            details={"missing": missing[:100], "unexpected": unexpected[:100]},
        )
    storage = get_storage()
    temp_dir = Path(settings.local_storage_dir).resolve() / "tmp"
    temp_dir.mkdir(parents=True, exist_ok=True)
    temp_path = temp_dir / f"{uuid.uuid4().hex}.merged"
    total_size = 0
    try:
        with temp_path.open("wb") as output:
            for seq in range(total_chunks):
                data = await storage.read_file(by_seq[seq].object_key)
                total_size += len(data)
                if total_size > settings.max_audio_upload_mb * 1024 * 1024:
                    raise AppError("AUDIO_TOO_LARGE", "合并后的音频超过大小限制", 413)
                output.write(data)
        object_key = get_storage_key_for_upload(user_id, recording.id, content_type)
        await storage.save_file(object_key, temp_path, content_type)
        recording = await mark_uploaded(db, recording, object_key, total_size, content_type)
        # 合并完成只代表文件齐全，不虚构 ended_at；时长仍由 /stop 结算。
        if recording.status != "uploaded":
            recording.status = "uploaded"
            await db.commit()
            await db.refresh(recording)
    finally:
        if temp_path.exists():
            temp_path.unlink()
    # 分片先进入可靠删除队列，再删除数据库元数据，避免对象键丢失。
    from app.services.object_deletion import enqueue_object_deletions

    await enqueue_object_deletions(
        db, [chunk.object_key for chunk in chunks], user_id, commit=False
    )
    for chunk in chunks:
        await db.delete(chunk)
    await db.commit()
    return recording


async def delete_recording(db: AsyncSession, user_id, recording_id) -> None:
    """删除录音及级联文本，同时登记所有音频对象供后台可靠删除。"""
    recording = await get_recording(db, user_id, recording_id)
    object_keys = [recording.audio_object_key]
    object_keys.extend(
        await db.scalars(
            select(RecordingChunk.object_key).where(RecordingChunk.recording_id == recording.id)
        )
    )
    from app.services.object_deletion import enqueue_object_deletions

    await enqueue_object_deletions(db, object_keys, user_id, commit=False)
    await db.delete(recording)
    await db.commit()


async def list_transcripts(db: AsyncSession, user_id, recording_id) -> list[TranscriptSegment]:
    """获取按序号排列的转写分段。"""
    await get_recording(db, user_id, recording_id)
    return list(
        await db.scalars(
            select(TranscriptSegment)
            .where(TranscriptSegment.recording_id == recording_id)
            .order_by(TranscriptSegment.segment_no)
        )
    )


async def save_transcripts(
    db: AsyncSession, user_id, recording_id, data: TranscriptBulkUpdate
) -> list[TranscriptSegment]:
    """保存用户校正后的转写；同序号更新，replace_all=true 时删除旧分段。"""
    recording = await get_recording(db, user_id, recording_id)
    if data.replace_all:
        old_segments = await db.scalars(
            select(TranscriptSegment).where(TranscriptSegment.recording_id == recording_id)
        )
        for segment in old_segments:
            await db.delete(segment)
        await db.flush()
    for item in data.segments:
        if item.end_ms < item.start_ms:
            raise AppError("INVALID_TIMESTAMP", "end_ms 不能小于 start_ms")
        segment = await db.scalar(
            select(TranscriptSegment).where(
                TranscriptSegment.recording_id == recording_id,
                TranscriptSegment.segment_no == item.segment_no,
            )
        )
        if segment is None:
            segment = TranscriptSegment(
                recording_id=recording_id,
                user_id=user_id,
                source="manual",
                **item.model_dump(),
            )
            db.add(segment)
        else:
            for field, value in item.model_dump().items():
                setattr(segment, field, value)
            # 一旦用户保存过该序号，重新 ASR 不覆盖人工校正内容。
            segment.source = "manual"
    recording.asr_status = "completed"
    recording.failure_reason = None
    await db.commit()
    return await list_transcripts(db, user_id, recording_id)


async def get_minute(db: AsyncSession, user_id, recording_id) -> Minute | None:
    """读取录音对应的纪要。"""
    await get_recording(db, user_id, recording_id)
    return await db.scalar(select(Minute).where(Minute.recording_id == recording_id))


async def generate_minute(db: AsyncSession, user_id, recording_id) -> Minute:
    """读取全文并调用 LLM 生成结构化纪要；模型失败时保存失败状态，不写假内容。"""
    await require_enabled(db, "minutes_enabled", "MINUTES_DISABLED", "课堂纪要功能暂时关闭")
    recording = await get_recording(db, user_id, recording_id)
    if recording.purpose != "class":
        raise AppError("MINUTE_ONLY_CLASS_RECORDING", "语音提问不生成课堂纪要", 409)
    segments = await list_transcripts(db, user_id, recording_id)
    full_text = "\n".join(item.text for item in segments if item.is_final)
    if not full_text.strip():
        raise AppError("TRANSCRIPT_EMPTY", "还没有可生成纪要的转写文本", 409)
    minute = await db.scalar(select(Minute).where(Minute.recording_id == recording_id))
    if minute is None:
        minute = Minute(
            recording_id=recording.id,
            user_id=user_id,
            course_id=recording.course_id,
            status="generating",
        )
        db.add(minute)
    else:
        minute.status = "generating"
        minute.error_message = None
    await db.commit()

    current = now_utc()
    system_prompt = (
        "你是课堂纪要整理器。只能依据用户给出的转写文本，不得补充老师没说的内容。"
        "输出 JSON 对象，字段：topic 字符串或 null，summary 字符串，"
        "key_points 字符串数组，emphasis 字符串数组，keywords 字符串数组，"
        "todos 数组，每项含 title、due_text、due_at、evidence、selected。"
        "due_text 保留老师原始说法；只有原文能确定完整 ISO 日期时间时 due_at 才填写，否则为 null。"
        "evidence 必须摘录支持该待办的原句，没有明确作业则 todos=[]。"
    )
    user_prompt = f"当前 UTC 时间：{current.isoformat()}\n课堂转写：\n{full_text[:120000]}"
    try:
        result = await chat_json(system_prompt, user_prompt, user_id=user_id, db=db)
        minute.topic = _optional_text(result.get("topic"), 300)
        minute.summary = _optional_text(result.get("summary"))
        minute.key_points = _string_list(result.get("key_points"))
        minute.emphasis = _string_list(result.get("emphasis"))
        minute.keywords = _string_list(result.get("keywords"))
        minute.todos = _normalize_todos(result.get("todos"))
        minute.model = settings.ark_llm_model
        minute.status = "ready"
        minute.generated_at = now_utc()
        minute.error_message = None
    except AppError as exc:
        minute.status = "failed"
        minute.error_message = exc.message[:500]
        await db.commit()
        raise
    await db.commit()
    await db.refresh(minute)
    return minute


async def update_minute(db: AsyncSession, user_id, recording_id, data) -> Minute:
    """保存用户对纪要的修正，修正内容优先于模型原文。"""
    minute = await get_minute(db, user_id, recording_id)
    if minute is None:
        raise AppError("MINUTE_NOT_FOUND", "纪要还未生成", 404)
    for field, value in data.model_dump(exclude_unset=True).items():
        setattr(minute, field, value)
    minute.edited_at = now_utc()
    await db.commit()
    await db.refresh(minute)
    return minute


async def confirm_minute_todos(
    db: AsyncSession, user_id, recording_id, indexes: list[int], course_id=None
) -> tuple[int, int, list[uuid.UUID]]:
    """确认纪要待办，返回 (新建数, 跳过数, 全部相关 DDL ID)。"""
    minute = await get_minute(db, user_id, recording_id)
    if minute is None or minute.status != "ready":
        raise AppError("MINUTE_NOT_READY", "纪要尚未生成完成", 409)
    course_id = course_id or minute.course_id
    if course_id:
        await get_owned_or_404(db, Course, course_id, user_id)
    # 同一纪要的并发确认串行化，避免“先查后插”产生重复待办。
    await db.execute(
        text("SELECT pg_advisory_xact_lock(hashtextextended(:lock_key, 0))"),
        {"lock_key": f"minute-confirm:{minute.id}"},
    )
    db.expire_all()
    minute = await get_minute(db, user_id, recording_id)
    if minute is None or minute.status != "ready":
        raise AppError("MINUTE_NOT_READY", "纪要尚未生成完成", 409)
    created_ids: list[uuid.UUID] = []
    created_count = 0
    skipped_count = 0
    all_duplicates = list(
        (
            await db.scalars(select(Ddl).where(Ddl.user_id == user_id, Ddl.source_id == minute.id))
        ).all()
    )
    for index in sorted(set(indexes)):
        if index < 0 or index >= len(minute.todos):
            raise AppError("TODO_INDEX_INVALID", f"待办下标 {index} 不存在", 400)
        # 同一纪要可能包含多个待办，需按 extra.todo_index 分别判重。
        duplicate = next(
            (item for item in all_duplicates if item.extra.get("todo_index") == index), None
        )
        if duplicate:
            skipped_count += 1
            created_ids.append(duplicate.id)
            continue
        item = minute.todos[index]
        evidence = item.get("evidence")
        if not evidence or not str(evidence).strip():
            raise AppError(
                "EVIDENCE_REQUIRED",
                f"待办“{item.get('title')}”缺少老师原话证据，请编辑补全后再确认",
                400,
            )
        transcript_text = "\n".join(
            segment.text for segment in await list_transcripts(db, user_id, recording_id)
        )
        if str(evidence).strip() not in transcript_text:
            raise AppError(
                "EVIDENCE_NOT_IN_TRANSCRIPT",
                f"待办“{item.get('title')}”的证据必须是转写中的连续原句",
                400,
            )
        due_at = _parse_iso_datetime(item.get("due_at"))
        ddl = Ddl(
            user_id=user_id,
            course_id=course_id,
            title=str(item.get("title") or "未命名待办")[:300],
            due_at=due_at,
            hardness="soft",
            source="minutes",
            source_id=minute.id,
            evidence=item.get("evidence"),
            extra={"todo_index": index, "due_text": item.get("due_text")},
        )
        db.add(ddl)
        await db.flush()
        all_duplicates.append(ddl)
        created_count += 1
        created_ids.append(ddl.id)
    await db.commit()
    return created_count, skipped_count, created_ids


def _string_list(value) -> list:
    """把模型输出规范为字符串数组，非法类型按空数组处理。"""
    if not isinstance(value, list):
        return []
    return [str(item) for item in value if isinstance(item, (str, int, float))][:100]


def _normalize_todos(value) -> list[dict]:
    """规范候选待办结构，但不补造截止时间或证据。"""
    if not isinstance(value, list):
        return []
    result = []
    for item in value[:50]:
        if not isinstance(item, dict) or not item.get("title"):
            continue
        result.append(
            {
                "title": str(item["title"])[:300],
                "due_text": _optional_text(item.get("due_text"), 200),
                "due_at": item.get("due_at") if isinstance(item.get("due_at"), str) else None,
                "evidence": _optional_text(item.get("evidence")),
                "selected": bool(item.get("selected", True)),
            }
        )
    return result


def _optional_text(value, max_length: int | None = None) -> str | None:
    """把空字符串统一为 null，并按字段长度截断异常模型输出。"""
    if value is None or str(value).strip() in {"", "null", "未提及"}:
        return None
    text = str(value).strip()
    return text[:max_length] if max_length else text


def _parse_iso_datetime(value: str | None) -> datetime | None:
    """只接受带时区的完整 ISO 时间，拒绝把猜测日期写入确定性时间轴。"""
    if not value:
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed if parsed.tzinfo else None
