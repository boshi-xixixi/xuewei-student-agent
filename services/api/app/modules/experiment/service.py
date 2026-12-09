"""内置实验的稳定分流、手动选择与基于事件表的轻量统计。"""

import hashlib
import uuid
from datetime import timedelta

from sqlalchemy import distinct, exists, func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased

from app.core.errors import AppError
from app.core.time import now_utc
from app.models.analytics import AnalyticsEvent
from app.models.experiment import Experiment, ExperimentAssignment

WEB_HOME_EXPERIMENT_KEY = "web_home_bento"
MOBILE_HOME_EXPERIMENT_KEY = "mobile_home_bento"
# 保留旧名称，避免既有调用方和测试失效。
EXPERIMENT_KEY = WEB_HOME_EXPERIMENT_KEY
CONVERSION_EVENTS = ["ddl_complete", "study_plan_item_complete", "focus_end"]

EXPERIMENT_DEFINITIONS: dict[str, dict[str, str | list[str]]] = {
    WEB_HOME_EXPERIMENT_KEY: {
        "name": "Web 首页 A/B",
        "description": "A=纸感流式，B=Bento 模块化；使用同一份今日真实数据。",
        "variants": ["a", "b"],
        "exposure_event": "web_home_view",
    },
    MOBILE_HOME_EXPERIMENT_KEY: {
        "name": "移动端首页 A/B/马克笔",
        "description": "A=纸感流式，B=Bento，B+马克笔=Bento 加少量重点强调；使用同一份真实数据。",
        "variants": ["a", "b", "b_marker"],
        "exposure_event": "home_view",
    },
}


def variants_for(experiment: Experiment) -> list[str]:
    """读取实验自身变体顺序，统计和校验均不写死 A/B。"""
    return [item.strip() for item in experiment.variants.split(",") if item.strip()]


def _not_found() -> AppError:
    return AppError("EXPERIMENT_NOT_FOUND", "实验不存在", 404)


async def ensure_experiment(db: AsyncSession, experiment_key: str) -> Experiment:
    """读取内置实验；测试库或尚未执行初始化时补一条默认关闭记录。"""
    definition = EXPERIMENT_DEFINITIONS.get(experiment_key)
    if definition is None:
        raise _not_found()
    experiment = await db.scalar(select(Experiment).where(Experiment.key == experiment_key))
    if experiment is not None:
        return experiment

    experiment = Experiment(
        key=experiment_key,
        name=str(definition["name"]),
        description=str(definition["description"]),
        enabled=False,
        traffic_percent=0,
        variants=",".join(definition["variants"]),
    )
    db.add(experiment)
    try:
        await db.commit()
    except IntegrityError:
        # 两个首次请求可能同时补建默认行；唯一键冲突后回滚并重查胜者。
        await db.rollback()
        experiment = await db.scalar(select(Experiment).where(Experiment.key == experiment_key))
        if experiment is None:
            raise
    else:
        await db.refresh(experiment)
    return experiment


async def ensure_default_experiment(db: AsyncSession) -> Experiment:
    """兼容 Web 旧调用：返回 Web 首页实验。"""
    return await ensure_experiment(db, EXPERIMENT_KEY)


def _bucket(user_id: uuid.UUID, salt: str = EXPERIMENT_KEY) -> int:
    """用用户 ID 与实验键计算稳定桶，不依赖随机数或设备信息。"""
    digest = hashlib.sha256(f"{salt}:{user_id}".encode()).hexdigest()
    return int(digest[:12], 16) % 100


async def get_assignment(
    db: AsyncSession,
    user_id: uuid.UUID,
    experiment_key: str = EXPERIMENT_KEY,
) -> ExperimentAssignment | None:
    """读取用户在指定实验中的分组。"""
    return await db.scalar(
        select(ExperimentAssignment).where(
            ExperimentAssignment.experiment_key == experiment_key,
            ExperimentAssignment.user_id == user_id,
        )
    )


def _auto_variant(experiment: Experiment, user_id: uuid.UUID) -> str:
    """按实验变体数稳定选择；Web 保留原有 50/50 计算方式。"""
    variants = variants_for(experiment)
    if experiment.key == WEB_HOME_EXPERIMENT_KEY:
        return "b" if _bucket(user_id, f"{experiment.key}:variant") < 50 else "a"
    digest = hashlib.sha256(f"{experiment.key}:variant:{user_id}".encode()).hexdigest()
    return variants[int(digest[:12], 16) % len(variants)]


def _result(
    experiment: Experiment,
    variant: str,
    source: str,
    manual: bool,
) -> tuple[Experiment, str, str, bool]:
    return experiment, variant, source, manual


async def resolve_config(
    db: AsyncSession,
    user_id: uuid.UUID,
    experiment_key: str = EXPERIMENT_KEY,
):
    """返回当前用户配置；手动选择始终可用，实验关闭时自动分组回退首组。"""
    experiment = await ensure_experiment(db, experiment_key)
    assignment = await get_assignment(db, user_id, experiment_key)
    if assignment is not None and assignment.source == "manual":
        return _result(experiment, assignment.variant, "manual", True)
    if not experiment.enabled:
        return _result(experiment, variants_for(experiment)[0], "default", False)
    if assignment is not None:
        return _result(experiment, assignment.variant, "auto", False)

    in_experiment = _bucket(user_id, experiment.key) < experiment.traffic_percent
    if not in_experiment:
        # 未命中流量的用户不写自动分组，后续扩大比例时仍可进入实验。
        return _result(experiment, variants_for(experiment)[0], "default", False)

    variant = _auto_variant(experiment, user_id)
    assignment = ExperimentAssignment(
        experiment_key=experiment.key,
        user_id=user_id,
        variant=variant,
        source="auto",
        assigned_at=now_utc(),
    )
    db.add(assignment)
    try:
        await db.commit()
    except IntegrityError:
        # 并发首次分流由唯一键裁决；回滚后读取已提交分组，不能向客户端抛 500。
        await db.rollback()
        experiment = await ensure_experiment(db, experiment_key)
        assignment = await get_assignment(db, user_id, experiment_key)
        if assignment is None:
            raise
    if assignment.source == "manual":
        return _result(experiment, assignment.variant, "manual", True)
    return _result(experiment, assignment.variant, "auto", False)


