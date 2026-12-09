"""课程资料上传、下载、删除、类型限制和隐私测试。"""

from tests.conftest import auth_headers, create_test_user, login
from tests.test_academic import create_course_with_session, setup_semester


async def _course(client, headers):
    """创建用于资料测试的课程。"""
    semester_id = await setup_semester(client, headers)
    course, _ = await create_course_with_session(client, headers, semester_id)
    return course


async def test_material_upload_download_and_delete(client):
    """上传真实文本资料后可下载，删除后列表为空。"""
    await create_test_user()
    headers = auth_headers(await login(client))
    course = await _course(client, headers)
    content = b"chapter 8: partial derivatives"
    upload = await client.post(
        f"/api/v1/courses/{course['id']}/materials",
        headers=headers,
        files={"file": ("chapter8.txt", content, "text/plain")},
    )
    assert upload.status_code == 201, upload.text
    material = upload.json()
    assert material["original_name"] == "chapter8.txt"
    assert material["size_bytes"] == len(content)

    listing = await client.get(f"/api/v1/courses/{course['id']}/materials", headers=headers)
    assert listing.status_code == 200
    assert len(listing.json()) == 1

    download = await client.get(f"/api/v1/materials/{material['id']}/download", headers=headers)
    assert download.status_code == 200
    assert download.content == content

    deleted = await client.delete(f"/api/v1/materials/{material['id']}", headers=headers)
    assert deleted.status_code == 204
    after = await client.get(f"/api/v1/courses/{course['id']}/materials", headers=headers)
    assert after.json() == []


async def test_material_rejects_executable_and_hides_other_users(client):
    """拒绝白名单外文件，其他用户不能读取或删除资料。"""
    await create_test_user("a@example.com")
    headers_a = auth_headers(await login(client, "a@example.com"))
    course = await _course(client, headers_a)
    rejected = await client.post(
        f"/api/v1/courses/{course['id']}/materials",
        headers=headers_a,
        files={"file": ("virus.exe", b"not allowed", "application/octet-stream")},
    )
    assert rejected.status_code == 400
    assert rejected.json()["error"]["code"] == "MATERIAL_TYPE_NOT_ALLOWED"

    uploaded = await client.post(
        f"/api/v1/courses/{course['id']}/materials",
        headers=headers_a,
        files={"file": ("notes.pdf", b"%PDF-1.4", "application/pdf")},
    )
    assert uploaded.status_code == 201
    material_id = uploaded.json()["id"]

    await create_test_user("b@example.com")
    headers_b = auth_headers(await login(client, "b@example.com"))
    denied = await client.get(f"/api/v1/materials/{material_id}/download", headers=headers_b)
    assert denied.status_code == 404
    denied_delete = await client.delete(f"/api/v1/materials/{material_id}", headers=headers_b)
    assert denied_delete.status_code == 404
