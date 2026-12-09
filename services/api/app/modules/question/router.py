"""错题/好题 CRUD、图片 OCR 与加入复习卡接口。"""

import io
import uuid
from pathlib import Path

from fastapi import APIRouter, Depends, File, Query, UploadFile
from fastapi.responses import Response
from sqlalchemy import func, select

from app.core.config import settings
from app.core.database import get_db
from app.core.deps import CurrentUser, get_owned_or_404
from app.core.errors import AppError
from app.core.ratelimit import check_user_rate_limit
from app.core.time import now_utc
from app.models.academic import Course
from app.models.question import Question, QuestionMedia
from app.schemas.question import (
    AddToReviewRequest,
    AddToReviewResult,
    OCRCandidateOut,
    QuestionCreate,
    QuestionListOut,
    QuestionMediaOut,
    QuestionOut,
    QuestionUpdate,
)
from app.services.object_deletion import enqueue_object_deletions
from app.services.storage import get_storage, save_upload_stream

router = APIRouter(prefix="/questions", tags=["错题与好题"])

_ALLOWED_IMAGES = {
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".png": "image/png",
    ".webp": "image/webp",
}


async def _serialize(db, question: Question, *, include_media=True) -> QuestionOut:
    """加载题目图片并生成受控下载路径，不暴露存储对象键。"""
    media = []
    if include_media:
        rows = list(
            await db.scalars(
                select(QuestionMedia)
                .where(
                    QuestionMedia.question_id == question.id,
                    QuestionMedia.user_id == question.user_id,
                )
                .order_by(QuestionMedia.position)
            )
        )
        for item in rows:
            media.append(
                QuestionMediaOut(
                    id=item.id,
                    position=item.position,
                    content_type=item.content_type,
                    size_bytes=item.size_bytes,
                    ocr_text=item.ocr_text,
                    download_url=f"/api/v1/questions/{question.id}/media/{item.id}/download",
                )
            )
    data = QuestionOut.model_validate(question)
    data.media = media
    return data


@router.post("", response_model=QuestionOut, status_code=201, summary="收藏错题或好题")
async def create_question(data: QuestionCreate, user: CurrentUser, db=Depends(get_db)):
    """创建题目；课程关联必须属于本人。"""
    if data.course_id:
        await get_owned_or_404(db, Course, data.course_id, user.id)
    question = Question(user_id=user.id, **data.model_dump())
    db.add(question)
    await db.commit()
    await db.refresh(question)
    return await _serialize(db, question)


@router.get("", response_model=QuestionListOut, summary="题目列表")
async def list_questions(
    user: CurrentUser,
    course_id: uuid.UUID | None = None,
    question_type: str | None = Query(default=None, pattern="^(wrong|good)$"),
    tag: str | None = None,
    favorite_only: bool = False,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    db=Depends(get_db),
):
    """按课程、类型、标签和收藏筛选；标签在 JSONB 数组内精确匹配。"""
    conditions = [Question.user_id == user.id]
    if course_id:
        conditions.append(Question.course_id == course_id)
    if question_type:
        conditions.append(Question.question_type == question_type)
    if favorite_only:
        conditions.append(Question.is_favorite.is_(True))
    if tag:
        conditions.append(Question.tags.contains([tag]))
    total = await db.scalar(select(func.count(Question.id)).where(*conditions)) or 0
    rows = list(
        await db.scalars(
            select(Question)
            .where(*conditions)
            .order_by(Question.created_at.desc())
            .offset((page - 1) * page_size)
            .limit(page_size)
        )
    )
    return QuestionListOut(
        items=[await _serialize(db, item, include_media=False) for item in rows],
        total=total,
        page=page,
        page_size=page_size,
    )


