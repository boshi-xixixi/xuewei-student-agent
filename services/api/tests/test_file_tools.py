"""文件工具箱集成测试：真实小文件处理、权限、幂等、OCR mock 和对象清理。"""

import io
from datetime import timedelta

import pytest
from PIL import Image
from pypdf import PdfReader, PdfWriter
from pypdf.generic import NameObject, TextStringObject
from sqlalchemy import func, select

import app.models.file_tool  # noqa: F401  # 确保 FileJob 注册到 Base.metadata
from app.core.time import now_utc
from app.main import app
from app.models.file_tool import FileJob
from app.models.legal import PendingObjectDeletion
from app.modules.file_tool import service as file_tool_service
from app.modules.file_tool.router import router as file_tool_router
from app.workers import file_tasks
from app.workers.file_tasks import cleanup_expired_file_jobs, process_file_job
from tests.conftest import (
    TestSessionFactory,
    auth_headers,
    create_test_user,
    login,
)

# 主 Agent 尚未修改 app/main.py 时，仅在测试进程内补注册路由；正式注册后不重复挂载。
if not any(getattr(route, "path", None) == "/api/v1/file-tools/jobs" for route in app.routes):
    app.include_router(file_tool_router, prefix="/api/v1")


@pytest.fixture(autouse=True)
async def isolated_worker_database():
    """让直接调用的 Worker 使用 NullPool 测试会话，避免跨事件循环复用连接。"""
    original_factory = file_tasks.SessionFactory
    file_tasks.SessionFactory = TestSessionFactory
    try:
        yield
    finally:
        file_tasks.SessionFactory = original_factory


def make_pdf(labels: list[str]) -> bytes:
    """生成带自定义页标签的小 PDF，用于验证合并顺序和拆分页码。"""
    writer = PdfWriter()
    for label in labels:
        page = writer.add_blank_page(width=200, height=200)
        page[NameObject("/XueweiLabel")] = TextStringObject(label)
    output = io.BytesIO()
    writer.write(output)
    writer.close()
    return output.getvalue()


def make_image(color: str = "white", image_format: str = "PNG") -> bytes:
    """生成真实可解码的小图片，避免使用伪造文件头。"""
    image = Image.new("RGB", (24, 32), color=color)
    output = io.BytesIO()
    image.save(output, format=image_format)
    return output.getvalue()


def upload_file(name: str, content: bytes, content_type: str) -> tuple:
    """构造 httpx 多文件字段。"""
    return "files", (name, content, content_type)


async def create_headers(client, email: str) -> dict:
    """创建用户并通过当前测试 HTTP 客户端登录。"""
    await create_test_user(email)
    token = await login(client, email)
    return auth_headers(token)


async def create_job(
    client,
    headers: dict,
    operation: str,
    files: list[tuple],
    *,
    options: str | None = None,
    client_job_id: str | None = None,
):
    """调用 multipart 创建任务接口。"""
    data = {"operation": operation}
    if options is not None:
        data["options"] = options
    if client_job_id is not None:
        data["client_job_id"] = client_job_id
    return await client.post("/api/v1/file-tools/jobs", headers=headers, data=data, files=files)


def page_labels(content: bytes) -> list[str]:
    """读取测试 PDF 的自定义页标签。"""
    return [str(page.get("/XueweiLabel")) for page in PdfReader(io.BytesIO(content)).pages]


