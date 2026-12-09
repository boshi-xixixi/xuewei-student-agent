"""个人数据导出、账号停用与自助恢复。"""

import json
import uuid
from datetime import date, datetime
from decimal import Decimal
from typing import Any

from fastapi import APIRouter, Depends, Request
from fastapi.responses import Response
from pydantic import BaseModel, Field
from sqlalchemy import delete, select

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.core.ratelimit import check_rate_limit
from app.core.security import verify_password
from app.core.time import now_utc
from app.models.academic import Course, CourseSession, Holiday, Semester, SessionOverride
from app.models.assistant import AssistantConversation, AssistantMessage
from app.models.ddl import Ddl
from app.models.material import CourseMaterial
from app.models.notice import Notice, NoticeItem
from app.models.notification import Notification
from app.models.recording import Minute, Recording, RecordingChunk, TranscriptSegment
from app.models.user import DeviceToken, User, UserProfile
from app.modules.auth.service import revoke_all_sessions

router = APIRouter(prefix="/account", tags=["账号与数据"])


class DeactivateAccountRequest(BaseModel):
    """停用必须同时提供密码和精确确认文本，防止误操作。"""

    password: str = Field(min_length=1, max_length=128)
    confirmation: str = Field(pattern="^(DELETE|DEACTIVATE|停用)$")
    reason: str | None = Field(default=None, max_length=300)


class DeleteAccountPermanentlyRequest(BaseModel):
    """永久注销需密码和独立确认文本，避免与可恢复停用混淆。"""

    password: str = Field(min_length=1, max_length=128)
    confirmation: str = Field(pattern="^PERMANENT_DELETE$")


class ReactivateAccountRequest(BaseModel):
    """自助恢复需提供邮箱和密码；管理员停用的账号不允许自行恢复。"""

    email: str
    password: str = Field(min_length=1, max_length=128)


class DeactivateAccountResult(BaseModel):
    """返回停用状态、数据保留策略和恢复入口。"""

    status: str = "deactivated"
    data_retained: bool = True
    recovery: str = "使用原邮箱和密码调用 POST /api/v1/account/reactivate"
    deactivated_at: datetime | None = None


def _json_value(value: Any) -> Any:
    """把 UUID、日期、Decimal 与 JSONB 嵌套值转换为可编码内容。"""
    if value is None or isinstance(value, (str, int, float, bool)):
        return value
    if isinstance(value, (datetime, date)):
        return value.isoformat()
    # asyncpg 的部分 UUID 实现不是标准库 uuid.UUID，但可直接转成字符串。
    if isinstance(value, uuid.UUID) or value.__class__.__name__ == "UUID":
        return str(value)
    if isinstance(value, Decimal):
        return float(value)
    if isinstance(value, dict):
        return {str(key): _json_value(item) for key, item in value.items()}
    if isinstance(value, (list, tuple, set)):
        return [_json_value(item) for item in value]
    return str(value)


def _row_dict(row) -> dict:
    """导出 ORM 行的列值，排除密码哈希等敏感字段。"""
    result = {}
    for column in row.__table__.columns:
        if column.name in {
            "password_hash",
            "refresh_jti",
            "token",
            "embedding",
            "object_key",
            "audio_object_key",
            "result_key",
            "input_keys",
        }:
            continue
        result[column.name] = _json_value(getattr(row, column.name))
    return result


