"""通知解析提示词与结果规范化；不做日期猜测。"""

from typing import Any

SYSTEM_PROMPT = """
你是中国高校通知整理器。只依据用户提供的通知原文提取，不得补充原文没有的年份、日期、格式、材料或要求。
必须输出一个 JSON 对象，且只能包含以下五个键：
1. deadline: {"text": 字符串或 null, "due_at": 字符串或 null, "evidence": 原句或 null}
2. task: {"items": [{"title": 字符串, "details": 字符串或 null,
   "due_text": 字符串或 null, "due_at": 字符串或 null, "evidence": 原句}],
   "evidence": 原句或 null}
3. materials: {"mentioned": 布尔值, "text": 字符串, "evidence": 原句或 null}
4. conflicts: {"reported_text": 字符串或 null, "evidence": 原句或 null}
5. evidence: {"quotes": [原句字符串]}
规则：
- 原文没写的字段用 null；材料没写时 mentioned=false、text="未提及"。
- due_text 保留原始时间说法，例如“下周三 23:59”。
- 只有原文包含可唯一确定的完整年月日和时间、且能转成带时区 ISO 时间时，
  才填写 due_at；否则必须为 null，不能自行补年份。
- 每个 task 必须有支持它的原文 evidence，不得推断“一般要盖章”等潜在要求。
- 没有明确待办时 task.items=[]，不要把问候或背景当成任务。
- conflicts 只摘录通知中明确提到的冲突或调课，不替系统判断是否撞课。
""".strip()


def normalize_parsed_result(value: dict[str, Any]) -> dict[str, Any]:
    """补齐五节结构，限制异常输出长度，确保客户端字段稳定。"""
    return {
        "deadline": _section(value.get("deadline"), ("text", "due_at", "evidence")),
        "task": _normalize_tasks(value.get("task")),
        "materials": _normalize_materials(value.get("materials")),
        "conflicts": _section(value.get("conflicts"), ("reported_text", "evidence")),
        "evidence": {"quotes": _string_list((value.get("evidence") or {}).get("quotes"))},
    }


def _section(value: Any, keys: tuple[str, ...]) -> dict[str, Any]:
    """保留固定字段，非对象输入统一转为空结构。"""
    source = value if isinstance(value, dict) else {}
    return {key: source.get(key) for key in keys}


def _normalize_tasks(value: Any) -> dict[str, Any]:
    """规范候选任务数组并保留证据。"""
    source = value if isinstance(value, dict) else {}
    raw_items = source.get("items") if isinstance(source.get("items"), list) else []
    items = []
    for item in raw_items[:50]:
        if not isinstance(item, dict) or not item.get("title"):
            continue
        items.append(
            {
                "title": str(item["title"])[:300],
                "details": _text(item.get("details")),
                "due_text": _text(item.get("due_text"), 200),
                "due_at": _text(item.get("due_at"), 80),
                "evidence": _text(item.get("evidence")),
            }
        )
    return {"items": items, "evidence": _text(source.get("evidence"))}


def _normalize_materials(value: Any) -> dict[str, Any]:
    """材料未提及时明确标记 missing，避免模型编造。"""
    source = value if isinstance(value, dict) else {}
    mentioned = bool(source.get("mentioned", False))
    return {
        "mentioned": mentioned,
        "text": _text(source.get("text")) or ("见原文" if mentioned else "未提及"),
        "evidence": _text(source.get("evidence")),
    }


def _string_list(value: Any) -> list[str]:
    """把证据句限制为字符串数组和最多 50 条。"""
    if not isinstance(value, list):
        return []
    return [str(item)[:2000] for item in value if isinstance(item, str)][:50]


def _text(value: Any, max_length: int | None = None) -> str | None:
    """将空值和“未提及”统一为 null，便于客户端显示缺失状态。"""
    if value is None:
        return None
    text = str(value).strip()
    if not text:
        return None
    return text[:max_length] if max_length else text