async def test_image_to_pdf_download_permission_idempotency_and_delete(client, db):
    """两张图片按顺序转 PDF；结果仅本人可下载，幂等键不重复建任务，删除进入对象队列。"""
    headers_a = await create_headers(client, "file-a@example.com")
    headers_b = await create_headers(client, "file-b@example.com")
    files = [
        upload_file("one.png", make_image("red"), "image/png"),
        upload_file("two.png", make_image("blue"), "image/png"),
    ]
    created = await create_job(
        client,
        headers_a,
        "image_to_pdf",
        files,
        client_job_id="image-job-1",
    )
    assert created.status_code == 201, created.text
    job = created.json()
    assert job["status"] == "queued"
    assert job["page_count"] == 0
    assert "result_key" not in job and "input_keys" not in job

    # 相同幂等键直接返回原任务，即使再次上传不同文件也不创建第二条记录。
    repeated = await create_job(
        client,
        headers_a,
        "image_to_pdf",
        [upload_file("other.png", make_image("green"), "image/png")],
        client_job_id="image-job-1",
    )
    assert repeated.status_code == 201, repeated.text
    assert repeated.json()["id"] == job["id"]
    count = await db.scalar(select(func.count()).select_from(FileJob))
    assert count == 1

    # 未执行前不能下载，也不返回伪造空 PDF。
    early = await client.get(f"/api/v1/file-tools/jobs/{job['id']}/download", headers=headers_a)
    assert early.status_code == 409
    assert early.json()["error"]["code"] == "FILE_RESULT_NOT_READY"

    processed = await process_file_job(None, job["id"])
    assert processed["status"] == "succeeded", processed
    assert processed["page_count"] == 2
    # 重复投递已成功任务不再次生成或改变状态。
    assert (await process_file_job(None, job["id"]))["status"] == "ignored"

    detail = await client.get(f"/api/v1/file-tools/jobs/{job['id']}", headers=headers_a)
    assert detail.status_code == 200
    assert detail.json()["status"] == "succeeded"
    assert detail.json()["page_count"] == 2
    assert detail.json()["result_content_type"] == "application/pdf"
    assert detail.json()["expires_at"] is not None

    download = await client.get(f"/api/v1/file-tools/jobs/{job['id']}/download", headers=headers_a)
    assert download.status_code == 200, download.text
    assert download.content.startswith(b"%PDF-")
    assert len(PdfReader(io.BytesIO(download.content)).pages) == 2
    assert "attachment" in download.headers["content-disposition"]

    denied = await client.get(f"/api/v1/file-tools/jobs/{job['id']}", headers=headers_b)
    assert denied.status_code == 404
    denied_download = await client.get(
        f"/api/v1/file-tools/jobs/{job['id']}/download", headers=headers_b
    )
    assert denied_download.status_code == 404
    denied_delete = await client.delete(f"/api/v1/file-tools/jobs/{job['id']}", headers=headers_b)
    assert denied_delete.status_code == 404

    listing = await client.get(
        "/api/v1/file-tools/jobs?page=1&page_size=10&status=succeeded",
        headers=headers_a,
    )
    assert listing.status_code == 200
    assert listing.json()["meta"]["total"] == 1
    assert listing.json()["items"][0]["id"] == job["id"]

    semester = await client.post(
        "/api/v1/semesters",
        headers=headers_a,
        json={
            "name": "文件导入学期",
            "start_date": "2026-09-07",
            "end_date": "2027-01-17",
            "total_weeks": 19,
        },
    )
    assert semester.status_code == 201, semester.text
    course = await client.post(
        "/api/v1/courses",
        headers=headers_a,
        json={"semester_id": semester.json()["id"], "name": "文件处理测试课"},
    )
    assert course.status_code == 201, course.text
    imported = await client.post(
        f"/api/v1/file-tools/jobs/{job['id']}/import-material?course_id={course.json()['id']}",
        headers=headers_a,
    )
    assert imported.status_code == 200, imported.text
    assert imported.json()["parse_status"] == "uploaded"

    deleted = await client.delete(f"/api/v1/file-tools/jobs/{job['id']}", headers=headers_a)
    assert deleted.status_code == 204
    missing = await client.get(f"/api/v1/file-tools/jobs/{job['id']}", headers=headers_a)
    assert missing.status_code == 404

    async with TestSessionFactory() as session:
        pending = list(await session.scalars(select(PendingObjectDeletion)))
    assert len(pending) == 3  # 两个输入 + 一个结果
    assert all(item.user_id for item in pending)


