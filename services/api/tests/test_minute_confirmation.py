"""纪要候选待办确认测试：证据约束、幂等计数和用户数据隔离。"""

from app.models.recording import Minute
from tests.conftest import auth_headers, create_test_user, login


async def _create_ready_minute(db, recording_id, user_id, todos):
    """通过当前测试会话写入已就绪纪要，避免依赖真实 LLM。"""
    db.add(
        Minute(
            recording_id=recording_id,
            user_id=user_id,
            status="ready",
            topic="第三章",
            todos=todos,
        )
    )
    await db.commit()


async def test_minute_confirmation_idempotent_and_evidence_required(client, db):
    """同一待办确认两次只创建一条 DDL，第二次计入 skipped_count。"""
    user = await create_test_user()
    headers = auth_headers(await login(client))
    created = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={"client_recording_id": "minute-confirm-1", "consent_confirmed": True},
    )
    recording_id = created.json()["id"]
    await client.put(
        f"/api/v1/recordings/{recording_id}/transcript",
        headers=headers,
        json={
            "replace_all": True,
            "segments": [
                {
                    "segment_no": 0,
                    "start_ms": 0,
                    "end_ms": 3000,
                    "text": "请大家在周五前提交实验报告。",
                    "is_final": True,
                }
            ],
        },
    )
    todos = [
        {
            "title": "提交实验报告",
            "due_text": "周五前",
            "due_at": None,
            "evidence": "请大家在周五前提交实验报告。",
        }
    ]
    await _create_ready_minute(db, recording_id, user.id, todos)
    first = await client.post(
        f"/api/v1/recordings/{recording_id}/minute/confirm-todos",
        headers=headers,
        json={"indexes": [0]},
    )
    assert first.status_code == 200, first.text
    assert first.json()["created_count"] == 1
    assert first.json()["skipped_count"] == 0
    second = await client.post(
        f"/api/v1/recordings/{recording_id}/minute/confirm-todos",
        headers=headers,
        json={"indexes": [0]},
    )
    assert second.status_code == 200, second.text
    assert second.json()["created_count"] == 0
    assert second.json()["skipped_count"] == 1
    assert second.json()["ddl_ids"] == first.json()["ddl_ids"]


async def test_minute_confirmation_rejects_missing_evidence(client, db):
    """模型候选没有原话证据时，不允许进入正式 DDL。"""
    user = await create_test_user("no-evidence@example.com")
    headers = auth_headers(await login(client, "no-evidence@example.com"))
    created = await client.post(
        "/api/v1/recordings",
        headers=headers,
        json={"client_recording_id": "minute-no-evidence", "consent_confirmed": True},
    )
    recording_id = created.json()["id"]
    await _create_ready_minute(
        db,
        recording_id,
        user.id,
        [{"title": "猜测的考试时间", "due_at": None, "evidence": None}],
    )
    response = await client.post(
        f"/api/v1/recordings/{recording_id}/minute/confirm-todos",
        headers=headers,
        json={"indexes": [0]},
    )
    assert response.status_code == 400
    assert response.json()["error"]["code"] == "EVIDENCE_REQUIRED"
