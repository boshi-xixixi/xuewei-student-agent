"""轻量自建埋点：批量接收、事件白名单与服务端关键事件写入。"""

import uuid
from datetime import timedelta
from typing import Any

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.time import now_utc
from app.models.analytics import AnalyticsEvent

# 与《技术栈方案》5.2 对齐；允许补充业务事件，但拒绝明显无意义的高频事件。
EVENT_NAMES = {
    "app_open",
    "briefing_view",
    "briefing_action",
    "timetable_import_start",
    "timetable_import_success",
    "record_start",
    "record_stop",
    "record_interrupted",
    "minutes_view",
    "minutes_edit",
    "notify_parse_start",
    "notify_parse_confirm",
    "ddl_complete",
    "notify_receive",
    "notify_open",
    "notify_action",
    "notify_feedback",
    "qa_ask",
    "qa_answer_cited",
    "task_breakdown_confirm",
    "study_plan_create",
    "study_plan_confirm",
    "study_plan_item_complete",
    "focus_start",
    "focus_pause",
    "focus_resume",
    "focus_end",
    "review_card_confirm",
    "review_submit",
    "question_create",
    "question_ocr",
    "file_job_create",
    "file_job_complete",
    "grade_create",
    "weekly_report_view",
    "web_home_view",
    "home_view",
    "experiment_exposure",
    "error_client",
}
MAX_PROPS_BYTES = 16 * 1024


async def track_events(db: AsyncSession, user_id, events: list[dict[str, Any]]) -> int:
    """批量写入客户端事件，返回实际接收数量。

    时间戳允许客户端提供，但限制在未来 5 分钟到过去 30 天，避免脏数据。
    """
    current = now_utc()
    accepted = 0
    for item in events:
        name = item["name"]
        if name not in EVENT_NAMES:
            # 未知事件不直接丢弃整批，便于产品扩展；props 仍受大小限制。
            if not name.startswith(("client_", "server_")):
                continue
        ts = item.get("ts") or current
        if ts.tzinfo is None:
            continue
        if ts > current + timedelta(minutes=5) or ts < current - timedelta(days=30):
            ts = current
        props = item.get("props") or {}
        if len(str(props).encode("utf-8")) > MAX_PROPS_BYTES:
            props = {"_truncated": True}
        db.add(
            AnalyticsEvent(
                user_id=user_id,
                name=name,
                props=props,
                platform=item.get("platform") or "unknown",
                app_version=item.get("app_version"),
                session_id=item.get("session_id"),
                ts=ts,
            )
        )
        accepted += 1
    await db.commit()
    return accepted


async def track_server_event(
    db: AsyncSession,
    user_id: uuid.UUID | None,
    name: str,
    props: dict | None = None,
    platform: str = "server",
) -> None:
    """写入可信的服务端关键业务事件；调用方负责提交或跟随当前事务。"""
    db.add(
        AnalyticsEvent(
            user_id=user_id,
            name=name,
            props=props or {},
            platform=platform,
        )
    )