async def set_manual_variant(
    db: AsyncSession,
    user_id: uuid.UUID,
    variant: str | None,
    experiment_key: str = EXPERIMENT_KEY,
):
    """保存或清除手动预览；清除后恢复自动分流，不删除历史事件。"""
    experiment = await ensure_experiment(db, experiment_key)
    allowed = variants_for(experiment)
    if variant is not None and variant not in allowed:
        raise AppError(
            "EXPERIMENT_VARIANT_INVALID",
            f"不支持的实验分组；可选值：{', '.join(allowed)}",
            422,
        )

    assignment = await get_assignment(db, user_id, experiment_key)
    if variant is None:
        if assignment is not None and assignment.source == "manual":
            await db.delete(assignment)
            await db.commit()
        # 清除覆盖后重新走自动分流，而不是永远返回默认首组。
        return await resolve_config(db, user_id, experiment_key)

    if assignment is None:
        assignment = ExperimentAssignment(
            experiment_key=experiment_key,
            user_id=user_id,
            variant=variant,
            source="manual",
            assigned_at=now_utc(),
        )
        db.add(assignment)
    else:
        assignment.variant = variant
        assignment.source = "manual"
        assignment.assigned_at = now_utc()
    try:
        await db.commit()
    except IntegrityError:
        # 两个并发手动选择可能同时插入；以最后一次提交语义更新胜者行。
        await db.rollback()
        assignment = await get_assignment(db, user_id, experiment_key)
        if assignment is None:
            raise
        assignment.variant = variant
        assignment.source = "manual"
        assignment.assigned_at = now_utc()
        await db.commit()
        experiment = await ensure_experiment(db, experiment_key)
    return _result(experiment, variant, "manual", True)


async def list_experiments(db: AsyncSession) -> list[Experiment]:
    """返回实验列表，并保证全部内置实验存在。"""
    for key in EXPERIMENT_DEFINITIONS:
        await ensure_experiment(db, key)
    return list(await db.scalars(select(Experiment).order_by(Experiment.created_at)))


async def update_experiment(
    db: AsyncSession,
    enabled: bool | None,
    traffic_percent: int | None,
    experiment_key: str = EXPERIMENT_KEY,
) -> Experiment:
    """更新实验状态；前三个参数保留 Web 旧调用方式。"""
    experiment = await ensure_experiment(db, experiment_key)
    if enabled is not None:
        experiment.enabled = enabled
    if traffic_percent is not None:
        experiment.traffic_percent = traffic_percent
    if experiment.enabled and experiment.traffic_percent == 0:
        raise AppError("EXPERIMENT_TRAFFIC_REQUIRED", "开启实验前请设置大于 0 的流量比例", 422)
    await db.commit()
    await db.refresh(experiment)
    return experiment


async def experiment_stats(
    db: AsyncSession,
    window_days: int = 7,
    experiment_key: str = EXPERIMENT_KEY,
) -> list[dict]:
    """按实验自身 variants 和事件属性聚合曝光与转化用户，不推断显著性。"""
    experiment = await ensure_experiment(db, experiment_key)
    exposure_event = EXPERIMENT_DEFINITIONS[experiment_key]["exposure_event"]
    since = now_utc() - timedelta(days=window_days)
    rows = []
    for variant in variants_for(experiment):
        assigned = await db.scalar(
            select(func.count(ExperimentAssignment.id)).where(
                ExperimentAssignment.experiment_key == experiment_key,
                ExperimentAssignment.variant == variant,
                ExperimentAssignment.source == "auto",
            )
        )
        exposed = await db.scalar(
            select(func.count(distinct(AnalyticsEvent.user_id))).where(
                AnalyticsEvent.name == exposure_event,
                AnalyticsEvent.ts >= since,
                AnalyticsEvent.props["experiment_key"].astext == experiment_key,
                AnalyticsEvent.props["variant"].astext == variant,
                AnalyticsEvent.props["source"].astext == "auto",
            )
        )
        exposure = aliased(AnalyticsEvent)
        exposure_exists = exists(
            select(exposure.id).where(
                exposure.user_id == AnalyticsEvent.user_id,
                exposure.name == exposure_event,
                exposure.ts >= since,
                exposure.ts <= AnalyticsEvent.ts,
                exposure.props["experiment_key"].astext == experiment_key,
                exposure.props["variant"].astext == variant,
                exposure.props["source"].astext == "auto",
            )
        )
        converted = await db.scalar(
            select(func.count(distinct(AnalyticsEvent.user_id))).where(
                AnalyticsEvent.name.in_(CONVERSION_EVENTS),
                AnalyticsEvent.ts >= since,
                AnalyticsEvent.props["experiment_key"].astext == experiment_key,
                AnalyticsEvent.props["variant"].astext == variant,
                AnalyticsEvent.props["source"].astext == "auto",
                exposure_exists,
            )
        )
        rows.append(
            {
                "variant": variant,
                "assigned_users": assigned or 0,
                "exposed_users": exposed or 0,
                "converted_users": converted or 0,
                "conversion_rate": round((converted or 0) / exposed, 4) if exposed else None,
            }
        )
    return rows
