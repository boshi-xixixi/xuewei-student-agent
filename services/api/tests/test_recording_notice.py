"""录音、音频上传、转写和通知确认测试。"""

import io
from datetime import UTC, datetime

from tests.conftest import auth_headers, create_test_user, login


async def test_recording_idempotency_usage_and_audio(client):
    """重复创建/停止不重复计费，音频上传后可读取并删除。"""
    await create_test_user()
    headers = auth_headers(await login(client))
    payload = {
        "client_recording_id": "device-session-001",
        "asr_mode": "realtime",
        "consent_confirmed": True,
        # 额度按录音开始日统计，必须使用当天时间，避免跨日后断言失效。
        "started_at": datetime.now(UTC).isoformat(),
    }
    first = await client.post("/api/v1/recordings", headers=headers, json=payload)
    second = await client.post("/api/v1/recordings", headers=headers, json=payload)
    assert first.status_code == 201, first.text
    assert first.json()["id"] == second.json()["id"]
    recording_id = first.json()["id"]

    stop = await client.post(
        f"/api/v1/recordings/{recording_id}/stop",
        headers=headers,
        json={"duration_sec": 125},
    )
    assert stop.status_code == 200
    assert stop.json()["duration_sec"] == 125
    await client.post(
        f"/api/v1/recordings/{recording_id}/stop", headers=headers, json={"duration_sec": 125}
    )
    quota = await client.get("/api/v1/recordings/quota", headers=headers)
    assert quota.json()["realtime_used_seconds"] == 125
    assert quota.json()["realtime_used_minutes"] == 3

    audio = await client.post(
        f"/api/v1/recordings/{recording_id}/audio",
        headers=headers,
        files={"file": ("lesson.aac", io.BytesIO(b"fake-audio-bytes"), "audio/aac")},
    )
    assert audio.status_code == 200, audio.text
    assert audio.json()["uploaded_bytes"] == len(b"fake-audio-bytes")
    assert audio.json()["status"] == "uploaded"

    transcript = await client.put(
        f"/api/v1/recordings/{recording_id}/transcript",
        headers=headers,
        json={
            "segments": [
                {"segment_no": 0, "start_ms": 0, "end_ms": 1000, "text": "今天讲第三章。"}
            ],
            "replace_all": True,
        },
    )
    assert transcript.status_code == 200, transcript.text
    assert transcript.json()[0]["text"] == "今天讲第三章。"


async def test_recording_requires_consent_and_is_private(client):
    """未授权不能录音，其他用户不能读取录音。"""
    await create_test_user("a@example.com")
    headers_a = auth_headers(await login(client, "a@example.com"))
    denied = await client.post(
        "/api/v1/recordings",
        headers=headers_a,
        json={"client_recording_id": "no-consent", "consent_confirmed": False},
    )
    assert denied.status_code == 400

    created = await client.post(
        "/api/v1/recordings",
        headers=headers_a,
        json={
            "client_recording_id": "private",
            "consent_confirmed": True,
            "asr_mode": "audio_only",
        },
    )
    recording_id = created.json()["id"]
    await create_test_user("b@example.com")
    headers_b = auth_headers(await login(client, "b@example.com"))
    response = await client.get(f"/api/v1/recordings/{recording_id}", headers=headers_b)
    assert response.status_code == 404


async def test_manual_notice_confirmation_idempotent(client):
    """手动通知确认后生成 DDL，重复确认不重复创建。"""
    await create_test_user()
    headers = auth_headers(await login(client))
    notice = await client.post(
        "/api/v1/notices/manual",
        headers=headers,
        json={
            "raw_text": "请于 12 月 10 日 23:59 前提交第三章习题。",
            "tasks": [
                {
                    "title": "提交第三章习题",
                    "due_text": "12 月 10 日 23:59",
                    "due_at": "2026-12-10T15:59:00Z",
                    "evidence": "请于 12 月 10 日 23:59 前提交第三章习题。",
                }
            ],
        },
    )
    assert notice.status_code == 201, notice.text
    notice_id = notice.json()["id"]
    item_id = notice.json()["items"][0]["id"]

    confirmed = await client.post(
        f"/api/v1/notices/{notice_id}/confirm",
        headers=headers,
        json={"item_ids": [item_id]},
    )
    assert confirmed.status_code == 200, confirmed.text
    assert confirmed.json()["created_count"] == 1
    ddl_id = confirmed.json()["ddl_ids"][0]

    again = await client.post(
        f"/api/v1/notices/{notice_id}/confirm",
        headers=headers,
        json={"item_ids": [item_id]},
    )
    assert again.status_code == 200
    assert again.json()["created_count"] == 0
    assert again.json()["skipped_count"] == 1
    assert again.json()["ddl_ids"] == [ddl_id]

    ddls = await client.get("/api/v1/ddls", headers=headers)
    assert len(ddls.json()) == 1
    assert ddls.json()[0]["evidence"] == "请于 12 月 10 日 23:59 前提交第三章习题。"
