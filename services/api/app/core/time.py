"""时间工具：统一使用带时区时间，并按中国校园时区计算日期。"""

from datetime import UTC, date, datetime, time, timedelta
from zoneinfo import ZoneInfo

from app.core.config import settings

SHANGHAI_TZ = ZoneInfo(settings.app_timezone)
UTC = UTC


def now_utc() -> datetime:
    """返回当前 UTC 时间，数据库统一存 timestamptz。"""
    return datetime.now(UTC)


def local_now() -> datetime:
    """返回配置时区的当前时间。"""
    return datetime.now(SHANGHAI_TZ)


def local_today() -> date:
    """返回配置时区的今天日期，教学周与课表按该日期计算。"""
    return local_now().date()


def to_local(value: datetime) -> datetime:
    """把任意带时区时间转换为校园本地时间；无时区时拒绝猜测。"""
    if value.tzinfo is None:
        raise ValueError("时间必须包含时区")
    return value.astimezone(SHANGHAI_TZ)


def combine_local(day: date, value: time) -> datetime:
    """把日期和本地时间组合成带时区时间，正确处理夏令时之外的中国时区。"""
    if value.tzinfo is not None:
        value = value.replace(tzinfo=None)
    return datetime.combine(day, value, tzinfo=SHANGHAI_TZ)


def parse_hhmm(value: str) -> time:
    """解析 HH:MM 格式时间，供静音时段等配置使用。"""
    hour, minute = value.split(":", 1)
    return time(hour=int(hour), minute=int(minute))


def human_remaining(due_at: datetime, at: datetime | None = None) -> str:
    """生成不依赖大模型的截止时间剩余描述，供客户端直接展示。"""
    current = at or now_utc()
    seconds = int((due_at - current).total_seconds())
    if seconds <= 0:
        return "已截止"
    minutes = max(1, seconds // 60)
    if minutes < 60:
        return f"还剩 {minutes} 分钟"
    hours = minutes // 60
    if hours < 24:
        return f"还剩 {hours} 小时"
    days = hours // 24
    return f"还剩 {days} 天"


def day_bounds(day: date) -> tuple[datetime, datetime]:
    """返回本地某一天的起止 UTC 时间，用于查询当日数据。"""
    start = combine_local(day, time.min)
    end = start + timedelta(days=1)
    return start, end
