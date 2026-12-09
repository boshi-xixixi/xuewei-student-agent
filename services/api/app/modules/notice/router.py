"""通知收件箱路由。"""

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, File, Query, UploadFile

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.modules.notice import service
from app.schemas.notice import (
    ManualNoticeCreate,
    NoticeConfirmRequest,
    NoticeConfirmResult,
    NoticeCreate,
    NoticeItemOut,
    NoticeItemUpdate,
    NoticeOcrResult,
    NoticeOut,
)

router = APIRouter(prefix="/notices", tags=["通知解析与确认"])


@router.post("", response_model=NoticeOut, status_code=201, summary="粘贴通知并解析五节")
async def create_notice(data: NoticeCreate, user: CurrentUser, db=Depends(get_db)):
    """AI 不可用时仍保存原文，状态为 needs_manual，可改用手动创建候选事项。"""
    return await service.create_and_parse_notice(db, user.id, data)


@router.post(
    "/ocr",
    response_model=NoticeOcrResult,
    summary="识别通知图片原文，需用户校对后再解析",
)
async def ocr_notice_image(user: CurrentUser, file: UploadFile = File(...), db=Depends(get_db)):
    """只做文字识别，不直接创建通知或 DDL；图片限制 10MB。"""
    from app.core.config import settings
    from app.core.errors import AppError
    from app.modules.ai.vision import recognize_image_json
    from app.services.flags import require_enabled
    from app.services.storage import read_upload_stream

    await require_enabled(db, "notice_ai_enabled", "NOTICE_AI_DISABLED", "通知识别已关闭")
    from app.core.ratelimit import check_user_rate_limit

    await check_user_rate_limit(user.id, "notice_ocr", 10, 60)
    if file.content_type not in {"image/jpeg", "image/png", "image/webp"}:
        raise AppError("IMAGE_FORMAT_UNSUPPORTED", "仅支持 JPG、PNG、WebP 图片", 415)
    image_bytes = await read_upload_stream(file, settings.image_max_bytes)
    parsed = await recognize_image_json(
        image_bytes,
        file.content_type,
        "你是严谨的中文通知 OCR 助手，只输出合法 JSON，不总结、不补全。",
        "逐字提取图片中的通知正文，保留标点、数字、日期、时间和段落。"
        '返回 {"raw_text":"...","warnings":["无法辨认的位置说明"]}。'
        "无法辨认的字用 [?] 标记，不得猜测；没有文字时 raw_text 为空。",
    )
    raw_text = parsed.get("raw_text")
    if not isinstance(raw_text, str) or not raw_text.strip():
        raise AppError("OCR_EMPTY", "没有识别到清晰文字，请重新拍摄或手动输入", 422)
    warnings = [str(item) for item in parsed.get("warnings", []) if item]
    return NoticeOcrResult(
        raw_text=raw_text[:30000], warnings=warnings, model=settings.ark_vision_model
    )


@router.post("/manual", response_model=NoticeOut, status_code=201, summary="手动填写通知待办")
async def create_manual_notice(data: ManualNoticeCreate, user: CurrentUser, db=Depends(get_db)):
    """解析失败或原文不完整时的兜底路径。"""
    return await service.create_manual_notice(db, user.id, data)


@router.get("", response_model=list[NoticeOut], summary="通知列表")
async def list_notices(
    user: CurrentUser,
    status: str = Query(
        default="needs_confirmation", description="needs_confirmation/needs_manual/confirmed/all"
    ),
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    db=Depends(get_db),
):
    """默认列出待确认通知。"""
    return await service.list_notices(db, user.id, status, limit)


@router.get("/{notice_id}", response_model=NoticeOut, summary="通知详情")
async def get_notice(notice_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """返回原文、五节解析结果和每个候选事项的原文依据。"""
    return await service.get_notice(db, user.id, notice_id)


@router.patch("/{notice_id}/items/{item_id}", response_model=NoticeItemOut, summary="修正候选事项")
async def update_item(
    notice_id: uuid.UUID,
    item_id: uuid.UUID,
    data: NoticeItemUpdate,
    user: CurrentUser,
    db=Depends(get_db),
):
    """确认前可改标题、时间、材料、证据和是否选中。"""
    return await service.update_notice_item(db, user.id, notice_id, item_id, data)


@router.post("/{notice_id}/confirm", response_model=NoticeConfirmResult, summary="确认并写入待办")
async def confirm_notice(
    notice_id: uuid.UUID,
    data: NoticeConfirmRequest,
    user: CurrentUser,
    db=Depends(get_db),
):
    """只有确认后才写入正式 DDL；重复确认已处理项会跳过。"""
    notice, created, skipped, ids = await service.confirm_notice(
        db, user.id, notice_id, data.item_ids, data.course_id
    )
    return NoticeConfirmResult(
        notice_id=notice.id,
        created_count=created,
        skipped_count=skipped,
        ddl_ids=ids,  # 包含本次新建与已确认跳过的 ID，方便客户端统一跳转
        status=notice.status,
    )
