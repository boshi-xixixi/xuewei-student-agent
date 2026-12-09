"""公开法律文本与登录用户协议确认接口。"""

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.legal import UserConsent
from app.modules.legal.documents import get_document, required_versions
from app.schemas.legal import ConsentAcceptRequest, ConsentStatusOut, LegalDocumentOut

router = APIRouter(tags=["法律与授权"])


@router.get(
    "/legal/documents/{document_type}", response_model=LegalDocumentOut, summary="获取法律文本"
)
async def legal_document(document_type: str):
    """公开返回当前生效的内测文本；未知类型返回明确的 404。"""
    if document_type not in {"terms", "privacy"}:
        raise AppError("LEGAL_DOCUMENT_NOT_FOUND", "未找到该法律文本", 404)
    return get_document(document_type)


async def get_consent_status(db: AsyncSession, user_id) -> ConsentStatusOut:
    """汇总当前版本是否已确认，并返回最近一次年龄段声明。"""
    versions = required_versions()
    rows = list(
        await db.scalars(
            select(UserConsent)
            .where(UserConsent.user_id == user_id)
            .order_by(UserConsent.accepted_at.desc())
        )
    )
    accepted = {
        doc_type: any(
            row.document_type == doc_type
            and row.document_version == version
            and row.withdrawn_at is None
            for row in rows
        )
        for doc_type, version in versions.items()
    }
    latest_age_group = rows[0].age_group if rows else None
    return ConsentStatusOut(
        required_versions=versions,
        accepted=accepted,
        needs_acceptance=not all(accepted.values()),
        latest_age_group=latest_age_group,
    )


@router.get("/users/me/legal-status", response_model=ConsentStatusOut, summary="查询协议确认状态")
async def my_legal_status(user: CurrentUser, db=Depends(get_db)):
    """返回当前用户尚需确认的最新协议版本。"""
    return await get_consent_status(db, user.id)


@router.post(
    "/users/me/consents", response_model=ConsentStatusOut, summary="确认用户协议与隐私政策"
)
async def accept_consents(data: ConsentAcceptRequest, user: CurrentUser, db=Depends(get_db)):
    """校验版本后幂等保存两份协议及年龄段；旧版本不能替代当前版本。"""
    versions = required_versions()
    requested = {"terms": data.terms_version, "privacy": data.privacy_version}
    for doc_type, version in requested.items():
        if version != versions[doc_type]:
            raise AppError("LEGAL_VERSION_MISMATCH", "协议已更新，请阅读并确认最新版本", 409)

    for doc_type, version in requested.items():
        existing = await db.scalar(
            select(UserConsent).where(
                UserConsent.user_id == user.id,
                UserConsent.document_type == doc_type,
                UserConsent.document_version == version,
            )
        )
        if existing is None:
            db.add(
                UserConsent(
                    user_id=user.id,
                    document_type=doc_type,
                    document_version=version,
                    age_group=data.age_group,
                    guardian_confirmed=data.guardian_confirmed,
                    platform=data.platform,
                    accepted_at=now_utc(),
                )
            )
        else:
            existing.age_group = data.age_group
            existing.guardian_confirmed = data.guardian_confirmed
            existing.platform = data.platform
            if existing.withdrawn_at is not None:
                existing.withdrawn_at = None
    await db.commit()
    return await get_consent_status(db, user.id)
