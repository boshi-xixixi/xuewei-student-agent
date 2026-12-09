"""学生端 Web/移动端实验配置与手动预览接口。"""

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.modules.experiment import service
from app.schemas.experiment import (
    ExperimentChoiceUpdate,
    ExperimentConfigOut,
    WebExperimentChoiceUpdate,
    WebExperimentConfigOut,
)

router = APIRouter(prefix="/experiments", tags=["实验"])


def _config_payload(experiment, variant: str, source: str, manual: bool) -> dict:
    """把 ORM 实验和分组转换为稳定的客户端响应。"""
    return {
        "key": experiment.key,
        "enabled": experiment.enabled,
        "variant": variant,
        "source": source,
        "manual_override": manual,
    }


@router.get("/web-home", response_model=WebExperimentConfigOut, summary="获取 Web 首页实验分组")
async def get_web_home_experiment(user: CurrentUser, db: AsyncSession = Depends(get_db)):
    """按账号返回稳定分组；实验关闭时自动流量回退 A。"""
    result = await service.resolve_config(db, user.id, service.WEB_HOME_EXPERIMENT_KEY)
    return _config_payload(*result)


@router.put(
    "/web-home/choice",
    response_model=WebExperimentConfigOut,
    summary="手动预览或恢复 Web 首页实验分组",
)
async def choose_web_home_experiment(
    data: WebExperimentChoiceUpdate, user: CurrentUser, db: AsyncSession = Depends(get_db)
):
    """保存手动 A/B 选择；传 null 清除覆盖并恢复自动分流。"""
    result = await service.set_manual_variant(
        db, user.id, data.variant, service.WEB_HOME_EXPERIMENT_KEY
    )
    return _config_payload(*result)


@router.get("/mobile-home", response_model=ExperimentConfigOut, summary="获取移动端首页实验分组")
async def get_mobile_home_experiment(user: CurrentUser, db: AsyncSession = Depends(get_db)):
    """按账号返回移动端 A/B/B+马克笔分组；未命中流量时回退 A。"""
    result = await service.resolve_config(db, user.id, service.MOBILE_HOME_EXPERIMENT_KEY)
    return _config_payload(*result)


@router.put(
    "/mobile-home/choice",
    response_model=ExperimentConfigOut,
    summary="手动预览或恢复移动端首页实验分组",
)
async def choose_mobile_home_experiment(
    data: ExperimentChoiceUpdate, user: CurrentUser, db: AsyncSession = Depends(get_db)
):
    """保存 a/b/b_marker 手动选择；null 清除覆盖并恢复自动分流。"""
    result = await service.set_manual_variant(
        db, user.id, data.variant, service.MOBILE_HOME_EXPERIMENT_KEY
    )
    return _config_payload(*result)
