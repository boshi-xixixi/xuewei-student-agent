"""推送设备归属测试。"""

from sqlalchemy import select

from app.models.user import DeviceToken, User
from tests.conftest import auth_headers, create_test_user, login


async def test_device_token_transfers_between_users(client, db):
    """同一设备换账号登录后只保留最新用户归属，避免向上一账号误推送。"""
    await create_test_user("device-a@example.com")
    await create_test_user("device-b@example.com")
    headers_a = auth_headers(await login(client, "device-a@example.com"))
    headers_b = auth_headers(await login(client, "device-b@example.com"))
    token = "registration-id-shared-device"

    first = await client.post(
        "/api/v1/devices", headers=headers_a, json={"platform": "android", "token": token}
    )
    assert first.status_code == 204, first.text
    second = await client.post(
        "/api/v1/devices", headers=headers_b, json={"platform": "android", "token": token}
    )
    assert second.status_code == 204, second.text

    devices = list(await db.scalars(select(DeviceToken).where(DeviceToken.token == token)))
    assert len(devices) == 1
    user_b = await db.scalar(select(User).where(User.email == "device-b@example.com"))
    assert devices[0].user_id == user_b.id
    assert devices[0].active is True
