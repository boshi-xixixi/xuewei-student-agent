"""实时转写 WebSocket 代理。

客户端协议：
1. 连接 /api/v1/ws/recordings/{id}（不要把 JWT 放 URL）。
2. 发送 {"type":"auth","token":"<access_token>"}。
3. 发送二进制 PCM 16k/16bit/单声道帧，或 JSON {"type":"audio","data":"<base64>","seq":1}。
4. 服务端返回 {"type":"transcript","segments":[...]} 与 {"type":"ready"}。
5. 发送 {"type":"stop"} 结束。
"""

import asyncio
import base64
import contextlib
import json
import logging
import ssl
import uuid

import certifi
import websockets
from fastapi import APIRouter, WebSocket, WebSocketDisconnect
from sqlalchemy import select

from app.core.config import settings
from app.core.database import SessionFactory
from app.core.errors import AppError
from app.core.security import decode_token
from app.core.time import now_utc
from app.models.user import User
from app.modules.recording import asr_protocol, service

router = APIRouter(tags=["实时转写"])


@router.websocket("/ws/recordings/{recording_id}")
async def recording_socket(websocket: WebSocket, recording_id: uuid.UUID):
    """建立客户端连接并在鉴权后双向转发 ASR 消息。"""
    await websocket.accept()
    try:
        auth_message = await websocket.receive_json()
        if auth_message.get("type") != "auth" or not auth_message.get("token"):
            await _fail(websocket, "AUTH_REQUIRED", "第一条消息必须是 auth")
            return
        payload = decode_token(auth_message["token"], "access")
        async with SessionFactory() as db:
            user = await db.get(User, uuid.UUID(payload["sub"]))
            if user is None or user.status != "active" or user.token_version != payload.get("ver"):
                await _fail(websocket, "UNAUTHORIZED", "登录状态已失效")
                return
            recording = await service.get_recording(db, user.id, recording_id)
            if recording.status in {"deleted", "failed"}:
                await _fail(websocket, "RECORDING_NOT_AVAILABLE", "录音会话不可用")
                return
            if recording.asr_mode != "realtime":
                await _fail(
                    websocket,
                    "ASR_MODE_MISMATCH",
                    "该录音不是实时转写模式，不能建立实时字幕连接",
                )
                return
            try:
                await service.ensure_ai_processing_consent(db, recording)
            except AppError as exc:
                await _fail(websocket, exc.code, exc.message)
                return

        if settings.asr_provider == "disabled" or not settings.asr_api_key:
            await _fail(
                websocket,
                "ASR_NOT_CONFIGURED",
                "实时转写未启用，可继续录音并在课后上传转写",
                close_code=1011,
            )
            return

        headers = {
            "X-Api-Key": settings.asr_api_key,
            "X-Api-Resource-Id": settings.asr_resource_id,
            "X-Api-Request-Id": str(uuid.uuid4()),
            "X-Api-Connect-Id": str(uuid.uuid4()),
            "X-Api-Sequence": "-1",
        }
        # 部分 macOS Python 的默认 CA 路径为空，显式使用 certifi，避免误报证书错误。
        ssl_context = ssl.create_default_context(cafile=certifi.where())
        async with websockets.connect(
            settings.asr_ws_url,
            additional_headers=headers,
            max_size=10 * 1024 * 1024,
            ssl=ssl_context,
        ) as upstream:
            await upstream.send(
                asr_protocol.build_full_request(str(user.id), model_name=settings.asr_model)
            )
            await websocket.send_json({"type": "ready", "recording_id": str(recording_id)})

            async def receive_upstream():
                """持续读取火山结果，解析后转发给客户端并保存最终分句。"""
                async for raw in upstream:
                    if isinstance(raw, str):
                        continue
                    message = asr_protocol.parse_server_message(raw)
                    if message.is_error:
                        await websocket.send_json(
                            {
                                "type": "error",
                                "code": "ASR_UPSTREAM_ERROR",
                                "message": message.payload,
                            }
                        )
                        continue
                    utterances = asr_protocol.extract_utterances(message.payload)
                    if utterances:
                        await websocket.send_json({"type": "transcript", "segments": utterances})
                        await _save_final_segments(recording_id, user.id, utterances)

            upstream_task = asyncio.create_task(receive_upstream())
            # 初始化 full request 已使用序号 1，音频包必须从 2 开始连续递增。
            sequence = 2
            try:
                while True:
                    message = await websocket.receive()
                    if message.get("type") == "websocket.disconnect":
                        break
                    if message.get("bytes") is not None:
                        pcm = message["bytes"]
                        # 16k/16bit/单声道：100ms = 3200 字节。
                        # 上游对音频包长度较敏感，统一分块并连续编号。
                        for offset in range(0, len(pcm), 3200):
                            chunk = pcm[offset : offset + 3200]
                            if chunk:
                                await upstream.send(
                                    asr_protocol.build_audio_request(chunk, sequence)
                                )
                                sequence += 1
                        continue
                    text = message.get("text")
                    if not text:
                        continue
                    data = json.loads(text)
                    if data.get("type") == "audio":
                        chunk = base64.b64decode(data.get("data", ""), validate=True)
                        for offset in range(0, len(chunk), 3200):
                            part = chunk[offset : offset + 3200]
                            if part:
                                await upstream.send(
                                    asr_protocol.build_audio_request(part, sequence)
                                )
                                sequence += 1
                    elif data.get("type") == "stop":
                        await upstream.send(
                            asr_protocol.build_audio_request(b"", sequence, is_last=True)
                        )
                        await websocket.send_json({"type": "stopped"})
                        break
                    elif data.get("type") == "ping":
                        await websocket.send_json({"type": "pong", "ts": now_utc().isoformat()})
            finally:
                upstream_task.cancel()
                with contextlib.suppress(asyncio.CancelledError):
                    await upstream_task
    except WebSocketDisconnect:
        return
    except AppError as exc:
        close_code = 1011 if exc.status_code >= 500 else 1008
        with contextlib.suppress(Exception):
            await _fail(websocket, exc.code, exc.message, close_code=close_code)
    except Exception as exc:
        logging.getLogger("uvicorn.error").exception("实时转写代理异常: %s", type(exc).__name__)
        reason = ""
        if isinstance(exc, websockets.ConnectionClosedError):
            received = exc.rcvd
            reason = received.reason if received is not None else "上游未返回关闭原因"
        with contextlib.suppress(Exception):
            await _fail(
                websocket,
                "WS_ERROR",
                f"实时转写连接中断：{type(exc).__name__} {reason}".strip(),
            )


