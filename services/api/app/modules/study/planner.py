"""可解释的确定性今晚排序。

分值只用于排序，不代表 AI 判断：逾期和硬截止优先，其次是优先级、
剩余时间、任务粒度和预计耗时。相同分值按截止时间、创建时间稳定排序。
"""

from datetime import timedelta

from sqlalchemy import select

from app.core.errors import AppError
from app.core.time import local_now, to_local
from app.models.ddl import Ddl
from app.models.study import TaskSubtask

RULE_VERSION = "tonight-v1"


def estimate_ddl_minutes(ddl: Ddl) -> int:
    """根据描述和优先级给未拆分 DDL 一个保守预计值，不伪造精确耗时。"""
    if ddl.priority == "high":
        return 60
    if ddl.priority == "low":
        return 25
    return 40


def calculate_score(
    ddl: Ddl, remaining_minutes: float | None, estimated_minutes: int
) -> tuple[int, list[str]]:
    """计算 0~100 的排序分和人类可读原因。"""
    score = 30
    reasons = ["尚未拆分" if estimated_minutes >= 40 else "可快速开始"]
    if remaining_minutes is None:
        score -= 8
        reasons.append("没有明确截止时间")
    elif remaining_minutes < 0:
        score += 45
        reasons.append("已经逾期")
    elif remaining_minutes <= 180:
        score += 35
        reasons.append("3 小时内截止")
    elif remaining_minutes <= 1440:
        score += 25
        reasons.append("24 小时内截止")
    elif remaining_minutes <= 4320:
        score += 12
        reasons.append("3 天内截止")
    else:
        reasons.append("截止时间尚远")

    if ddl.hardness == "hard":
        score += 12
        reasons.append("不可延期")
    if ddl.priority == "high":
        score += 10
        reasons.append("高优先级")
    elif ddl.priority == "low":
        score -= 5
        reasons.append("低优先级")
    if estimated_minutes <= 25:
        score += 4
        reasons.append("适合先完成小件")
    elif estimated_minutes > 90:
        score -= 3
        reasons.append("需要分段完成")
    return max(0, min(100, score)), reasons


async def suggest_tonight(db, user_id, *, available_minutes=120, limit=8, at=None) -> dict:
    """生成今晚建议；预计总耗时超过可用时间后停止选择并返回延后数量。"""
    current = at or local_now()
    if current.tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", "at 必须包含时区", 422)
    ddls = list(
        await db.scalars(
            select(Ddl)
            .where(Ddl.user_id == user_id, Ddl.status == "pending")
            .order_by(Ddl.due_at.is_(None), Ddl.due_at, Ddl.created_at)
            .limit(200)
        )
    )
    ddl_ids = [item.id for item in ddls]
    subtasks = []
    if ddl_ids:
        subtasks = list(
            await db.scalars(
                select(TaskSubtask).where(
                    TaskSubtask.user_id == user_id,
                    TaskSubtask.ddl_id.in_(ddl_ids),
                    TaskSubtask.status == "pending",
                )
            )
        )
    by_ddl: dict = {}
    for subtask in subtasks:
        by_ddl.setdefault(subtask.ddl_id, []).append(subtask)

    candidates = []
    for ddl in ddls:
        remaining = (ddl.due_at - current).total_seconds() / 60 if ddl.due_at else None
        children = sorted(by_ddl.get(ddl.id, []), key=lambda row: (row.position, row.created_at))
        if children:
            for subtask in children:
                estimate = subtask.estimated_minutes or 25
                score, reasons = calculate_score(ddl, remaining, estimate)
                candidates.append(
                    {
                        "ddl_id": ddl.id,
                        "subtask_id": subtask.id,
                        "title": subtask.title,
                        "course_id": ddl.course_id,
                        "due_at": ddl.due_at,
                        "estimated_minutes": estimate,
                        "score": score,
                        "reasons": reasons,
                        "_sort_due": ddl.due_at or current + timedelta(days=3650),
                        "_created_at": ddl.created_at,
                    }
                )
        else:
            estimate = estimate_ddl_minutes(ddl)
            score, reasons = calculate_score(ddl, remaining, estimate)
            candidates.append(
                {
                    "ddl_id": ddl.id,
                    "subtask_id": None,
                    "title": ddl.title,
                    "course_id": ddl.course_id,
                    "due_at": ddl.due_at,
                    "estimated_minutes": estimate,
                    "score": score,
                    "reasons": reasons,
                    "_sort_due": ddl.due_at or current + timedelta(days=3650),
                    "_created_at": ddl.created_at,
                }
            )
    candidates.sort(key=lambda row: (-row["score"], row["_sort_due"], row["_created_at"]))
    selected = []
    used = 0
    for item in candidates:
        if len(selected) >= limit:
            break
        # 第一项即使超过可用时间也保留，让用户看到最紧急任务。
        if selected and used + item["estimated_minutes"] > available_minutes:
            continue
        selected.append(item)
        used += item["estimated_minutes"]
    for item in selected:
        item.pop("_sort_due", None)
        item.pop("_created_at", None)
    return {
        "date": to_local(current).date(),
        "available_minutes": available_minutes,
        "items": selected,
        "deferred_count": max(0, len(candidates) - len(selected)),
        "rule_version": RULE_VERSION,
    }
