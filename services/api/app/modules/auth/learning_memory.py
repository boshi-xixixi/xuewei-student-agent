"""学习记忆的读取、兼容解析与问答提示词格式化。"""

from typing import Any

LEARNING_MEMORY_KEY = "learning_memory"
MAX_ITEMS = 20
MAX_ITEM_LENGTH = 120


def read_learning_memory(preferences: Any) -> tuple[bool, list[str]]:
    """从账号偏好中安全读取学习记忆；旧数据或损坏内容按空记忆处理。"""
    if not isinstance(preferences, dict):
        return False, []
    raw = preferences.get(LEARNING_MEMORY_KEY)
    if not isinstance(raw, dict):
        return False, []
    enabled = raw.get("enabled") is True
    raw_items = raw.get("items")
    if not isinstance(raw_items, list):
        return enabled, []

    items: list[str] = []
    seen: set[str] = set()
    for value in raw_items[:MAX_ITEMS]:
        if not isinstance(value, str):
            continue
        text = " ".join(value.split())[:MAX_ITEM_LENGTH]
        if not text or text in seen:
            continue
        seen.add(text)
        items.append(text)
    return enabled, items


def format_learning_memory(user: Any) -> str:
    """生成仅供模型调整表达方式的偏好块；关闭或为空时返回空字符串。"""
    enabled, items = read_learning_memory(getattr(user, "preferences", None))
    if not enabled or not items:
        return ""
    lines = "\n".join(f"- {item}" for item in items)
    return (
        "【用户明确保存的学习偏好】\n"
        f"{lines}\n"
        "这些内容只用于调整解释方式、节奏和任务安排，不是课程、待办、通知或纪要事实；"
        "不得据此编造 source_refs。与真实校园数据冲突时，以真实记录为准。"
    )