@router.post("/export", summary="导出个人文字数据 JSON")
async def export_account_data(user: CurrentUser, db=Depends(get_db)):
    """汇总个人资料、课表、待办、通知、转写和纪要；不含音频、课件二进制或向量。"""
    profile = await db.scalar(select(UserProfile).where(UserProfile.user_id == user.id))
    data: dict[str, Any] = {
        "manifest": {
            "exported_at": now_utc().isoformat(),
            "format_version": 1,
            "binary_included": False,
            "embeddings_included": False,
            "note": "仅含文字数据与资料元数据，不含原始音频、课件文件、密码或设备令牌。",
        },
        "profile": {
            "email": user.email,
            "display_name": user.display_name,
            "preferences": user.preferences,
            "major": profile.major if profile else None,
            "grade": profile.grade if profile else None,
            "goals": profile.goals if profile else [],
        },
    }
    semester_ids = list(await db.scalars(select(Semester.id).where(Semester.user_id == user.id)))
    from app.models.question import Question, QuestionMedia
    from app.models.study import FocusSession, StudyPlan, StudyPlanItem, TaskSubtask

    model_groups = {
        "semesters": (Semester, Semester.user_id),
        "courses": (Course, Course.user_id),
        "sessions": (CourseSession, CourseSession.user_id),
        "overrides": (SessionOverride, SessionOverride.user_id),
        "ddls": (Ddl, Ddl.user_id),
        "notifications": (Notification, Notification.user_id),
        "notices": (Notice, Notice.user_id),
        "notice_items": (NoticeItem, NoticeItem.user_id),
        "recordings": (Recording, Recording.user_id),
        "transcripts": (TranscriptSegment, TranscriptSegment.user_id),
        "minutes": (Minute, Minute.user_id),
        "materials": (CourseMaterial, CourseMaterial.user_id),
        "assistant_conversations": (AssistantConversation, AssistantConversation.user_id),
        "assistant_messages": (AssistantMessage, AssistantMessage.user_id),
        "subtasks": (TaskSubtask, TaskSubtask.user_id),
        "study_plans": (StudyPlan, StudyPlan.user_id),
        "study_plan_items": (StudyPlanItem, StudyPlanItem.user_id),
        "focus_sessions": (FocusSession, FocusSession.user_id),
        "questions": (Question, Question.user_id),
        "question_media": (QuestionMedia, QuestionMedia.user_id),
    }
    # 新模块由独立文件提供；存在时纳入导出，避免公共模块循环依赖。
    try:
        from app.models.exam import CourseGrade, Exam

        model_groups.update(
            {"exams": (Exam, Exam.user_id), "grades": (CourseGrade, CourseGrade.user_id)}
        )
    except ImportError:
        pass
    try:
        from app.models.review import ReviewCard, ReviewLog

        model_groups.update(
            {
                "review_cards": (ReviewCard, ReviewCard.user_id),
                "review_logs": (ReviewLog, ReviewLog.user_id),
            }
        )
    except ImportError:
        pass
    try:
        from app.models.file_tool import FileJob

        model_groups["file_jobs"] = (FileJob, FileJob.user_id)
    except ImportError:
        pass
    truncated = []
    for key, (model, user_column) in model_groups.items():
        rows = list(await db.scalars(select(model).where(user_column == user.id).limit(5001)))
        if len(rows) > 5000:
            rows = rows[:5000]
            truncated.append(key)
        data[key] = [_row_dict(row) for row in rows]
    holidays = list(
        await db.scalars(select(Holiday).where(Holiday.semester_id.in_(semester_ids)).limit(5001))
        if semester_ids
        else []
    )
    if len(holidays) > 5000:
        holidays = holidays[:5000]
        truncated.append("holidays")
    data["holidays"] = [_row_dict(row) for row in holidays]
    data["manifest"]["truncated"] = truncated
    content = json.dumps(data, ensure_ascii=False, indent=2).encode("utf-8")
    filename = f"xuewei-export-{now_utc().date().isoformat()}.json"
    return Response(
        content=content,
        media_type="application/json; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


@router.post(
    "/deactivate", response_model=DeactivateAccountResult, summary="停用账号并保留全部个人数据"
)
@router.delete("", response_model=DeactivateAccountResult, summary="停用账号并保留全部个人数据")
async def deactivate_account(data: DeactivateAccountRequest, user: CurrentUser, db=Depends(get_db)):
    """校验密码后停用账号；不删除课程、录音、纪要、文件或其他业务数据。"""
    if user.role == "admin":
        raise AppError(
            "ADMIN_CANNOT_DEACTIVATE_SELF", "管理员账号不能自助停用，请由其他管理员处理", 400
        )
    if not verify_password(data.password, user.password_hash):
        raise AppError("INVALID_CREDENTIALS", "密码不正确", 401)

    user.status = "deactivated"
    user.deactivated_at = now_utc()
    user.deactivation_reason = (data.reason or "用户自助停用")[:300]
    await revoke_all_sessions(db, user, commit=False)
    devices = list(await db.scalars(select(DeviceToken).where(DeviceToken.user_id == user.id)))
    for device in devices:
        device.active = False
    await db.commit()
    return DeactivateAccountResult(deactivated_at=user.deactivated_at)


@router.post("/delete-permanently", status_code=204, summary="永久注销并删除账号数据")
async def delete_account_permanently(
    data: DeleteAccountPermanentlyRequest, user: CurrentUser, db=Depends(get_db)
):
    """校验密码后物理删除用户；对象键先入队，文件由 Worker 可靠重试删除。"""
    if user.role == "admin":
        raise AppError(
            "ADMIN_CANNOT_DELETE_SELF", "管理员账号不能自助注销，请由其他管理员处理", 400
        )
    if not verify_password(data.password, user.password_hash):
        raise AppError("INVALID_CREDENTIALS", "密码不正确", 401)

    object_keys: list[str] = []
    for model, column in (
        (Recording, Recording.audio_object_key),
        (RecordingChunk, RecordingChunk.object_key),
        (Notice, Notice.image_object_key),
        (CourseMaterial, CourseMaterial.object_key),
    ):
        rows = list(await db.scalars(select(column).where(model.user_id == user.id)))
        object_keys.extend(key for key in rows if key)

    # 题目图片对象键独立保存，账号删除前必须先收集。
    from app.models.question import QuestionMedia

    question_keys = await db.scalars(
        select(QuestionMedia.object_key).where(QuestionMedia.user_id == user.id)
    )
    object_keys.extend(question_keys)
    try:
        from app.models.file_tool import FileJob

        jobs = list(await db.scalars(select(FileJob).where(FileJob.user_id == user.id)))
        for job in jobs:
            object_keys.extend(job.input_keys or [])
            if job.result_key:
                object_keys.append(job.result_key)
    except ImportError:
        pass

    # 匿名登录码不依赖用户外键，永久注销时必须按邮箱显式清除。
    from app.models.email_code import EmailLoginCode

    await db.execute(delete(EmailLoginCode).where(EmailLoginCode.email == user.email))

    from app.services.object_deletion import enqueue_object_deletions

    await enqueue_object_deletions(db, object_keys, user.id, commit=False)
    await db.delete(user)
    await db.commit()
    return Response(status_code=204)


@router.post("/reactivate", response_model=DeactivateAccountResult, summary="自助恢复已停用账号")
async def reactivate_account(data: ReactivateAccountRequest, request: Request, db=Depends(get_db)):
    """仅恢复用户自助停用的账号；管理员停用的账号必须联系管理员。"""
    await check_rate_limit(request, "account_reactivate", 10, 3600)
    email = data.email.strip().lower()
    user = await db.scalar(select(User).where(User.email == email))
    if user is None or not verify_password(data.password, user.password_hash):
        raise AppError("INVALID_CREDENTIALS", "邮箱或密码不正确", 401)
    if user.status == "disabled":
        raise AppError("ACCOUNT_DISABLED", "账号已被管理员停用，请联系管理员恢复", 403)
    if user.status != "deactivated":
        raise AppError("ACCOUNT_NOT_DEACTIVATED", "账号当前不是停用状态", 409)
    user.status = "active"
    user.deactivated_at = None
    user.deactivation_reason = None
    await db.commit()
    return DeactivateAccountResult(
        status="active",
        data_retained=True,
        recovery="账号已恢复，请使用邮箱和密码登录",
        deactivated_at=None,
    )
