"""学生端维护状态与前端错误上报。"""

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.modules.ops.service import record_error
from app.schemas.admin import ClientErrorReport, MaintenancePublicOut

router = APIRouter(prefix="/ops", tags=["运维"])


@router.get("/maintenance", response_model=MaintenancePublicOut, summary="读取维护公告")
async def maintenance_status(db: AsyncSession = Depends(get_db)):
    """公开只读状态，供学生端在登录页和工作台显示维护信息。"""
    from app.modules.ops.service import get_maintenance

    enabled, message = await get_maintenance(db)
    return {"enabled": enabled, "message": message}


@router.post("/client-errors", status_code=202, summary="上报 Web 前端错误")
async def report_client_error(
    data: ClientErrorReport, user: CurrentUser, db: AsyncSession = Depends(get_db)
):
    """接收已脱敏的前端错误；上报失败不应影响页面本身。"""
    await record_error(
        db,
        source="client",
        path=data.path,
        message=data.message,
        status_code=data.status_code,
        code=data.code,
        request_id=data.request_id,
        platform=data.platform,
        user_id=user.id,
    )
    return {"accepted": 1}
