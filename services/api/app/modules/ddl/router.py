"""DDL 路由。"""

from datetime import datetime
from uuid import UUID

from fastapi import APIRouter, Depends, Query

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.modules.ddl import service
from app.schemas.ddl import DdlCreate, DdlOut, DdlUpdate, PostponeRequest

router = APIRouter(prefix="/ddls", tags=["DDL 与待办"])


@router.post("", response_model=DdlOut, status_code=201, summary="手动创建 DDL")
async def create_ddl(data: DdlCreate, user: CurrentUser, db=Depends(get_db)):
    """截止时间必须包含时区；无明确日期的待办可以暂时不传 due_at。"""
    ddl = await service.create_ddl(db, user.id, data)
    return (await service.serialize_ddls(db, user.id, [ddl]))[0]


@router.get("", response_model=list[DdlOut], summary="DDL 列表")
async def list_ddls(
    user: CurrentUser,
    status: str = Query(default="pending", description="pending/completed/postponed/dismissed/all"),
    course_id: UUID | None = None,
    due_before: datetime | None = None,
    due_after: datetime | None = None,
    limit: int = Query(default=100, ge=1, le=200),
    db=Depends(get_db),
):
    """默认返回未完成事项，按截止时间升序；无截止时间的排在最后。"""
    ddls = await service.list_ddls(db, user.id, status, course_id, due_before, due_after, limit)
    return await service.serialize_ddls(db, user.id, ddls)


@router.get("/{ddl_id}", response_model=DdlOut, summary="读取单条 DDL")
async def get_ddl(ddl_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """供助手工具卡按已校验来源重新读取最新标题、状态和截止时间。"""
    ddl = await service.get_ddl(db, user.id, ddl_id)
    return (await service.serialize_ddls(db, user.id, [ddl]))[0]


@router.patch("/{ddl_id}", response_model=DdlOut, summary="编辑 DDL")
async def update_ddl(ddl_id: UUID, data: DdlUpdate, user: CurrentUser, db=Depends(get_db)):
    """修改标题、时间、硬度、优先级或状态。"""
    ddl = await service.update_ddl(db, user.id, ddl_id, data)
    return (await service.serialize_ddls(db, user.id, [ddl]))[0]


@router.post("/{ddl_id}/complete", response_model=DdlOut, summary="标记完成")
async def complete_ddl(ddl_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """完成后记录 completed_at，供拖延画像和复盘统计。"""
    ddl = await service.complete_ddl(db, user.id, ddl_id)
    return (await service.serialize_ddls(db, user.id, [ddl]))[0]


@router.post("/{ddl_id}/postpone", response_model=DdlOut, summary="延期")
async def postpone_ddl(ddl_id: UUID, data: PostponeRequest, user: CurrentUser, db=Depends(get_db)):
    """记录新截止时间和原截止时间。"""
    ddl = await service.postpone_ddl(db, user.id, ddl_id, data.due_at, data.reason)
    return (await service.serialize_ddls(db, user.id, [ddl]))[0]


@router.delete("/{ddl_id}", status_code=204, summary="删除 DDL")
async def delete_ddl(ddl_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """彻底删除本人待办；如需保留记录可将状态改为 dismissed。"""
    await service.delete_ddl(db, user.id, ddl_id)