async def _save_final_segments(recording_id, user_id, utterances: list[dict]) -> None:
    """把 definite 分句写入数据库；使用 upsert 避免上游重复结果产生重复字幕。"""
    finals = [item for item in utterances if item.get("definite")]
    if not finals:
        return
    async with SessionFactory() as db:
        recording = await db.get(service.Recording, recording_id)
        if recording is None:
            return
        # 以当前最大序号追加；上游全量/增量模式不同，这里只保存确定句，重复文本由前端校正。
        existing = await db.scalar(
            select(service.TranscriptSegment)
            .where(service.TranscriptSegment.recording_id == recording_id)
            .order_by(service.TranscriptSegment.segment_no.desc())
        )
        next_no = (existing.segment_no + 1) if existing else 0
        for item in finals:
            duplicate = await db.scalar(
                select(service.TranscriptSegment).where(
                    service.TranscriptSegment.recording_id == recording_id,
                    service.TranscriptSegment.start_ms == item["start_ms"],
                    service.TranscriptSegment.text == item["text"],
                )
            )
            if duplicate:
                continue
            db.add(
                service.TranscriptSegment(
                    recording_id=recording_id,
                    user_id=user_id,
                    segment_no=next_no,
                    start_ms=item["start_ms"],
                    end_ms=item["end_ms"],
                    text=item["text"],
                    is_final=True,
                )
            )
            next_no += 1
        await db.commit()


async def _fail(websocket: WebSocket, code: str, message: str, close_code: int = 1008) -> None:
    """发送可读错误后关闭连接，避免客户端无限重连。"""
    await websocket.send_json({"type": "error", "code": code, "message": message})
    await websocket.close(code=close_code)
