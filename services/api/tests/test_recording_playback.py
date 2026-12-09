"""录音原音 Range 回放、用途隔离、纪要列表和课程删除测试。"""

import io

from tests.conftest import auth_headers, create_test_user, login


async def test_audio_range_and_purpose_filter(client):
    """上传后可鉴权播放；Range 返回 206，语音提问不进入默认课堂列表。"""
    await create_test_user("playback@example.com")
    headers = auth_headers(await login(client, "playback@example.com"))
    created = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={
            "client_recording_id": "playback-1",
            "consent_confirmed": True,
            "purpose": "class",
        },
    )
    recording_id = created.json()["id"]
    content = b"0123456789abcdef"
    upload = await client.post(
        f"/api/v1/recordings/{recording_id}/audio",
        headers=headers,
        files={"file": ("lesson.m4a", io.BytesIO(content), "audio/mp4")},
    )
    assert upload.status_code == 200, upload.text

    full = await client.get(f"/api/v1/recordings/{recording_id}/audio", headers=headers)
    assert full.status_code == 200
    assert full.content == content
    assert full.headers["accept-ranges"] == "bytes"

    partial = await client.get(
        f"/api/v1/recordings/{recording_id}/audio",
        headers={**headers, "Range": "bytes=2-5"},
    )
    assert partial.status_code == 206
    assert partial.content == b"2345"
    assert partial.headers["content-range"] == "bytes 2-5/16"

    voice = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={
            "client_recording_id": "voice-1",
            "consent_confirmed": True,
            "purpose": "voice_question",
            "asr_mode": "realtime",
        },
    )
    assert voice.status_code == 201
    classes = await client.get("/api/v1/recordings?purpose=class", headers=headers)
    assert [item["purpose"] for item in classes.json()] == ["class"]
    all_items = await client.get("/api/v1/recordings?purpose=all", headers=headers)
    assert len(all_items.json()) == 2

    stopped = await client.post(
        f"/api/v1/recordings/{voice.json()['id']}/stop",
        headers=headers,
        json={"duration_sec": 42},
    )
    assert stopped.status_code == 200, stopped.text
    quota = await client.get("/api/v1/recordings/quota", headers=headers)
    assert quota.status_code == 200
    assert quota.json()["voice_question_seconds"] == 42
    assert quota.json()["realtime_used_seconds"] == 0

    rejected_minute = await client.post(
        f"/api/v1/recordings/{voice.json()['id']}/minute/generate?sync=true",
        headers=headers,
    )
    assert rejected_minute.status_code == 409
    assert rejected_minute.json()["error"]["code"] == "MINUTE_ONLY_CLASS_RECORDING"


async def test_minute_list_and_course_delete(client, db):
    """纪要聚合列表不需要逐条查询；删除课程返回 204 且课程列表不再包含。"""
    from app.models.recording import Minute, Recording
    from tests.test_academic import create_course_with_session, setup_semester

    await create_test_user("minute-list@example.com")
    headers = auth_headers(await login(client, "minute-list@example.com"))
    semester_id = await setup_semester(client, headers)
    course, _ = await create_course_with_session(client, headers, semester_id)
    created = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={"client_recording_id": "minute-1", "consent_confirmed": True},
    )
    recording_id = created.json()["id"]
    recording = await db.get(Recording, recording_id)
    db.add(
        Minute(
            recording_id=recording.id,
            user_id=recording.user_id,
            course_id=course["id"],
            status="ready",
            topic="第三章",
            summary="偏导数",
        )
    )
    await db.commit()
    listing = await client.get("/api/v1/minutes?course_id=" + course["id"], headers=headers)
    assert listing.status_code == 200, listing.text
    assert listing.json()[0]["topic"] == "第三章"
    assert listing.json()[0]["recording_id"] == recording_id

    deleted = await client.delete(f"/api/v1/courses/{course['id']}", headers=headers)
    assert deleted.status_code == 204, deleted.text
    courses = await client.get("/api/v1/courses", headers=headers)
    assert all(item["id"] != course["id"] for item in courses.json())
