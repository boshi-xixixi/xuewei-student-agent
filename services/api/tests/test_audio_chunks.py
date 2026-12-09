"""音频分片上传与合并测试，不使用真实音频编码。"""

import io

from tests.conftest import auth_headers, create_test_user, login


async def test_audio_chunks_idempotent_and_complete(client):
    """重复上传同一 seq 不增加片数，缺片不能合并，补齐后状态为 uploaded。"""
    await create_test_user("chunks@example.com")
    headers = auth_headers(await login(client, "chunks@example.com"))
    created = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={"client_recording_id": "chunk-session-1", "consent_confirmed": True},
    )
    recording_id = created.json()["id"]
    url = f"/api/v1/recordings/{recording_id}/audio/chunks"

    async def upload(seq: int, payload: bytes):
        """上传指定序号的测试分片。"""
        return await client.post(
            url,
            headers=headers,
            data={"seq": str(seq)},
            files={"file": (f"{seq}.part", io.BytesIO(payload), "audio/mp4")},
        )

    first = await upload(0, b"first-")
    assert first.status_code == 200, first.text
    assert first.json()["total_received"] == 1
    assert first.json()["size_bytes"] == len(b"first-")
    duplicate = await upload(0, b"first-")
    assert duplicate.status_code == 200
    assert duplicate.json()["total_received"] == 1

    missing = await client.post(
        f"/api/v1/recordings/{recording_id}/audio/complete",
        headers=headers,
        json={"total_chunks": 2, "content_type": "audio/mp4"},
    )
    assert missing.status_code == 409
    assert missing.json()["error"]["code"] == "AUDIO_CHUNKS_INCOMPLETE"
    assert missing.json()["error"]["details"]["missing"] == [1]

    second = await upload(1, b"second")
    assert second.json()["total_received"] == 2
    complete = await client.post(
        f"/api/v1/recordings/{recording_id}/audio/complete",
        headers=headers,
        json={"total_chunks": 2, "content_type": "audio/mp4"},
    )
    assert complete.status_code == 200, complete.text
    assert complete.json()["status"] == "uploaded"
    assert complete.json()["uploaded_bytes"] == len(b"first-second")

    # 客户端丢失合并响应后重试，不应因分片已清理而报“不完整”。
    retried = await client.post(
        f"/api/v1/recordings/{recording_id}/audio/complete",
        headers=headers,
        json={"total_chunks": 2, "content_type": "audio/mp4"},
    )
    assert retried.status_code == 200, retried.text
    assert retried.json()["id"] == recording_id
    assert retried.json()["uploaded_bytes"] == len(b"first-second")


async def test_first_stop_is_idempotent_without_batch_asr_charge(client):
    """停止仅录音会话不扣课后 ASR；真正识别成功后才按音频时长结账。"""
    await create_test_user("stop-usage@example.com")
    headers = auth_headers(await login(client, "stop-usage@example.com"))
    created = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={
            "client_recording_id": "stop-session-1",
            "consent_confirmed": True,
            "asr_mode": "audio_only",
        },
    )
    assert created.status_code == 201, created.text
    recording_id = created.json()["id"]

    stopped = await client.post(
        f"/api/v1/recordings/{recording_id}/stop",
        headers=headers,
        json={"duration_sec": 125},
    )
    assert stopped.status_code == 200, stopped.text
    assert stopped.json()["duration_sec"] == 125

    retried = await client.post(
        f"/api/v1/recordings/{recording_id}/stop",
        headers=headers,
        json={"duration_sec": 125},
    )
    assert retried.status_code == 200, retried.text

    quota = await client.get("/api/v1/recordings/quota", headers=headers)
    assert quota.status_code == 200, quota.text
    assert quota.json()["batch_used_seconds"] == 0
