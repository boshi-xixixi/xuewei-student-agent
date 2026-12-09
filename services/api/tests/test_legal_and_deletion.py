"""协议确认、录音 AI 授权、永久注销和对象删除队列测试。"""

from datetime import timedelta

from sqlalchemy import select

from app.core.time import now_utc
from app.models.legal import PendingObjectDeletion, RecordingConsent, UserConsent
from app.models.recording import Recording
from app.models.user import User
from app.modules.legal.documents import PRIVACY_VERSION, TERMS_VERSION
from app.workers.main import cleanup_expired_audio
from tests.conftest import auth_headers, create_test_user, login


async def test_legal_documents_public_and_consent_idempotent(client, db):
    """公开协议可读；首次登录需确认，重复提交不产生重复版本记录。"""
    terms = await client.get("/api/v1/legal/documents/terms")
    privacy = await client.get("/api/v1/legal/documents/privacy")
    assert terms.status_code == 200
    assert terms.json()["version"] == TERMS_VERSION
    assert privacy.status_code == 200
    assert privacy.json()["version"] == PRIVACY_VERSION
    unknown = await client.get("/api/v1/legal/documents/unknown")
    assert unknown.status_code == 404

    await create_test_user("legal@example.com")
    headers = auth_headers(await login(client, "legal@example.com"))
    status = await client.get("/api/v1/users/me/legal-status", headers=headers)
    assert status.status_code == 200
    assert status.json()["needs_acceptance"] is True

    minor_rejected = await client.post(
        "/api/v1/users/me/consents",
        headers=headers,
        json={
            "terms_version": TERMS_VERSION,
            "privacy_version": PRIVACY_VERSION,
            "age_group": "under_14",
            "guardian_confirmed": False,
        },
    )
    assert minor_rejected.status_code == 422

    payload = {
        "terms_version": TERMS_VERSION,
        "privacy_version": PRIVACY_VERSION,
        "age_group": "adult",
        "guardian_confirmed": False,
        "platform": "pytest",
    }
    accepted = await client.post("/api/v1/users/me/consents", headers=headers, json=payload)
    assert accepted.status_code == 200, accepted.text
    assert accepted.json()["needs_acceptance"] is False
    again = await client.post("/api/v1/users/me/consents", headers=headers, json=payload)
    assert again.status_code == 200
    user = await db.scalar(select(User).where(User.email == "legal@example.com"))
    rows = list(await db.scalars(select(UserConsent).where(UserConsent.user_id == user.id)))
    assert len(rows) == 2

    stale = await client.post(
        "/api/v1/users/me/consents",
        headers=headers,
        json={**payload, "terms_version": "old-version"},
    )
    assert stale.status_code == 409


async def test_recording_ai_consent_required_and_granted(client, db):
    """仅录音可不授权 AI；转写被拦截后可补充授权并重试。"""
    await create_test_user("recording-consent@example.com")
    headers = auth_headers(await login(client, "recording-consent@example.com"))
    created = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={
            "client_recording_id": "no-ai-audio-only",
            "asr_mode": "audio_only",
            "consent_confirmed": True,
            "participants_confirmed": True,
            "upload_confirmed": True,
            "ai_processing_confirmed": False,
        },
    )
    assert created.status_code == 201, created.text
    recording_id = created.json()["id"]
    consent = await db.scalar(
        select(RecordingConsent).where(RecordingConsent.recording_id == recording_id)
    )
    assert consent is not None
    assert consent.ai_processing_confirmed is False

    denied_realtime = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={
            "client_recording_id": "no-ai-realtime",
            "asr_mode": "realtime",
            "consent_confirmed": True,
            "participants_confirmed": True,
            "upload_confirmed": True,
            "ai_processing_confirmed": False,
        },
    )
    assert denied_realtime.status_code == 400
    assert denied_realtime.json()["error"]["code"] == "AI_CONSENT_REQUIRED"

    recording = await db.get(Recording, recording_id)
    recording.audio_object_key = "recordings/test/audio.wav"
    await db.commit()
    blocked = await client.post(
        f"/api/v1/recordings/{recording_id}/transcribe?sync=true", headers=headers
    )
    assert blocked.status_code == 409
    assert blocked.json()["error"]["code"] == "AI_CONSENT_REQUIRED"

    granted = await client.post(
        f"/api/v1/recordings/{recording_id}/ai-consent",
        headers=headers,
        json={"confirmed": True, "privacy_version": PRIVACY_VERSION},
    )
    assert granted.status_code == 204
    allowed = await client.post(
        f"/api/v1/recordings/{recording_id}/transcribe?sync=true", headers=headers
    )
    # 授权已通过；后续失败只能来自不存在的测试音频或 ASR，而不是授权校验。
    assert allowed.json().get("error", {}).get("code") != "AI_CONSENT_REQUIRED"


async def test_audio_retention_uses_expiration_and_queue(client, db):
    """到期时间早于当前时间即清理，不再额外等待 90 天；对象删除记录可追踪。"""
    user = await create_test_user("retention@example.com")
    recording = Recording(
        user_id=user.id,
        client_recording_id="expired-audio",
        asr_mode="audio_only",
        purpose="class",
        started_at=now_utc(),
        consent_confirmed=True,
        audio_object_key="recordings/test/expired.wav",
        retention_expires_at=now_utc() - timedelta(minutes=1),
    )
    db.add(recording)
    await db.commit()

    result = await cleanup_expired_audio(db)
    assert result["audio_cleared"] == 1
    assert result["deleted"] == 1
    refreshed = await db.get(Recording, recording.id)
    assert refreshed.audio_object_key is None
    pending = list(await db.scalars(select(PendingObjectDeletion)))
    assert pending == []


async def test_permanent_delete_enqueues_objects_and_removes_user(client, db):
    """永久注销与可恢复停用分离；账号删除后对象键仍保留在删除队列。"""
    await create_test_user("permanent@example.com")
    headers = auth_headers(await login(client, "permanent@example.com"))
    user = await db.scalar(select(User).where(User.email == "permanent@example.com"))
    db.add(
        Recording(
            user_id=user.id,
            client_recording_id="delete-with-user",
            asr_mode="audio_only",
            started_at=now_utc(),
            consent_confirmed=True,
            audio_object_key="recordings/test/delete-with-user.wav",
        )
    )
    await db.commit()

    rejected = await client.post(
        "/api/v1/account/delete-permanently",
        headers=headers,
        json={"password": "test12345", "confirmation": "DELETE"},
    )
    assert rejected.status_code == 422
    deleted = await client.post(
        "/api/v1/account/delete-permanently",
        headers=headers,
        json={"password": "test12345", "confirmation": "PERMANENT_DELETE"},
    )
    assert deleted.status_code == 204, deleted.text
    assert await db.get(User, user.id) is None
    pending = await db.scalar(
        select(PendingObjectDeletion).where(
            PendingObjectDeletion.object_key == "recordings/test/delete-with-user.wav"
        )
    )
    assert pending is not None
    assert pending.user_id == user.id
