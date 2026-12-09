"""子任务、今晚计划、学习计划与专注 HTTP 接口。"""

import uuid
from datetime import date

from fastapi import APIRouter, Depends, Query

from app.core.database import get_db
from app.core.deps import CurrentUser, get_owned_or_404
from app.core.ratelimit import check_user_rate_limit
from app.models.ddl import Ddl
from app.modules.study import focus, planner, plans, tasks
from app.schemas.study import (
    AITaskBreakdownRequest,
    ConfirmAICandidatesRequest,
    FocusEndRequest,
    FocusListOut,
    FocusOut,
    FocusPauseRequest,
    FocusResumeRequest,
    FocusStartRequest,
    FocusStatsOut,
    PlanCreate,
    PlanItemOut,
    PlanItemUpdate,
    PlanOut,
    SubtaskCreate,
    SubtaskOut,
    SubtaskUpdate,
    TonightRequest,
    TonightResponse,
)

router = APIRouter(tags=["学习计划与专注"])


@router.get("/ddls/{ddl_id}/subtasks", response_model=list[SubtaskOut], summary="DDL 子任务列表")
async def list_subtasks(ddl_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """先校验 DDL 归属，再返回其全部子任务。"""
    await get_owned_or_404(db, Ddl, ddl_id, user.id)
    return await tasks.list_subtasks(db, user.id, ddl_id)


@router.post(
    "/ddls/{ddl_id}/subtasks", response_model=SubtaskOut, status_code=201, summary="创建子任务"
)
async def create_subtask(
    ddl_id: uuid.UUID, data: SubtaskCreate, user: CurrentUser, db=Depends(get_db)
):
    """在本人 DDL 下创建子任务。"""
    await get_owned_or_404(db, Ddl, ddl_id, user.id)
    await check_user_rate_limit(user.id, "subtask_write", 120, 60)
    return await tasks.create_subtask(db, user.id, ddl_id, data)


@router.patch("/subtasks/{subtask_id}", response_model=SubtaskOut, summary="修改子任务")
async def update_subtask(
    subtask_id: uuid.UUID, data: SubtaskUpdate, user: CurrentUser, db=Depends(get_db)
):
    """更新标题、状态、顺序或预计耗时。"""
    return await tasks.update_subtask(db, user.id, subtask_id, data)


@router.delete("/subtasks/{subtask_id}", status_code=204, summary="删除子任务")
async def delete_subtask(subtask_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """删除本人子任务，不影响历史计划快照。"""
    await tasks.delete_subtask(db, user.id, subtask_id)


@router.post(
    "/ddls/{ddl_id}/subtasks/reorder", response_model=list[SubtaskOut], summary="重排子任务"
)
async def reorder_subtasks(ddl_id: uuid.UUID, data: dict, user: CurrentUser, db=Depends(get_db)):
    """按 ordered_ids 全量顺序重排。"""
    from app.schemas.study import ReorderSubtasksRequest

    request = ReorderSubtasksRequest.model_validate(data)
    await get_owned_or_404(db, Ddl, ddl_id, user.id)
    return await tasks.reorder_subtasks(db, user.id, ddl_id, request.ordered_ids)


@router.post(
    "/ddls/{ddl_id}/subtasks/ai-candidates",
    summary="生成 AI 拆任务候选",
)
async def ai_breakdown(
    ddl_id: uuid.UUID, data: AITaskBreakdownRequest, user: CurrentUser, db=Depends(get_db)
):
    """基于 DDL 标题、描述和证据生成候选，不直接写正式任务。"""
    from app.core.config import settings
    from app.modules.ai.client import chat_json
    from app.schemas.study import AITaskBreakdownResponse, AITaskCandidate

    ddl = await get_owned_or_404(db, Ddl, ddl_id, user.id)
    await check_user_rate_limit(user.id, "task_ai_breakdown", 10, 60)
    course_context = "无"
    if data.use_course_context and ddl.course_id:
        from sqlalchemy import select

        from app.models.recording import Minute

        minute = await db.scalar(
            select(Minute)
            .where(Minute.user_id == user.id, Minute.course_id == ddl.course_id)
            .order_by(Minute.generated_at.desc().nullslast(), Minute.created_at.desc())
            .limit(1)
        )
        if minute is not None:
            course_context = (
                f"主题：{minute.topic or '无'}；摘要：{minute.summary or '无'}；"
                f"重点：{minute.key_points or []}"
            )[:6000]
    prompt = (
        "把下面的学习任务拆成可执行的小步骤，只输出 JSON："
        '{"candidates":[{"title":"...","estimated_minutes":25,"evidence":"..."}]}。'
        "每步必须依据给定任务，不得编造截止时间或要求；evidence 引用任务描述/证据，"
        f"最多 {data.max_items} 步。\n标题：{ddl.title}\n描述：{ddl.description or '无'}\n"
        f"原文证据：{ddl.evidence or '无'}\n最近课程纪要（仅用于拆分参考）：{course_context}"
    )
    result = await chat_json(
        "你是克制的学习任务拆分助手，只输出有依据的 JSON，不替用户创建任务。",
        prompt,
        user_id=user.id,
        db=db,
    )
    raw = result.get("candidates")
    if not isinstance(raw, list):
        from app.core.errors import AppError

        raise AppError("AI_INVALID_JSON", "AI 未返回有效候选", 502)
    candidates = []
    for item in raw[: data.max_items]:
        if not isinstance(item, dict) or not item.get("title"):
            continue
        candidates.append(
            AITaskCandidate(
                title=str(item["title"])[:300],
                estimated_minutes=max(1, min(600, int(item.get("estimated_minutes") or 25))),
                evidence=str(item.get("evidence") or ddl_evidence(ddl))[:2000],
            )
        )
    return AITaskBreakdownResponse(
        ddl_id=ddl.id, candidates=candidates, model=settings.ark_llm_model
    )


def ddl_evidence(ddl) -> str:
    """AI 候选缺少独立依据时回退到 DDL 自身证据，不虚构来源。"""
    return ddl.evidence or ddl.description or ddl.title


@router.post(
    "/ddls/{ddl_id}/subtasks/confirm-candidates",
    response_model=list[SubtaskOut],
    status_code=201,
    summary="确认 AI 拆任务候选",
)
async def confirm_candidates(
    ddl_id: uuid.UUID, data: ConfirmAICandidatesRequest, user: CurrentUser, db=Depends(get_db)
):
    """用户确认后才将候选批量写入正式子任务。"""
    await get_owned_or_404(db, Ddl, ddl_id, user.id)
    existing = await tasks.list_subtasks(db, user.id, ddl_id)
    created = []
    for position, candidate in enumerate(data.candidates, start=len(existing)):
        created.append(
            await tasks.create_subtask(
                db,
                user.id,
                ddl_id,
                SubtaskCreate(
                    title=candidate.title,
                    estimated_minutes=candidate.estimated_minutes,
                    evidence=candidate.evidence,
                    position=position,
                ),
                source="ai_confirmed",
            )
        )
    return created


@router.post("/study/tonight", response_model=TonightResponse, summary="今晚任务排序建议")
async def tonight(data: TonightRequest, user: CurrentUser, db=Depends(get_db)):
    """按确定性规则返回今晚建议，不自动创建计划。"""
    return await planner.suggest_tonight(
        db,
        user.id,
        available_minutes=data.available_minutes,
        limit=data.limit,
        at=data.at,
    )


@router.get("/study/plans", response_model=list[PlanOut], summary="学习计划列表")
async def list_plans(
    user: CurrentUser,
    plan_date: date | None = None,
    status: str | None = None,
    limit: int = Query(default=30, ge=1, le=100),
    db=Depends(get_db),
):
    """按日期和状态查询本人计划。"""
    return await plans.list_plans(db, user.id, plan_date, status, limit)


@router.post("/study/plans", response_model=PlanOut, status_code=201, summary="创建学习计划")
async def create_plan(data: PlanCreate, user: CurrentUser, db=Depends(get_db)):
    """创建草稿计划，关联任务必须属于本人。"""
    return await plans.create_plan(db, user.id, data)


@router.get("/study/plans/{plan_id}", response_model=PlanOut, summary="学习计划详情")
async def get_plan(plan_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """读取计划及有序条目。"""
    return await plans.get_plan(db, user.id, plan_id)


@router.post("/study/plans/{plan_id}/confirm", response_model=PlanOut, summary="确认学习计划")
async def confirm_plan(plan_id: uuid.UUID, user: CurrentUser, db=Depends(get_db)):
    """确认计划后才作为正式安排。"""
    return await plans.confirm_plan(db, user.id, plan_id)


@router.patch(
    "/study/plans/{plan_id}/items/{item_id}", response_model=PlanItemOut, summary="更新计划项"
)
async def update_plan_item(
    plan_id: uuid.UUID,
    item_id: uuid.UUID,
    data: PlanItemUpdate,
    user: CurrentUser,
    db=Depends(get_db),
):
    """完成、跳过或调整计划项。"""
    return await plans.update_plan_item(db, user.id, plan_id, item_id, data)


@router.post("/focus/sessions", response_model=FocusOut, status_code=201, summary="开始专注")
async def start_focus(data: FocusStartRequest, user: CurrentUser, db=Depends(get_db)):
    """开始番茄钟；相同客户端会话 ID 重试返回原会话。"""
    await check_user_rate_limit(user.id, "focus_start", 120, 60)
    return await focus.start_focus(db, user.id, data)


@router.get("/focus/sessions", response_model=FocusListOut, summary="专注记录")
async def list_focus(
    user: CurrentUser,
    day: date | None = None,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    db=Depends(get_db),
):
    """分页查询本人专注记录。"""
    items, total = await focus.list_focus(db, user.id, day=day, page=page, page_size=page_size)
    return FocusListOut(items=items, total=total, page=page, page_size=page_size)


@router.get("/focus/stats", response_model=FocusStatsOut, summary="今日或本周专注统计")
async def focus_stats(
    user: CurrentUser,
    period: str = Query(default="today", pattern="^(today|week)$"),
    db=Depends(get_db),
):
    """按校园时区汇总专注时长和中断次数。"""
    return await focus.focus_stats(db, user.id, period)


@router.post("/focus/sessions/{session_id}/pause", response_model=FocusOut, summary="暂停专注")
async def pause_focus(
    session_id: uuid.UUID,
    user: CurrentUser,
    data: FocusPauseRequest | None = None,
    db=Depends(get_db),
):
    """暂停计时，重复暂停幂等。"""
    return await focus.pause_focus(db, user.id, session_id, data.at if data else None)


@router.post("/focus/sessions/{session_id}/resume", response_model=FocusOut, summary="恢复专注")
async def resume_focus(
    session_id: uuid.UUID,
    data: FocusResumeRequest | None = None,
    user: CurrentUser = None,
    db=Depends(get_db),
):
    """恢复暂停的会话。"""
    return await focus.resume_focus(db, user.id, session_id, data.at if data else None)


@router.post("/focus/sessions/{session_id}/end", response_model=FocusOut, summary="结束或放弃专注")
async def end_focus(
    session_id: uuid.UUID, data: FocusEndRequest, user: CurrentUser, db=Depends(get_db)
):
    """结束专注并幂等回写任务实际用时。"""
    return await focus.end_focus(db, user.id, session_id, data)
