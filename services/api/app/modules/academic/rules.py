"""教学周与时间冲突的纯规则函数，禁止 import 任何 LLM 客户端。"""

from datetime import date, timedelta

from app.core.errors import AppError
from app.models.academic import Holiday, Semester


def teaching_week(day: date, semester: Semester) -> int | None:
    """计算教学周：start_date 为第 1 周周一，超出学期返回 None。"""
    if day < semester.start_date or day > semester.end_date:
        return None
    return (day - semester.start_date).days // 7 + 1


def week_parity(week: int | None) -> str | None:
    """返回单双周标识，供 week_type=odd/even 过滤。"""
    if week is None:
        return None
    return "odd" if week % 2 == 1 else "even"


def week_date_range(semester: Semester, week: int) -> tuple[date, date]:
    """返回某教学周的周一和周日，并校验是否越过学期总周数。"""
    if week < 1 or week > semester.total_weeks:
        raise AppError("WEEK_OUT_OF_RANGE", f"教学周需在 1~{semester.total_weeks} 之间", 400)
    start = semester.start_date + timedelta(weeks=week - 1)
    return start, start + timedelta(days=6)


def effective_weekday(day: date, holiday: Holiday | None) -> int:
    """节假日返回 0，调休返回指定 weekday，普通日期返回 ISO 星期。"""
    if holiday is None:
        return day.isoweekday()
    if holiday.type == "holiday":
        return 0
    return holiday.makeup_weekday or day.isoweekday()


def session_matches_week(
    week: int | None, week_type: str, start: int, end: int, week_numbers: list[int] | None = None
) -> bool:
    """判断课次在当前教学周是否有效；自定义周次优先于单双周过滤。"""
    if week is None or week < start or (end is not None and week > end):
        return False
    if week_numbers is not None:
        return week in week_numbers
    if week_type == "odd":
        return week % 2 == 1
    if week_type == "even":
        return week % 2 == 0
    return True


def periods_overlap(a_start: int, a_end: int, b_start: int, b_end: int) -> bool:
    """按节次判断两节课是否重叠，相邻节次不算冲突。"""
    return not (a_end < b_start or b_end < a_start)


def time_ranges_overlap(a_start, a_end, b_start, b_end) -> bool:
    """有显式时间时优先按时间判断；任何一端缺失则退回节次判断。"""
    if None in (a_start, a_end, b_start, b_end):
        return False
    return a_start < b_end and b_start < a_end
