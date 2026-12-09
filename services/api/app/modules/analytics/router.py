"""埋点接收路由。"""

from fastapi import APIRouter, Depends

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.modules.analytics.service import track_events
from app.schemas.analytics import AnalyticsBatchRequest, AnalyticsBatchResult

router = APIRouter(prefix="/analytics", tags=["埋点"])


@router.post(
    "/events", response_model=AnalyticsBatchResult, status_code=202, summary="批量上报事件"
)
async def report_events(data: AnalyticsBatchRequest, user: CurrentUser, db=Depends(get_db)):
    """客户端批量上报；失败时本地队列重试，服务端不保证按事件 ID 去重。"""
    accepted = await track_events(db, user.id, [item.model_dump() for item in data.events])
    return AnalyticsBatchResult(accepted=accepted)