async def test_pdf_merge_split_and_parameter_validation(client):
    """合并保持上传顺序，拆分支持多段页码；越界、重复页、数量和伪造图片被拒绝。"""
    headers = await create_headers(client, "file-pdf@example.com")

    merge = await create_job(
        client,
        headers,
        "pdf_merge",
        [
            upload_file("a.pdf", make_pdf(["A"]), "application/pdf"),
            upload_file("bc.pdf", make_pdf(["B", "C"]), "application/pdf"),
        ],
        client_job_id="merge-1",
    )
    assert merge.status_code == 201, merge.text
    merge_id = merge.json()["id"]
    assert (await process_file_job(None, merge_id))["status"] == "succeeded"
    merged = await client.get(f"/api/v1/file-tools/jobs/{merge_id}/download", headers=headers)
    assert merged.status_code == 200
    assert page_labels(merged.content) == ["A", "B", "C"]

    five_pages = make_pdf(["1", "2", "3", "4", "5"])
    split = await create_job(
        client,
        headers,
        "pdf_split",
        [upload_file("all.pdf", five_pages, "application/pdf")],
        options='{"pages":"1-3,5"}',
    )
    assert split.status_code == 201, split.text
    split_id = split.json()["id"]
    assert (await process_file_job(None, split_id))["status"] == "succeeded"
    extracted = await client.get(f"/api/v1/file-tools/jobs/{split_id}/download", headers=headers)
    assert page_labels(extracted.content) == ["1", "2", "3", "5"]

    out_of_range = await create_job(
        client,
        headers,
        "pdf_split",
        [upload_file("all.pdf", five_pages, "application/pdf")],
        options='{"pages":"4-6"}',
    )
    assert out_of_range.status_code == 422
    assert out_of_range.json()["error"]["code"] == "FILE_PAGES_OUT_OF_RANGE"

    duplicated = await create_job(
        client,
        headers,
        "pdf_split",
        [upload_file("all.pdf", five_pages, "application/pdf")],
        options='{"pages":"1-2,2"}',
    )
    assert duplicated.status_code == 422
    assert duplicated.json()["error"]["code"] == "FILE_PAGES_DUPLICATED"

    missing_pages = await create_job(
        client,
        headers,
        "pdf_split",
        [upload_file("all.pdf", five_pages, "application/pdf")],
    )
    assert missing_pages.status_code == 422
    assert missing_pages.json()["error"]["code"] == "FILE_PAGES_REQUIRED"

    one_for_merge = await create_job(
        client,
        headers,
        "pdf_merge",
        [upload_file("a.pdf", make_pdf(["A"]), "application/pdf")],
    )
    assert one_for_merge.status_code == 422
    assert one_for_merge.json()["error"]["code"] == "FILE_COUNT_INVALID"

    bad_image = await create_job(
        client,
        headers,
        "image_to_pdf",
        [upload_file("fake.png", b"not-an-image", "image/png")],
    )
    assert bad_image.status_code == 422
    assert bad_image.json()["error"]["code"] == "IMAGE_INVALID"

    wrong_mime = await create_job(
        client,
        headers,
        "pdf_merge",
        [
            upload_file("a.pdf", make_pdf(["A"]), "application/pdf"),
            upload_file("b.pdf", make_pdf(["B"]), "image/png"),
        ],
    )
    assert wrong_mime.status_code == 415
    assert wrong_mime.json()["error"]["code"] == "FILE_MIME_MISMATCH"

    conflict = await create_job(
        client,
        headers,
        "pdf_split",
        [upload_file("all.pdf", five_pages, "application/pdf")],
        options='{"pages":"1"}',
        client_job_id="merge-1",
    )
    assert conflict.status_code == 409
    assert conflict.json()["error"]["code"] == "FILE_JOB_IDEMPOTENCY_CONFLICT"


async def test_file_size_limit_uses_stable_code(client, monkeypatch):
    """单文件超过操作上限时在保存前拒绝，返回 413 和稳定错误码。"""
    monkeypatch.setitem(file_tool_service._RULES["image_to_pdf"], "max_file_bytes", 32)
    headers = await create_headers(client, "file-size@example.com")
    response = await create_job(
        client,
        headers,
        "image_to_pdf",
        [upload_file("big.png", make_image("white") * 3, "image/png")],
    )
    assert response.status_code == 413
    assert response.json()["error"]["code"] == "FILE_TOO_LARGE"


async def test_ocr_image_and_pdf_mocked(client, monkeypatch):
    """图片和 PDF OCR 都复用现有服务；mock 返回真实候选文本，结果以 TXT 下载。"""

    async def fake_image_ocr(content: bytes, content_type: str):
        """模拟单页图片 OCR，不访问外部视觉模型。"""
        return [{"page": 1, "text": "图片中的可见文字", "heading": None}]

    async def fake_pdf_ocr(content: bytes):
        """模拟扫描 PDF OCR，返回两页文本。"""
        return [
            {"page": 1, "text": "第一页", "heading": None},
            {"page": 2, "text": "第二页", "heading": None},
        ]

    monkeypatch.setattr("app.modules.material.ocr.recognize_image_ocr", fake_image_ocr)
    monkeypatch.setattr("app.modules.material.ocr.recognize_scanned_pdf", fake_pdf_ocr)
    headers = await create_headers(client, "file-ocr@example.com")

    image_job = await create_job(
        client,
        headers,
        "ocr",
        [upload_file("note.png", make_image(), "image/png")],
    )
    assert image_job.status_code == 201, image_job.text
    image_id = image_job.json()["id"]
    assert (await process_file_job(None, image_id))["status"] == "succeeded"
    image_result = await client.get(f"/api/v1/file-tools/jobs/{image_id}/download", headers=headers)
    assert image_result.status_code == 200
    assert "图片中的可见文字" in image_result.content.decode("utf-8")
    assert image_result.headers["content-type"].startswith("text/plain")

    pdf_job = await create_job(
        client,
        headers,
        "ocr",
        [upload_file("scan.pdf", make_pdf(["1", "2"]), "application/pdf")],
    )
    assert pdf_job.status_code == 201, pdf_job.text
    pdf_id = pdf_job.json()["id"]
    assert (await process_file_job(None, pdf_id))["status"] == "succeeded"
    detail = await client.get(f"/api/v1/file-tools/jobs/{pdf_id}", headers=headers)
    assert detail.json()["page_count"] == 2
    pdf_result = await client.get(f"/api/v1/file-tools/jobs/{pdf_id}/download", headers=headers)
    text = pdf_result.content.decode("utf-8")
    assert "第一页" in text and "第二页" in text


