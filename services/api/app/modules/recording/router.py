"""录音 HTTP 接口。"""

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, File, Form, Query, Request, UploadFile
from fastapi.responses import FileResponse, Response, StreamingResponse
from sqlalchemy import select

from app.core.config import settings
from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.modules.recording import service
from app.schemas.legal import RecordingAiConsentRequest
from app.schemas.recording import (
    AsrJobResult,
    AudioChunkOut,
    AudioCompleteRequest,
    ConfirmMinuteTodosRequest,
    ConfirmMinuteTodosResult,
    MinuteListItem,
    MinuteOut,
    MinuteUpdate,
    QuotaOut,
    RecordingCreate,
    RecordingOut,
    RecordingStop,
    TranscriptBulkUpdate,
    TranscriptSegmentOut,
)
from app.services.flags import require_enabled
from app.services.queue import enqueue_job
from app.services.storage import get_storage, save_upload_stream

router = APIRouter(tags=["课堂录音"])


@router.get("/recordings/quota", response_model=QuotaOut, summary="今日实时转写配额")
async def quota(user: CurrentUser, db=Depends(get_db)):
    """返回已用秒数、向上取整的分钟数和剩余实时额度。"""
    return await service.quota_out(db, user)


@router.post("/recordings", response_model=RecordingOut, status_code=201, summary="创建录音会话")
async def create_recording(data: RecordingCreate, user: CurrentUser, db=Depends(get_db)):
    """开始录音前调用；client_recording_id 幂等，consent_confirmed 必须为 true。"""
    return await service.create_recording(db, user, data)


@router.get("/recordings", response_model=list[RecordingOut], summary="录音列表")
async def list_recordings(
    user: CurrentUser,
    course_id: uuid.UUID | None = None,
    purpose: Annotated[str, Query(pattern="^(class|voice_question|all)$")] = "class",
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
    db=Depends(get_db),
):
    """按开始时间倒序返回本人录音；默认不含语音提问。"""
    return await service.list_recordings(db, user.id, course_id, limit, purpose)


