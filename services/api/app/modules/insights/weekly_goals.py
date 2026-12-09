"""按周保存和计算学习目标；目标定义与真实统计分开存储。"""

from datetime import date, timedelta
from typing import Any

from app.core.time import local_today

WEEKLY_GOALS_KEY = "weekly_goals"
MAX_WEEKS = 12
MAX_GOALS = 6
MAX_CUSTOM_TEXT = 80
GOAL_TYPES = {"ddl_completed", "focus_minutes", "review_count", "custom"}
GOAL_METRICS = {
    "ddl_completed": ("ddl", "completed", 1),
    "focus_minutes": ("focus", "focus_seconds", 60),
    "review_count": ("review", "reviews", 1),
}


def normalize_week_start(value: date | None = None) -> date:
    """把任意日期归一化为所在周的周一。"""
    current = value or local_today()
    return current - timedelta(days=current.isoweekday() - 1)


def read_week_goals(preferences: Any, week_start: date) -> dict[str, Any] | None:
    """读取指定周目标；结构损坏时按未设置处理，不影响周报统计。"""
    if not isinstance(preferences, dict):
        return None
    all_weeks = preferences.get(WEEKLY_GOALS_KEY)
    if not isinstance(all_weeks, dict):
        return None
    raw = all_weeks.get(week_start.isoformat())
    if not isinstance(raw, dict) or not isinstance(raw.get("goals"), list):
        return None

    goals: list[dict[str, Any]] = []
    for item in raw["goals"][:MAX_GOALS]:
        if not isinstance(item, dict):
            continue
        goal_type = item.get("type")
        goal_id = item.get("id")
        target = item.get("target")
        title = str(item.get("title") or "").strip()
        if goal_type not in GOAL_TYPES or not isinstance(goal_id, str):
            continue
        if not goal_id or len(goal_id) > 64 or not title or len(title) > MAX_CUSTOM_TEXT:
            continue
        if goal_type == "custom":
            target = 1
            done = item.get("done") is True
        else:
            if not isinstance(target, int) or isinstance(target, bool):
                continue
            if target < 1 or target > 10000:
                continue
            done = False
        goals.append(
            {
                "id": goal_id,
                "type": goal_type,
                "title": title,
                "target": target,
                "done": done,
            }
        )
    return {
        "confirmed_at": raw.get("confirmed_at")
        if isinstance(raw.get("confirmed_at"), str)
        else None,
        "goals": goals,
        "reflection": str(raw.get("reflection") or "")[:500],
    }


def write_week_goals(
    preferences: Any,
    week_start: date,
    goals: list[dict[str, Any]],
    confirmed_at: str | None,
    reflection: str,
) -> dict[str, Any]:
    """返回合并后的账号偏好；只清理超过 12 周的目标，不删除其他设置。"""
    all_weeks = (
        dict(preferences.get(WEEKLY_GOALS_KEY) or {}) if isinstance(preferences, dict) else {}
    )
    if not isinstance(all_weeks, dict):
        all_weeks = {}
    all_weeks[week_start.isoformat()] = {
        "goals": goals,
        "confirmed_at": confirmed_at,
        "reflection": reflection[:500],
        "updated_at": local_today().isoformat(),
    }
    cutoff = week_start - timedelta(weeks=MAX_WEEKS - 1)
    for key in list(all_weeks):
        try:
            key_date = date.fromisoformat(key)
        except ValueError:
            continue
        if key_date < cutoff:
            all_weeks.pop(key, None)
    merged = dict(preferences or {}) if isinstance(preferences, dict) else {}
    merged[WEEKLY_GOALS_KEY] = all_weeks
    return merged


def serialize_week_goals(
    stored: dict[str, Any] | None,
    report: dict[str, Any],
) -> dict[str, Any]:
    """把目标定义与周报真实统计合并，计算每项当前值和完成状态。"""
    raw_goals = stored["goals"] if stored else []
    result: list[dict[str, Any]] = []
    for goal in raw_goals:
        current = 0
        if goal["type"] in GOAL_METRICS:
            section, field, divisor = GOAL_METRICS[goal["type"]]
            value = report.get(section, {}).get(field, 0) or 0
            current = int(value // divisor) if divisor == 60 else int(value)
        else:
            current = 1 if goal.get("done") else 0
        target = int(goal["target"])
        result.append(
            {
                **goal,
                "current": current,
                "completed": current >= target,
                "progress": min(current / target, 1.0) if target else 0.0,
            }
        )
    completed_count = sum(item["completed"] for item in result)
    return {
        "week_start": report["week_start"],
        "week_end": report["week_end"],
        "confirmed_at": stored.get("confirmed_at") if stored else None,
        "reflection": stored.get("reflection", "") if stored else "",
        "goals": result,
        "completed_count": completed_count,
        "total_count": len(result),
    }