async def test_failed_job_has_stable_error_and_no_downloadable_result(client, monkeypatch):
    """输入丢失时任务失败并保存稳定错误码，不保留 result_key 或提供假结果。"""
    headers = await create_headers(client, "file-fail@example.com")
    created = await create_job(
        client,
        headers,
        "pdf_split",
        [upload_file("all.pdf", make_pdf(["1", "2"]), "application/pdf")],
        options='{"pages":"1"}',
    )
    job_id = created.json()["id"]

    async with TestSessionFactory() as session:
        job = await session.get(FileJob, job_id)
        input_key = job.input_keys[0]
    from app.services.storage import get_storage

    await get_storage().delete_file(input_key)

    result = await process_file_job(None, job_id)
    assert result == {"status": "failed", "code": "FILE_INPUT_MISSING"}
    detail = await client.get(f"/api/v1/file-tools/jobs/{job_id}", headers=headers)
    body = detail.json()
    assert body["status"] == "failed"
    assert body["error_code"] == "FILE_INPUT_MISSING"
    assert body["finished_at"] is not None

    async with TestSessionFactory() as session:
        failed = await session.get(FileJob, job_id)
        assert failed.result_key is None
        assert failed.result_name is None

    download = await client.get(f"/api/v1/file-tools/jobs/{job_id}/download", headers=headers)
    assert download.status_code == 409
    assert download.json()["error"]["code"] == "FILE_RESULT_NOT_READY"


async def test_queue_unavailable_marks_failed_and_returns_503(client, monkeypatch):
    """ARQ 已启用但入队失败时明确返回 503，任务不能永久 queued 或显示成功。"""
    from app.core.config import settings
    from app.modules.file_tool import router as file_router

    async def no_queue(task_name: str, *args, **kwargs):
        """模拟 Redis/ARQ 不可用。"""
        return None

    monkeypatch.setattr(settings, "arq_enabled", True)
    monkeypatch.setattr(file_router, "enqueue_job", no_queue)
    headers = await create_headers(client, "file-queue@example.com")
    response = await create_job(
        client,
        headers,
        "image_to_pdf",
        [upload_file("one.png", make_image(), "image/png")],
    )
    assert response.status_code == 503, response.text
    assert response.json()["error"]["code"] == "FILE_QUEUE_UNAVAILABLE"

    async with TestSessionFactory() as session:
        jobs = list(await session.scalars(select(FileJob)))
    assert len(jobs) == 1
    assert jobs[0].status == "failed"
    assert jobs[0].error_code == "FILE_QUEUE_UNAVAILABLE"
    assert jobs[0].result_key is None


async def test_expired_result_objects_enter_deletion_queue(client):
    """过期清理清除对象键并保留明确状态，重复清理不会重复插入删除记录。"""
    headers = await create_headers(client, "file-expire@example.com")
    created = await create_job(
        client,
        headers,
        "image_to_pdf",
        [upload_file("one.png", make_image(), "image/png")],
    )
    job_id = created.json()["id"]
    assert (await process_file_job(None, job_id))["status"] == "succeeded"

    async with TestSessionFactory() as session:
        job = await session.get(FileJob, job_id)
        job.expires_at = now_utc() - timedelta(minutes=1)
        await session.commit()

    summary = await cleanup_expired_file_jobs(None)
    assert summary["jobs"] == 1
    assert summary["objects"] == 2  # 一个输入 + 一个结果
    second = await cleanup_expired_file_jobs(None)
    assert second["jobs"] == 0

    async with TestSessionFactory() as session:
        expired = await session.get(FileJob, job_id)
        assert expired.input_keys == []
        assert expired.result_key is None
        assert expired.error_code == "FILE_RESULT_EXPIRED"
        pending = list(await session.scalars(select(PendingObjectDeletion)))
    assert len(pending) == 2

    download = await client.get(f"/api/v1/file-tools/jobs/{job_id}/download", headers=headers)
    assert download.status_code == 410
    assert download.json()["error"]["code"] == "FILE_RESULT_EXPIRED"