@router.get("/recordings/{recording_id}", response_model=RecordingOut, summary="录音详情")
async def get_recording(recording_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """查询录音状态、时长、上传与转写进度。"""
    return await service.get_recording(db, user.id, recording_id)


@router.post(
    "/recordings/{recording_id}/stop", response_model=RecordingOut, summary="结束录音并结账"
)
async def stop_recording(
    recording_id: uuid.UUID, data: RecordingStop, user: CurrentUser, db=Depends(get_db)
):
    """重复调用幂等；结束后仍可继续上传音频和转写。"""
    return await service.stop_recording(db, user.id, recording_id, data)


@router.post(
    "/recordings/{recording_id}/audio", response_model=RecordingOut, summary="上传完整音频"
)
async def upload_audio(
    recording_id: uuid.UUID,
    user: CurrentUser,
    file: UploadFile = File(description="AAC/M4A/MP3/WAV 等音频，流式落盘"),
    auto_transcribe: Annotated[bool, Query(description="上传成功后自动开始课后转写")] = False,
    db=Depends(get_db),
):
    """弱网恢复后可重试；auto_transcribe 仅在用户明确开启时提交计费任务。"""
    recording = await service.get_recording(db, user.id, recording_id)
    from app.core.ratelimit import check_user_rate_limit

    await check_user_rate_limit(user.id, "audio_upload", 30, 60)
    if file.content_type not in service.ALLOWED_AUDIO_TYPES:
        raise AppError("UNSUPPORTED_AUDIO_TYPE", f"不支持的音频类型：{file.content_type}", 415)
    object_key = service.get_storage_key_for_upload(user.id, recording.id, file.content_type)
    max_bytes = settings.max_audio_upload_mb * 1024 * 1024
    size = await save_upload_stream(file, object_key, max_bytes)
    recording = await service.mark_uploaded(db, recording, object_key, size, file.content_type)
    if auto_transcribe and recording.purpose == "class":
        recording.asr_status = "queued"
        recording.failure_reason = None
        await db.commit()
        job_id = await enqueue_job(
            "transcribe_audio_task", str(recording.id), str(user.id), auto_minute=True
        )
        if not job_id:
            recording.asr_status = "failed"
            recording.failure_reason = "ASR_QUEUE_UNAVAILABLE: 自动转写未入队，请手动重试"
            await db.commit()
    return recording


@router.post(
    "/recordings/{recording_id}/audio/chunks",
    response_model=AudioChunkOut,
    summary="幂等上传一个音频分片（seq 从 0 开始）",
)
async def upload_audio_chunk(
    recording_id: uuid.UUID,
    user: CurrentUser,
    seq: Annotated[int, Form(ge=0)],
    file: UploadFile = File(...),
    start_ms: Annotated[int, Form(ge=0)] = 0,
    end_ms: Annotated[int, Form(ge=0)] = 0,
    db=Depends(get_db),
):
    """弱网重试相同 seq 不会重复计数；建议每片 1–5MB。"""
    from app.core.ratelimit import check_user_rate_limit

    await check_user_rate_limit(user.id, "audio_chunk_upload", 120, 60)
    max_chunk_bytes = min(10 * 1024 * 1024, settings.max_audio_upload_mb * 1024 * 1024)
    chunk, total = await service.save_audio_chunk(
        db, user.id, recording_id, seq, file, max_chunk_bytes, start_ms, end_ms
    )
    return AudioChunkOut(
        recording_id=recording_id,
        seq=chunk.seq,
        size_bytes=chunk.size_bytes,
        total_received=total,
    )


@router.post(
    "/recordings/{recording_id}/audio/complete",
    response_model=RecordingOut,
    summary="全部分片到齐后合并为完整音频",
)
async def complete_audio_chunks(
    recording_id: uuid.UUID,
    data: AudioCompleteRequest,
    user: CurrentUser,
    db=Depends(get_db),
):
    """缺片返回 409，details.missing 给出需要补传的序号。"""
    if data.content_type not in service.ALLOWED_AUDIO_TYPES:
        raise AppError("UNSUPPORTED_AUDIO_TYPE", f"不支持的音频类型：{data.content_type}", 415)
    return await service.complete_audio_chunks(
        db, user.id, recording_id, data.total_chunks, data.content_type
    )


@router.post(
    "/recordings/{recording_id}/ai-consent",
    status_code=204,
    summary="补充确认 AI 识别与纪要处理授权",
)
async def confirm_ai_processing_consent(
    recording_id: uuid.UUID,
    data: RecordingAiConsentRequest,
    user: CurrentUser,
    db=Depends(get_db),
):
    """仅允许本人确认；拒绝时不改变原授权状态，由前端保留仅录音选项。"""
    if not data.confirmed:
        raise AppError("AI_CONSENT_REQUIRED", "未同意 AI 处理，不能开始转写或生成纪要", 400)
    from app.modules.legal.documents import PRIVACY_VERSION

    if data.privacy_version != PRIVACY_VERSION:
        raise AppError("LEGAL_VERSION_MISMATCH", "隐私政策已更新，请重新阅读后确认", 409)
    recording = await service.get_recording(db, user.id, recording_id)
    await service.grant_ai_processing_consent(db, recording)
    return Response(status_code=204)


@router.post(
    "/recordings/{recording_id}/transcribe",
    response_model=AsrJobResult,
    status_code=202,
    summary="开始或重试课后音频转写",
)
async def transcribe_recording(
    recording_id: uuid.UUID,
    user: CurrentUser,
    sync: Annotated[bool, Query(description="仅短音频或排障时同步等待")] = False,
    force: Annotated[bool, Query(description="完成后是否重新识别；会保留人工校正")] = False,
    auto_minute: Annotated[bool, Query(description="转写成功后自动生成课堂纪要")] = False,
    db=Depends(get_db),
):
    """按音频内容幂等提交；进行中重复调用不新建任务，失败可显式重试。"""
    recording = await service.get_recording(db, user.id, recording_id)
    await require_enabled(
        db,
        "batch_transcription_enabled",
        "BATCH_ASR_DISABLED",
        "课后转写暂时关闭，可手动填写或稍后重试",
    )
    if not recording.audio_object_key:
        raise AppError("AUDIO_NOT_UPLOADED", "请先上传完整音频再开始转写", 409)
    await service.ensure_ai_processing_consent(db, recording)
    quota = await service.quota_out(db, user)
    if not quota.batch_allowed and recording.asr_status != "completed" and not force:
        raise AppError(
            "ASR_QUOTA_EXHAUSTED",
            f"今日转写总时长已达 {quota.daily_limit_minutes} 分钟，请明天再试或联系管理员",
            429,
        )
    if recording.asr_status in {"queued", "transcribing"} and not force:
        return AsrJobResult(
            recording_id=recording_id,
            job_id=None,
            status=recording.asr_status,
            message="转写任务已提交或正在进行，请轮询录音详情和转写文本",
        )
    if recording.asr_status == "completed" and not force:
        return AsrJobResult(
            recording_id=recording_id,
            job_id=None,
            status="completed",
            message="已经转写完成；如需重新识别请传 force=true",
        )
    if sync or not settings.arq_enabled:
        from app.modules.recording.batch_asr import run_transcription

        try:
            result = await run_transcription(db, recording_id, user.id, force=force)
        except FileNotFoundError as exc:
            raise AppError("AUDIO_NOT_FOUND", "音频文件不存在或已超过保留期", 404) from exc
        return AsrJobResult(
            recording_id=recording_id,
            job_id=None,
            status=result.asr_status,
            message="转写完成" if result.asr_status == "completed" else "转写失败",
        )

    recording.asr_status = "queued"
    recording.failure_reason = None
    await db.commit()
    job_id = await enqueue_job(
        "transcribe_audio_task",
        str(recording_id),
        str(user.id),
        force=force,
        auto_minute=auto_minute,
    )
    if not job_id:
        # 队列不可用不把记录永久留在 queued；用户可稍后重试或使用 sync 排障。
        recording.asr_status = "failed"
        recording.failure_reason = "ASR_QUEUE_UNAVAILABLE: 后台队列暂不可用，请稍后重试"
        await db.commit()
    return AsrJobResult(
        recording_id=recording_id,
        job_id=job_id,
        status="queued" if job_id else "not_queued",
        message=(
            "转写任务已提交，请轮询录音详情"
            if job_id
            else "后台队列暂不可用，未开始识别；请稍后重试或使用 sync=true"
        ),
    )


@router.delete("/recordings/{recording_id}", status_code=204, summary="删除录音与音频")
async def delete_recording(recording_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """删除数据库记录及音频对象，转写和纪要随外键级联删除。"""
    await service.delete_recording(db, user.id, recording_id)


@router.get("/recordings/{recording_id}/audio", summary="鉴权播放/下载原音，支持 Range")
async def download_recording_audio(
    recording_id: uuid.UUID,
    request: Request,
    user: CurrentUser,
    db=Depends(get_db),
    download: bool = False,
):
    """本地文件支持 206 分段响应；TOS 当前读取受控对象后返回完整内容。"""
    recording = await service.get_recording(db, user.id, recording_id)
    if not recording.audio_object_key:
        raise AppError("AUDIO_NOT_UPLOADED", "该录音还没有可播放的音频", 404)
    storage = get_storage()
    extension = (recording.audio_content_type or "audio").split("/")[-1]
    filename = f"recording-{recording.id}.{extension}"
    disposition = "attachment" if download else "inline"
    headers = {
        "Accept-Ranges": "bytes",
        "Content-Disposition": f'{disposition}; filename="{filename}"',
        "Cache-Control": "private, no-store",
    }
    if storage.backend == "local":
        path = (storage.local_root / recording.audio_object_key).resolve()
        if storage.local_root not in path.parents or not path.is_file():
            raise AppError("AUDIO_NOT_FOUND", "音频对象不存在或已超过保留期", 404)
        size = path.stat().st_size
        range_header = request.headers.get("range")
        if range_header:
            try:
                unit, value = range_header.split("=", 1)
                start_text, _, end_text = value.partition("-")
                if unit != "bytes" or not start_text:
                    raise ValueError
                start = int(start_text)
                end = int(end_text) if end_text else size - 1
                end = min(end, size - 1)
                if start < 0 or start > end or start >= size:
                    raise ValueError
            except ValueError as exc:
                raise AppError("INVALID_RANGE", "Range 请求无效", 416) from exc

            def iter_file():
                """按 1MB 区间读取文件，避免长录音一次性进入内存。"""
                with path.open("rb") as audio:
                    audio.seek(start)
                    remaining = end - start + 1
                    while remaining > 0:
                        data = audio.read(min(1024 * 1024, remaining))
                        if not data:
                            break
                        remaining -= len(data)
                        yield data

            return StreamingResponse(
                iter_file(),
                status_code=206,
                media_type=recording.audio_content_type or "application/octet-stream",
                headers={
                    **headers,
                    "Content-Range": f"bytes {start}-{end}/{size}",
                    "Content-Length": str(end - start + 1),
                },
            )
        return FileResponse(
            path,
            media_type=recording.audio_content_type or "application/octet-stream",
            headers={**headers, "Content-Length": str(size)},
        )

    content = await storage.read_file(recording.audio_object_key)
    return Response(
        content=content,
        media_type=recording.audio_content_type or "application/octet-stream",
        headers={**headers, "Content-Length": str(len(content))},
    )


@router.get("/minutes", response_model=list[MinuteListItem], summary="纪要聚合列表")
async def list_minutes(
    user: CurrentUser,
    course_id: uuid.UUID | None = None,
    status: str | None = None,
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
    db=Depends(get_db),
):
    """一次返回纪要及录音信息，避免列表页逐条查询；默认仅课堂录音。"""
    from app.models.recording import Minute, Recording

    stmt = (
        select(Minute, Recording.started_at, Recording.duration_sec)
        .join(Recording, Recording.id == Minute.recording_id)
        .where(Minute.user_id == user.id, Recording.purpose == "class")
    )
    if course_id:
        stmt = stmt.where(Minute.course_id == course_id)
    if status:
        stmt = stmt.where(Minute.status == status)
    rows = await db.execute(stmt.order_by(Recording.started_at.desc()).limit(limit))
    return [
        MinuteListItem(
            id=minute.id,
            recording_id=minute.recording_id,
            course_id=minute.course_id,
            topic=minute.topic,
            status=minute.status,
            summary=minute.summary,
            generated_at=minute.generated_at,
            edited_at=minute.edited_at,
            recording_started_at=started_at,
            duration_sec=duration_sec,
        )
        for minute, started_at, duration_sec in rows.all()
    ]


@router.get(
    "/recordings/{recording_id}/transcript",
    response_model=list[TranscriptSegmentOut],
    summary="获取转写分段",
)
async def get_transcript(recording_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """按 segment_no 升序返回带时间戳的字幕。"""
    return await service.list_transcripts(db, user.id, recording_id)


@router.put(
    "/recordings/{recording_id}/transcript",
    response_model=list[TranscriptSegmentOut],
    summary="保存/校正转写",
)
async def save_transcript(
    recording_id: uuid.UUID,
    data: TranscriptBulkUpdate,
    user: CurrentUser,
    db=Depends(get_db),
):
    """同序号更新、不存在则新增；replace_all=true 会清空旧分段，请谨慎使用。"""
    return await service.save_transcripts(db, user.id, recording_id, data)


@router.get(
    "/recordings/{recording_id}/minute", response_model=MinuteOut | None, summary="获取纪要"
)
async def get_minute(recording_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """没有纪要时返回 null；生成中可轮询本接口。"""
    return await service.get_minute(db, user.id, recording_id)


@router.post(
    "/recordings/{recording_id}/minute/generate",
    response_model=AsrJobResult | MinuteOut,
    status_code=202,
    summary="生成课堂纪要",
)
async def generate_minute(
    recording_id: uuid.UUID,
    user: CurrentUser,
    sync: Annotated[bool, Query(description="调试时可同步等待；生产建议 false")] = False,
    db=Depends(get_db),
):
    """基于已确认转写生成纪要；AI 未配置时返回 503，不生成模拟内容。"""
    recording = await service.get_recording(db, user.id, recording_id)
    await service.ensure_ai_processing_consent(db, recording)
    if not sync and settings.arq_enabled:
        # 先同步校验开关和转写文本，避免把必然失败的任务塞进队列。
        from app.services.flags import require_enabled

        await require_enabled(db, "minutes_enabled", "MINUTES_DISABLED", "课堂纪要功能暂时关闭")
        segments = await service.list_transcripts(db, user.id, recording_id)
        if not any(item.is_final and item.text.strip() for item in segments):
            raise AppError("TRANSCRIPT_EMPTY", "还没有可生成纪要的转写文本", 409)
    if sync or not settings.arq_enabled:
        return await service.generate_minute(db, user.id, recording_id)
    job_id = await enqueue_job("generate_minute_task", str(recording_id), str(user.id))
    return AsrJobResult(
        recording_id=recording_id,
        job_id=job_id,
        status="queued" if job_id else "not_queued",
        message=(
            "纪要生成任务已提交，请轮询纪要详情"
            if job_id
            else "后台队列暂不可用，未提交生成任务；可使用 sync=true 重试"
        ),
    )


@router.patch("/recordings/{recording_id}/minute", response_model=MinuteOut, summary="编辑纪要")
async def update_minute(
    recording_id: uuid.UUID,
    data: MinuteUpdate,
    user: CurrentUser,
    db=Depends(get_db),
):
    """用户修正主题、要点、重点、待办或关键词。"""
    return await service.update_minute(db, user.id, recording_id, data)


@router.post(
    "/recordings/{recording_id}/minute/confirm-todos",
    response_model=ConfirmMinuteTodosResult,
    summary="确认纪要待办并写入 DDL",
)
async def confirm_minute_todos(
    recording_id: uuid.UUID,
    data: ConfirmMinuteTodosRequest,
    user: CurrentUser,
    db=Depends(get_db),
):
    """只把用户选中的下标写入时间轴；同一纪要同一下标重复确认不会重复创建。"""
    created, skipped, ids = await service.confirm_minute_todos(
        db, user.id, recording_id, data.indexes, data.course_id
    )
    return ConfirmMinuteTodosResult(created_count=created, skipped_count=skipped, ddl_ids=ids)
