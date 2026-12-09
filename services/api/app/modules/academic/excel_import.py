"""Excel/CSV 课表解析：只生成可编辑候选，不直接写数据库。"""

import io
import re
from datetime import datetime, time

from app.core.errors import AppError

HEADERS = {
    "name": {"课程名称", "课程", "name", "course", "course_name"},
    "teacher": {"教师", "老师", "授课教师", "teacher"},
    "room": {"教室", "地点", "room", "location"},
    "weekday": {"星期", "星期几", "weekday"},
    "start_period": {"开始节次", "起始节", "start_period"},
    "end_period": {"结束节次", "截止节", "end_period"},
    "weeks": {"周次", "上课周", "weeks"},
    "week_type": {"单双周", "week_type"},
    "start_time": {"开始时间", "start_time"},
    "end_time": {"结束时间", "end_time"},
}


def parse_timetable_spreadsheet(content: bytes, filename: str, semester_id) -> dict:
    """读取第一个工作表并转换为候选课程；错误行通过 warnings 返回行号和原因。"""
    suffix = filename.rsplit(".", 1)[-1].lower() if "." in filename else ""
    if suffix == "xlsx":
        rows = _read_xlsx(content)
    elif suffix == "xls":
        rows = _read_xls(content)
    elif suffix == "csv":
        rows = [_parse_csv_row(line) for line in content.decode("utf-8-sig").splitlines()]
    else:
        raise AppError("EXCEL_FORMAT_UNSUPPORTED", "仅支持 xlsx、xls 或 csv 课表文件", 415)
    if not rows:
        return {"semester_id": semester_id, "candidates": [], "warnings": ["文件为空"]}

    header_index, mapping = _find_header(rows)
    if "name" not in mapping or "weekday" not in mapping:
        raise AppError(
            "EXCEL_HEADER_INVALID",
            "未找到“课程名称”或“星期”列，请下载模板核对表头",
            422,
        )
    courses: dict[tuple, dict] = {}
    warnings = []
    for row_number, row in enumerate(rows[header_index + 1 :], start=header_index + 2):
        if not any(_text(cell) for cell in row):
            continue
        try:
            values = {
                field: row[index] if index < len(row) else None for field, index in mapping.items()
            }
            name = _text(values.get("name"))
            if not name:
                warnings.append(f"第 {row_number} 行：课程名称为空，已忽略")
                continue
            weekday = _parse_weekday(values.get("weekday"))
            start_period = _int(values.get("start_period"), "开始节次", default=1)
            end_period = _int(values.get("end_period"), "结束节次", default=start_period)
            if weekday is None:
                raise ValueError("星期无法识别，请填 1-7 或 周一至周日")
            if start_period < 1 or end_period < start_period or end_period > 20:
                raise ValueError("节次必须满足 1 <= 开始 <= 结束 <= 20")
            week_type, week_numbers, week_warning = _parse_weeks(
                values.get("weeks"), values.get("week_type")
            )
            if week_warning:
                warnings.append(f"第 {row_number} 行：{week_warning}")
            session = {
                "weekday": weekday,
                "period_start": start_period,
                "period_end": end_period,
                "start_time": _time(values.get("start_time")),
                "end_time": _time(values.get("end_time")),
                "week_type": week_type,
                "week_numbers": week_numbers,
                "valid_from_week": min(week_numbers) if week_numbers else 1,
                "valid_to_week": max(week_numbers) if week_numbers else None,
                "room_override": _text(values.get("room")) or None,
            }
            teacher = _text(values.get("teacher")) or None
            room = _text(values.get("room")) or None
            key = (name, teacher, room)
            if key not in courses:
                courses[key] = {
                    "semester_id": semester_id,
                    "name": name,
                    "teacher": teacher,
                    "room": room,
                    "color": "#2F5BEA",
                    "recording_enabled": False,
                    "sessions": [],
                }
            courses[key]["sessions"].append(session)
        except (ValueError, TypeError) as exc:
            warnings.append(f"第 {row_number} 行：{exc}，已忽略")
    return {
        "semester_id": semester_id,
        "candidates": list(courses.values())[:200],
        "warnings": warnings[:200],
        "model": None,
    }


def _read_xlsx(content: bytes) -> list[list]:
    """读取 xlsx 第一个工作表的全部非空行。"""
    from openpyxl import load_workbook

    try:
        workbook = load_workbook(io.BytesIO(content), read_only=True, data_only=True)
    except Exception as exc:
        raise AppError("EXCEL_INVALID", "xlsx 文件损坏或已加密", 422) from exc
    sheet = workbook.worksheets[0]
    rows = [list(row) for row in sheet.iter_rows(values_only=True)]
    workbook.close()
    return rows