@router.get("/{question_id}", response_model=QuestionOut, summary="题目详情")
async def get_question(question_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """读取本人题目及图片。"""
    question = await get_owned_or_404(db, Question, question_id, user.id)
    return await _serialize(db, question)


@router.patch("/{question_id}", response_model=QuestionOut, summary="修改题目")
async def update_question(
    question_id: uuid.UUID, data: QuestionUpdate, user: CurrentUser, db=Depends(get_db)
):
    """更新题干、答案、标签或收藏状态。"""
    question = await get_owned_or_404(db, Question, question_id, user.id)
    values = data.model_dump(exclude_unset=True)
    if values.get("course_id"):
        await get_owned_or_404(db, Course, values["course_id"], user.id)
    for field, value in values.items():
        setattr(question, field, value)
    await db.commit()
    await db.refresh(question)
    return await _serialize(db, question)


@router.delete("/{question_id}", status_code=204, summary="删除题目")
async def delete_question(question_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """删除题目并把图片对象加入可靠删除队列。"""
    question = await get_owned_or_404(db, Question, question_id, user.id)
    keys = list(
        await db.scalars(
            select(QuestionMedia.object_key).where(
                QuestionMedia.question_id == question_id, QuestionMedia.user_id == user.id
            )
        )
    )
    await enqueue_object_deletions(db, keys, user.id)
    await db.delete(question)
    await db.commit()


@router.post(
    "/{question_id}/media", response_model=QuestionMediaOut, status_code=201, summary="上传题目图片"
)
async def upload_question_media(
    question_id: uuid.UUID,
    user: CurrentUser,
    db=Depends(get_db),
    file: UploadFile = File(...),
):
    """安全保存题目图片，对象键由服务端生成。"""
    question = await get_owned_or_404(db, Question, question_id, user.id)
    await check_user_rate_limit(user.id, "question_image_upload", 60, 60)
    suffix = Path(file.filename or "").suffix.lower()
    if suffix not in _ALLOWED_IMAGES:
        raise AppError("QUESTION_IMAGE_TYPE", "仅支持 JPG、PNG、WebP 图片", 415)
    max_bytes = min(settings.image_max_bytes, 10 * 1024 * 1024)
    media_id = uuid.uuid4()
    object_key = f"questions/{user.id}/{question.id}/{media_id.hex}{suffix}"
    size = await save_upload_stream(file, object_key, max_bytes)
    if size == 0:
        await get_storage().delete_file(object_key)
        raise AppError("EMPTY_FILE", "不能上传空图片")
    from PIL import Image, UnidentifiedImageError

    try:
        with Image.open(io.BytesIO(await get_storage().read_file(object_key))) as image:
            if image.format not in {"JPEG", "PNG", "WEBP"}:
                raise AppError("QUESTION_IMAGE_INVALID", "图片真实格式不受支持", 415)
            image.verify()
    except AppError:
        raise
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        await enqueue_object_deletions(db, [object_key], user.id, commit=True)
        raise AppError("QUESTION_IMAGE_INVALID", "图片文件损坏或格式不正确", 415) from exc
    count = await db.scalar(
        select(func.count(QuestionMedia.id)).where(QuestionMedia.question_id == question.id)
    )
    media = QuestionMedia(
        id=media_id,
        question_id=question.id,
        user_id=user.id,
        object_key=object_key,
        content_type=_ALLOWED_IMAGES[suffix],
        size_bytes=size,
        position=count or 0,
    )
    db.add(media)
    await db.commit()
    await db.refresh(media)
    return {
        **QuestionMediaOut.model_validate(media).model_dump(),
        "download_url": f"/api/v1/questions/{question.id}/media/{media.id}/download",
    }


@router.get("/{question_id}/media/{media_id}/download", summary="下载题目图片")
async def download_question_media(
    question_id: uuid.UUID, media_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)
):
    """校验题目和图片归属后返回图片字节。"""
    await get_owned_or_404(db, Question, question_id, user.id)
    media = await get_owned_or_404(db, QuestionMedia, media_id, user.id)
    if media.question_id != question_id:
        raise AppError("QUESTION_MEDIA_NOT_FOUND", "图片不属于该题目", 404)
    content = await get_storage().read_file(media.object_key)
    return Response(content=content, media_type=media.content_type)


@router.post(
    "/{question_id}/media/{media_id}/ocr",
    response_model=OCRCandidateOut,
    summary="识别题目图片",
)
async def ocr_question_media(
    question_id: uuid.UUID, media_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)
):
    """返回 OCR 候选文本，不直接覆盖正式题干。"""
    question = await get_owned_or_404(db, Question, question_id, user.id)
    media = await get_owned_or_404(db, QuestionMedia, media_id, user.id)
    if media.question_id != question.id:
        raise AppError("QUESTION_MEDIA_NOT_FOUND", "图片不属于该题目", 404)
    await check_user_rate_limit(user.id, "question_ocr", 20, 60)
    from app.modules.material.ocr import recognize_image_ocr

    content = await get_storage().read_file(media.object_key)
    pages = await recognize_image_ocr(content, media.content_type)
    text = "\n".join(page["text"] for page in pages)
    media.ocr_text = text[:20000]
    question.ocr_status = "candidate_ready"
    await db.commit()
    return OCRCandidateOut(media_id=media.id, text=text, page_count=len(pages))


@router.delete("/{question_id}/media/{media_id}", status_code=204, summary="删除题目图片")
async def delete_question_media(
    question_id: uuid.UUID, media_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)
):
    """删除图片记录并把对象加入删除队列。"""
    await get_owned_or_404(db, Question, question_id, user.id)
    media = await get_owned_or_404(db, QuestionMedia, media_id, user.id)
    if media.question_id != question_id:
        raise AppError("QUESTION_MEDIA_NOT_FOUND", "图片不属于该题目", 404)
    await enqueue_object_deletions(db, [media.object_key], user.id)
    await db.delete(media)
    await db.commit()


@router.post("/{question_id}/review-card", summary="把题目加入复习卡")
async def add_question_to_review(
    question_id: uuid.UUID,
    data: AddToReviewRequest,
    user: CurrentUser,
    db=Depends(get_db),
):
    """创建或复用指向该题目的已确认复习卡。"""
    from app.models.review import ReviewCard

    # 锁定题目行使同一题的并发加卡串行化，锁后再次查询已有来源卡。
    question = await db.scalar(
        select(Question)
        .where(Question.id == question_id, Question.user_id == user.id)
        .with_for_update()
    )
    if question is None:
        raise AppError("RESOURCE_NOT_FOUND", "资源不存在", 404)
    existing = await db.scalar(
        select(ReviewCard).where(
            ReviewCard.user_id == user.id,
            ReviewCard.source_type == "question",
            ReviewCard.source_id == question.id,
            ReviewCard.status != "archived",
        )
    )
    if existing is not None:
        return AddToReviewResult(card_id=existing.id, duplicated=True)
    card = ReviewCard(
        user_id=user.id,
        course_id=question.course_id,
        question=(data.question or question.stem or "复习这道题")[:4000],
        answer=(data.answer or question.answer or "请回顾本题要点")[:8000],
        tags=list(dict.fromkeys([*question.tags, *data.tags])),
        knowledge_points=question.knowledge_points,
        source_type="question",
        source_id=question.id,
        evidence=question.stem[:4000],
        status="confirmed",
        next_review_at=now_utc(),
    )
    db.add(card)
    await db.commit()
    await db.refresh(card)
    return AddToReviewResult(card_id=card.id, duplicated=False)
