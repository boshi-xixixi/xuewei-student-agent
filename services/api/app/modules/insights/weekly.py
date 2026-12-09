"""按校园时区聚合指定周的学习行为，所有数字来自真实业务记录。"""

from datetime import timedelta

from sqlalchemy import func, select

from app.core.time import day_bounds, local_today
from app.models.ddl import Ddl
from app.models.question import Question
from app.models.study import FocusSession


async def build_weekly_report(db, user_id, week_start=None) -> dict:
    """生成周一至周日的周报；week_start 不是周一时归一化到所在周一。"""
    today = local_today()
    start_date = week_start or today - timedelta(days=today.isoweekday() - 1)
    start_date = start_date - timedelta(days=start_date.isoweekday() - 1)
    start, _ = day_bounds(start_date)
    # day_bounds 返回次日零点；周报必须覆盖完整 7 天，而不是只统计周一。
    next_monday = start + timedelta(days=7)
    end = next_monday - timedelta(microseconds=1)
    end_date = start_date + timedelta(days=6)

    completed_ddls = await db.scalar(
        select(func.count(Ddl.id)).where(
            Ddl.user_id == user_id,
            Ddl.status == "completed",
            Ddl.completed_at >= start,
            Ddl.completed_at <= end,
        )
    )
    postponed_ddls = await db.scalar(
        select(func.count(Ddl.id)).where(
            Ddl.user_id == user_id,
            Ddl.postponed_to.is_not(None),
            Ddl.updated_at >= start,
            Ddl.updated_at <= end,
        )
    )
    overdue_ddls = await db.scalar(
        select(func.count(Ddl.id)).where(
            Ddl.user_id == user_id,
            Ddl.status == "pending",
            Ddl.due_at < start,
        )
    )
    focus_rows = list(
        await db.scalars(
            select(FocusSession).where(
                FocusSession.user_id == user_id,
                FocusSession.started_at >= start,
                FocusSession.started_at <= end,
                FocusSession.status.in_(["completed", "abandoned"]),
            )
        )
    )
    wrong_added = await db.scalar(
        select(func.count(Question.id)).where(
            Question.user_id == user_id,
            Question.question_type == "wrong",
            Question.created_at >= start,
            Question.created_at <= end,
        )
    )
    good_added = await db.scalar(
        select(func.count(Question.id)).where(
            Question.user_id == user_id,
            Question.question_type == "good",
            Question.created_at >= start,
            Question.created_at <= end,
        )
    )

    review_stats = await _review_stats(db, user_id, start, end)
    grade_stats = await _grade_stats(db, user_id, start, end)
    focus_seconds = sum(row.focus_seconds for row in focus_rows)
    summary = (
        f"本周完成 {completed_ddls or 0} 项待办，专注 {focus_seconds // 60} 分钟，"
        f"复习 {review_stats['reviews']} 次，新增错题 {wrong_added or 0} 道。"
    )
    return {
        "week_start": start_date,
        "week_end": end_date,
        "ddl": {
            "completed": completed_ddls or 0,
            "postponed": postponed_ddls or 0,
            "overdue": overdue_ddls or 0,
        },
        "focus": {
            "sessions": len(focus_rows),
            "focus_seconds": focus_seconds,
            "interruptions": sum(row.interruptions for row in focus_rows),
        },
        "review": review_stats,
        "questions": {"wrong_added": wrong_added or 0, "good_added": good_added or 0},
        "grades": grade_stats,
        "summary": summary,
    }


async def _review_stats(db, user_id, start, end) -> dict:
    """动态读取复习日志，避免复习模块尚未加载时产生循环导入。"""
    try:
        from app.models.review import ReviewLog
    except ImportError:
        return {"reviews": 0, "correct": 0, "accuracy": None}
    rows = list(
        await db.scalars(
            select(ReviewLog).where(
                ReviewLog.user_id == user_id,
                ReviewLog.reviewed_at >= start,
                ReviewLog.reviewed_at <= end,
            )
        )
    )
    # rating >= 3 视为记住；具体评分映射由复习模块统一。
    correct = sum(getattr(row, "rating", 0) >= 3 for row in rows)
    return {
        "reviews": len(rows),
        "correct": correct,
        "accuracy": round(correct / len(rows), 4) if rows else None,
    }


async def _grade_stats(db, user_id, start, end) -> dict:
    """统计本周成绩录入数；最新均分在考试模块存在时复用其汇总。"""
    try:
        from app.models.exam import CourseGrade
        from app.modules.exam.service import summarize_grades
    except ImportError:
        return {"grades_recorded": 0, "latest_weighted_average": None}
    count = await db.scalar(
        select(func.count(CourseGrade.id)).where(
            CourseGrade.user_id == user_id,
            CourseGrade.recorded_at >= start,
            CourseGrade.recorded_at <= end,
        )
    )
    summary = await summarize_grades(db, user_id)
    return {
        "grades_recorded": count or 0,
        "latest_weighted_average": summary.get("weighted_average"),
    }
