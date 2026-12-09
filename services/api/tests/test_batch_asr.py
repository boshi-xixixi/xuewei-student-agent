"""课后 ASR 状态机、幂等和用量测试；外部识别与音频解码均使用测试替身。"""

import io
import uuid

from app.core.config import settings
from app.modules.recording import batch_asr
from tests.conftest import auth_headers, create_test_user, login


def _enable_fake_asr_configuration(monkeypatch):
    """为使用测试替身的状态机用例提供最小配置，避免读取开发者本机 .env。"""
    monkeypatch.setattr(settings, "asr_provider", "volc")
    monkeypatch.setattr(settings, "asr_api_key", "test-asr-key-not-used")
    monkeypatch.setattr(settings, "asr_resource_id", "test-resource")


async def _create_audio_recording(client, headers, recording_id=None):
    """创建会话并上传一段测试字节，不要求它是真实可解码音频。"""
    response = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={
            "client_recording_id": recording_id or f"asr-{uuid.uuid4().hex}",
            "consent_confirmed": True,
            "asr_mode": "batch",
        },
    )
    assert response.status_code == 201, response.text
    recording_id = response.json()["id"]
    upload = await client.post(
        f"/api/v1/recordings/{recording_id}/audio",
        headers=headers,
        files={"file": ("lesson.m4a", io.BytesIO(b"fake-audio"), "audio/mp4")},
    )
    assert upload.status_code == 200, upload.text
    return recording_id


async def test_transcribe_requires_audio_and_configuration(client, monkeypatch):
    """未上传音频或未配置 ASR 时不能伪造转写成功。"""
    await create_test_user("asr-validation@example.com")
    headers = auth_headers(await login(client, "asr-validation@example.com"))
    created = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={"client_recording_id": "asr-no-audio", "consent_confirmed": True},
    )
    recording_id = created.json()["id"]
    missing = await client.post(
        f"/api/v1/recordings/{recording_id}/transcribe?sync=true", headers=headers
    )
    assert missing.status_code == 409
    assert missing.json()["error"]["code"] == "AUDIO_NOT_UPLOADED"

    uploaded_id = await _create_audio_recording(client, headers, "asr-unconfigured")
    monkeypatch.setattr(settings, "asr_provider", "disabled")
    response = await client.post(
        f"/api/v1/recordings/{uploaded_id}/transcribe?sync=true", headers=headers
    )
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "ASR_NOT_CONFIGURED"


async def test_batch_asr_success_idempotent_and_usage_once(client, db, monkeypatch, tmp_path):
    """模拟 ASR 成功后写时间轴；重复运行替换同一批 ASR 段且不重复记用量。"""
    await create_test_user("asr-success@example.com")
    headers = auth_headers(await login(client, "asr-success@example.com"))
    recording_id = await _create_audio_recording(client, headers)
    recording_uuid = uuid.UUID(recording_id)

    async def fake_probe(recording, work_dir):
        """返回固定时长和临时 PCM 路径，跳过 ffmpeg。"""
        pcm = tmp_path / "fake.pcm"
        pcm.write_bytes(b"pcm")
        return batch_asr.AudioProbe(duration_sec=125, pcm_path=pcm, audio_hash="hash-a")

    async def fake_transcribe(recording, probe, user_id):
        """返回两条确定的测试分句，不访问外部服务。"""
        return [
            batch_asr.AsrTranscriptItem("第一章介绍", 0, 1200),
            batch_asr.AsrTranscriptItem("作业是课后第三题", 1200, 2600),
        ]

    _enable_fake_asr_configuration(monkeypatch)
    monkeypatch.setattr(batch_asr, "probe_and_convert_audio", fake_probe)
    monkeypatch.setattr(batch_asr, "transcribe_audio", fake_transcribe)
    response = await client.post(
        f"/api/v1/recordings/{recording_id}/transcribe?sync=true", headers=headers
    )
    assert response.status_code == 202, response.text
    assert response.json()["status"] == "completed"

    detail = await client.get(f"/api/v1/recordings/{recording_id}", headers=headers)
    assert detail.json()["asr_status"] == "completed"
    segments = await client.get(f"/api/v1/recordings/{recording_id}/transcript", headers=headers)
    assert segments.status_code == 200
    assert [item["text"] for item in segments.json()] == ["第一章介绍", "作业是课后第三题"]

    # 直接再跑一次任务，模拟 ARQ 重投；ASR 段不能翻倍。
    # 测试请求使用覆盖会话；这里通过同一 db 调用服务，避免连接到开发库。
    from sqlalchemy import select

    from app.models.user import User
    from app.modules.recording.batch_asr import run_transcription

    user = await db.scalar(select(User).where(User.email == "asr-success@example.com"))
    await run_transcription(db, recording_uuid, user.id)
    segments_again = await client.get(
        f"/api/v1/recordings/{recording_id}/transcript", headers=headers
    )
    assert len(segments_again.json()) == 2
    quota = await client.get("/api/v1/recordings/quota", headers=headers)
    assert quota.json()["batch_used_seconds"] == 125

    # 已完成时默认幂等返回，不再次调用供应商。
    repeated = await client.post(f"/api/v1/recordings/{recording_id}/transcribe", headers=headers)
    assert repeated.status_code == 202
    assert repeated.json()["status"] == "completed"


async def test_batch_asr_failure_is_retryable(client, db, monkeypatch, tmp_path):
    """供应商失败后状态为 failed；恢复后重试成功，且不留下半成品分句。"""
    await create_test_user("asr-retry@example.com")
    headers = auth_headers(await login(client, "asr-retry@example.com"))
    recording_id = await _create_audio_recording(client, headers)

    async def fake_probe(recording, work_dir):
        """返回可复用的测试音频探测结果。"""
        pcm = tmp_path / "retry.pcm"
        pcm.write_bytes(b"pcm")
        return batch_asr.AudioProbe(90, pcm, "hash-retry")

    calls = {"count": 0}

    async def flaky_transcribe(recording, probe, user_id):
        """第一次返回可重试上游错误，第二次成功。"""
        calls["count"] += 1
        if calls["count"] == 1:
            from app.core.errors import AppError

            raise AppError("ASR_UNAVAILABLE", "临时不可用", 503)
        return [batch_asr.AsrTranscriptItem("重试成功", 0, 1000)]

    _enable_fake_asr_configuration(monkeypatch)
    monkeypatch.setattr(batch_asr, "probe_and_convert_audio", fake_probe)
    monkeypatch.setattr(batch_asr, "transcribe_audio", flaky_transcribe)
    first = await client.post(
        f"/api/v1/recordings/{recording_id}/transcribe?sync=true", headers=headers
    )
    assert first.status_code == 503
    detail = await client.get(f"/api/v1/recordings/{recording_id}", headers=headers)
    assert detail.json()["asr_status"] == "failed"
    assert "ASR_UNAVAILABLE" in detail.json()["failure_reason"]

    second = await client.post(
        f"/api/v1/recordings/{recording_id}/transcribe?sync=true", headers=headers
    )
    assert second.status_code == 202, second.text
    assert second.json()["status"] == "completed"
    segments = await client.get(f"/api/v1/recordings/{recording_id}/transcript", headers=headers)
    assert [item["text"] for item in segments.json()] == ["重试成功"]