def _read_xls(content: bytes) -> list[list]:
    """使用 xlrd 读取旧版 .xls 第一个工作表。"""
    import xlrd

    try:
        workbook = xlrd.open_workbook(file_contents=content)
    except Exception as exc:
        raise AppError("EXCEL_INVALID", "xls 文件损坏或已加密", 422) from exc
    sheet = workbook.sheet_by_index(0)
    return [sheet.row_values(index) for index in range(sheet.nrows)]


def _parse_csv_row(line: str) -> list[str]:
    """解析简单 CSV 行并去掉常见引号。"""
    import csv

    return next(csv.reader([line]))


def _find_header(rows: list[list]) -> tuple[int, dict[str, int]]:
    """在前 10 行寻找可识别表头，允许标题和说明行存在。"""
    for index, row in enumerate(rows[:10]):
        mapping = {}
        for column, cell in enumerate(row):
            header = _text(cell).replace(" ", "").lower()
            for field, aliases in HEADERS.items():
                normalized = {item.replace(" ", "").lower() for item in aliases}
                if header in normalized:
                    mapping[field] = column
        if "name" in mapping and "weekday" in mapping:
            return index, mapping
    return 0, {}


def _text(value) -> str:
    """把单元格转为去空格文本，空值统一为空字符串。"""
    if value is None:
        return ""
    return str(value).strip()


def _int(value, label: str, default: int | None = None) -> int:
    """解析整数单元格，错误信息包含具体列名。"""
    text = _text(value)
    if not text and default is not None:
        return default
    try:
        return int(float(text))
    except ValueError as exc:
        raise ValueError(f"{label}不是整数") from exc


def _parse_weekday(value) -> int | None:
    """兼容 1-7、周一、星期一和英文 Mon。"""
    text = _text(value)
    if text.isdigit():
        number = int(text)
        return number if 1 <= number <= 7 else None
    mapping = {
        "一": 1,
        "二": 2,
        "三": 3,
        "四": 4,
        "五": 5,
        "六": 6,
        "日": 7,
        "天": 7,
        "mon": 1,
        "tue": 2,
        "wed": 3,
        "thu": 4,
        "fri": 5,
        "sat": 6,
        "sun": 7,
    }
    for key, number in mapping.items():
        if key in text.lower():
            return number
    return None


def _parse_weeks(weeks_value, parity_value) -> tuple[str, list[int] | None, str | None]:
    """解析 all/odd/even、1-16、1,3,5；返回周类型、自定义周次和警告。"""
    text = _text(weeks_value)
    parity = _text(parity_value).lower()
    if "单" in parity or parity == "odd":
        return "odd", None, None
    if "双" in parity or parity == "even":
        return "even", None, None
    if not text or text in {"all", "全部", "全周", "1-40"}:
        return "all", None, None
    if text in {"odd", "单周"}:
        return "odd", None, None
    if text in {"even", "双周"}:
        return "even", None, None
    numbers: set[int] = set()
    for part in re.split(r"[,，;；\s]+", text):
        if not part:
            continue
        match = re.fullmatch(r"(\d+)\s*[-~至]\s*(\d+)", part)
        if match:
            start, end = map(int, match.groups())
            if start > end or end > 40:
                return "all", None, "周次范围无效，已按全部周处理，请核对"
            numbers.update(range(start, end + 1))
        elif part.isdigit() and 1 <= int(part) <= 40:
            numbers.add(int(part))
        else:
            return "all", None, f"无法识别周次“{part}”，已按全部周处理，请核对"
    if numbers:
        return "all", sorted(numbers), None
    return "all", None, None


def _time(value):
    """兼容 Excel 时间对象和 HH:MM 文本；无法识别时返回 None 由学期节次表决定。"""
    if value is None or value == "":
        return None
    if isinstance(value, time):
        return value.replace(second=0, microsecond=0)
    if isinstance(value, datetime):
        return value.time().replace(second=0, microsecond=0)
    text = _text(value)
    try:
        return datetime.strptime(text[:5], "%H:%M").time()
    except ValueError:
        return None


def build_template_xlsx() -> bytes:
    """生成可直接填写的标准模板，包含一行示例。"""
    from openpyxl import Workbook
    from openpyxl.styles import Font

    workbook = Workbook()
    sheet = workbook.active
    sheet.title = "课表"
    headers = [
        "课程名称",
        "教师",
        "教室",
        "星期",
        "开始节次",
        "结束节次",
        "周次",
        "开始时间",
        "结束时间",
    ]
    sheet.append(headers)
    for cell in sheet[1]:
        cell.font = Font(bold=True)
    sheet.append(["高等数学", "张老师", "教学楼 A101", "周一", 1, 2, "1-16", "08:00", "09:40"])
    for column, width in zip("ABCDEFGHI", [20, 14, 18, 10, 12, 12, 14, 12, 12], strict=True):
        sheet.column_dimensions[column].width = width
    output = io.BytesIO()
    workbook.save(output)
    return output.getvalue()
