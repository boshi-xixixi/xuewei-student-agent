"""Web/移动端实验分流、手动覆盖、权限、隔离与统计测试。"""

import asyncio
from datetime import timedelta

from tests.conftest import TestSessionFactory, auth_headers, create_test_user, login


async def test_experiment_default_off_and_manual_choice(client):
    """默认关闭；手动选择可跨请求保持，清除后恢复自动配置。"""
    await create_test_user("experiment@example.com")
    headers = auth_headers(await login(client, "experiment@example.com"))

    config = await client.get("/api/v1/experiments/web-home", headers=headers)
    assert config.status_code == 200, config.text
    assert config.json()["variant"] == "a"
    assert config.json()["source"] == "default"

    chosen = await client.put(
        "/api/v1/experiments/web-home/choice", headers=headers, json={"variant": "b"}
    )
    assert chosen.status_code == 200
    assert chosen.json()["variant"] == "b"
    assert chosen.json()["source"] == "manual"

    again = await client.get("/api/v1/experiments/web-home", headers=headers)
    assert again.json()["manual_override"] is True

    cleared = await client.put(
        "/api/v1/experiments/web-home/choice", headers=headers, json={"variant": None}
    )
    assert cleared.status_code == 200
    assert cleared.json()["source"] in {"default", "auto"}
    assert cleared.json()["manual_override"] is False


async def test_admin_experiment_controls_and_stats(client):
    """仅管理员可改流量；开启前必须设置流量，统计只包含自动分组。"""
    await create_test_user("experiment-admin@example.com", role="admin")
    await create_test_user("experiment-student@example.com")
    admin_headers = auth_headers(await login(client, "experiment-admin@example.com"))
    student_headers = auth_headers(await login(client, "experiment-student@example.com"))

    forbidden = await client.get("/api/admin/experiments", headers=student_headers)
    assert forbidden.status_code == 403

    experiments = await client.get("/api/admin/experiments", headers=admin_headers)
    assert experiments.status_code == 200
    assert experiments.json()[0]["enabled"] is False

    invalid = await client.patch(
        "/api/admin/experiments/web_home_bento",
        headers=admin_headers,
        json={"enabled": True, "traffic_percent": 0},
    )
    assert invalid.status_code == 422
    assert invalid.json()["error"]["code"] == "EXPERIMENT_TRAFFIC_REQUIRED"

    updated = await client.patch(
        "/api/admin/experiments/web_home_bento",
        headers=admin_headers,
        json={"enabled": True, "traffic_percent": 100},
    )
    assert updated.status_code == 200
    assert updated.json()["traffic_percent"] == 100

    # 流量 100 时首次访问会创建稳定自动分组；重复请求不随机变化。
    first = await client.get("/api/v1/experiments/web-home", headers=student_headers)
    second = await client.get("/api/v1/experiments/web-home", headers=student_headers)
    assert first.json()["source"] == "auto"
    assert first.json()["variant"] == second.json()["variant"]

    # 手动预览不能覆盖自动分组；清除后必须回到原来的 A/B，而不是重新随机。
    original_variant = first.json()["variant"]
    preview_variant = "b" if original_variant == "a" else "a"
    chosen = await client.put(
        "/api/v1/experiments/web-home/choice",
        headers=student_headers,
        json={"variant": preview_variant},
    )
    assert chosen.json()["source"] == "manual"
    cleared = await client.put(
        "/api/v1/experiments/web-home/choice",
        headers=student_headers,
        json={"variant": None},
    )
    assert cleared.status_code == 200
    assert cleared.json()["source"] == "auto"
    assert cleared.json()["variant"] == original_variant

    stats = await client.get(
        "/api/admin/experiments/web_home_bento/stats?days=7", headers=admin_headers
    )
    assert stats.status_code == 200
    assert stats.json()["window_days"] == 7
    assert len(stats.json()["totals"]) == 2
    assert stats.json()["note"]


async def test_traffic_miss_does_not_lock_assignment(client, db, monkeypatch):
    """未命中流量时保持未分组；扩大流量后同一账号仍可正常进入实验。"""
    from sqlalchemy import select

    from app.models.user import User
    from app.modules.experiment import service

    await create_test_user("experiment-traffic@example.com")
    user = await db.scalar(select(User).where(User.email == "experiment-traffic@example.com"))
    experiment = await service.ensure_default_experiment(db)
    experiment.enabled = True
    experiment.traffic_percent = 50
    await db.commit()

    monkeypatch.setattr(
        service,
        "_bucket",
        lambda _user_id, salt=service.EXPERIMENT_KEY: 99 if salt == service.EXPERIMENT_KEY else 10,
    )
    skipped = await service.resolve_config(db, user.id)
    assert skipped[1] == "a"
    assert skipped[2] == "default"
    assert await service.get_assignment(db, user.id) is None

    monkeypatch.setattr(
        service,
        "_bucket",
        lambda _user_id, salt=service.EXPERIMENT_KEY: 10 if salt == service.EXPERIMENT_KEY else 20,
    )
    assigned = await service.resolve_config(db, user.id)
    assert assigned[1] == "b"
    assert assigned[2] == "auto"
    again = await service.resolve_config(db, user.id)
    assert again[1] == "b"
    assert again[2] == "auto"


async def test_experiment_stats_require_post_exposure_conversion(client, db):
    """曝光前的完成事件不算转化；曝光后的同用户事件才计入。"""
    from sqlalchemy import select

    from app.models.analytics import AnalyticsEvent
    from app.models.user import User

    await create_test_user("experiment-metrics@example.com")
    user = await db.scalar(select(User).where(User.email == "experiment-metrics@example.com"))
    props = {
        "experiment_key": "web_home_bento",
        "variant": "b",
        "source": "auto",
    }
    now = __import__("app.core.time", fromlist=["now_utc"]).now_utc()
    db.add_all(
        [
            AnalyticsEvent(
                user_id=user.id,
                name="ddl_complete",
                props=props,
                platform="web-student",
                ts=now - timedelta(minutes=10),
            ),
            AnalyticsEvent(
                user_id=user.id,
                name="web_home_view",
                props=props,
                platform="web-student",
                ts=now - timedelta(minutes=5),
            ),
            AnalyticsEvent(
                user_id=user.id,
                name="ddl_complete",
                props=props,
                platform="web-student",
                ts=now,
            ),
        ]
    )
    await db.commit()

    from app.modules.experiment.service import experiment_stats

    rows = await experiment_stats(db)
    b = next(row for row in rows if row["variant"] == "b")
    assert b["exposed_users"] == 1
    assert b["converted_users"] == 1
    assert b["conversion_rate"] == 1.0


async def test_mobile_three_variants_unknown_choice_and_isolation(client, db):
    """移动端支持 b_marker；非法值 422，且与 Web 分组互不影响。"""
    from sqlalchemy import select

    from app.models.experiment import ExperimentAssignment
    from app.models.user import User

    await create_test_user("experiment-mobile@example.com")
    headers = auth_headers(await login(client, "experiment-mobile@example.com"))

    initial = await client.get("/api/v1/experiments/mobile-home", headers=headers)
    assert initial.status_code == 200, initial.text
    assert initial.json() == {
        "key": "mobile_home_bento",
        "enabled": False,
        "variant": "a",
        "source": "default",
        "manual_override": False,
    }

    chosen = await client.put(
        "/api/v1/experiments/mobile-home/choice",
        headers=headers,
        json={"variant": "b_marker"},
    )
    assert chosen.status_code == 200, chosen.text
    assert chosen.json()["variant"] == "b_marker"
    assert chosen.json()["source"] == "manual"

    invalid = await client.put(
        "/api/v1/experiments/mobile-home/choice",
        headers=headers,
        json={"variant": "c"},
    )
    assert invalid.status_code == 422
    assert invalid.json()["error"]["code"] == "EXPERIMENT_VARIANT_INVALID"

    web_invalid = await client.put(
        "/api/v1/experiments/web-home/choice",
        headers=headers,
        json={"variant": "b_marker"},
    )
    assert web_invalid.status_code == 422

    # 实验关闭时自动流量回退 A，但手动 b_marker 始终保留。
    again = await client.get("/api/v1/experiments/mobile-home", headers=headers)
    assert again.json()["variant"] == "b_marker"
    assert again.json()["manual_override"] is True
    web = await client.get("/api/v1/experiments/web-home", headers=headers)
    assert web.json()["variant"] == "a"
    assert web.json()["source"] == "default"

    user = await db.scalar(select(User).where(User.email == "experiment-mobile@example.com"))
    assignments = list(
        await db.scalars(
            select(ExperimentAssignment).where(ExperimentAssignment.user_id == user.id)
        )
    )
    assert [(item.experiment_key, item.variant) for item in assignments] == [
        ("mobile_home_bento", "b_marker")
    ]


async def test_mobile_auto_assignment_stable_and_admin_stats_dynamic(client, db):
    """移动端流量 100 后稳定分组；管理端按三组返回且实验间数据隔离。"""
    from sqlalchemy import select

    from app.models.user import User
    from app.modules.experiment import service

    await create_test_user("experiment-mobile-auto@example.com")
    await create_test_user("experiment-mobile-admin@example.com", role="admin")
    user = await db.scalar(select(User).where(User.email == "experiment-mobile-auto@example.com"))
    user_id = user.id
    experiment = await service.ensure_experiment(db, service.MOBILE_HOME_EXPERIMENT_KEY)
    experiment.enabled = True
    experiment.traffic_percent = 100
    await db.commit()

    config = await service.resolve_config(db, user_id, service.MOBILE_HOME_EXPERIMENT_KEY)
    assert config[1] in {"a", "b", "b_marker"}
    assert config[2] == "auto"
    repeated = await service.resolve_config(db, user_id, service.MOBILE_HOME_EXPERIMENT_KEY)
    assert repeated[1] == config[1]
    assert repeated[2] == "auto"

    # 同账号 Web 实验仍有独立 assignment，不会复用移动端变体。
    web = await service.resolve_config(db, user_id, service.WEB_HOME_EXPERIMENT_KEY)
    assert web[1] in {"a", "b"}
    assert web[1] != "b_marker"

    admin_headers = auth_headers(await login(client, "experiment-mobile-admin@example.com"))
    listing = await client.get("/api/admin/experiments", headers=admin_headers)
    assert listing.status_code == 200
    definitions = {item["key"]: item for item in listing.json()}
    assert definitions["mobile_home_bento"]["variants"] == ["a", "b", "b_marker"]

    unknown = await client.get("/api/admin/experiments/not_registered/stats", headers=admin_headers)
    assert unknown.status_code == 404

    stats = await client.get(
        "/api/admin/experiments/mobile_home_bento/stats?days=7", headers=admin_headers
    )
    assert stats.status_code == 200, stats.text
    assert [row["variant"] for row in stats.json()["totals"]] == ["a", "b", "b_marker"]
    assigned = {row["variant"]: row["assigned_users"] for row in stats.json()["totals"]}
    assert assigned[config[1]] == 1
    assert sum(assigned.values()) == 1

    # 关闭实验只影响自动解析，已有自动 assignment 在重新开启后仍保持稳定。
    experiment = await service.ensure_experiment(db, service.MOBILE_HOME_EXPERIMENT_KEY)
    experiment.enabled = False
    await db.commit()
    fallback = await service.resolve_config(db, user_id, service.MOBILE_HOME_EXPERIMENT_KEY)
    assert fallback[1] == "a"
    assert fallback[2] == "default"
    experiment = await service.ensure_experiment(db, service.MOBILE_HOME_EXPERIMENT_KEY)
    experiment.enabled = True
    await db.commit()
    restored = await service.resolve_config(db, user_id, service.MOBILE_HOME_EXPERIMENT_KEY)
    assert restored[1] == config[1]
    assert restored[2] == "auto"


async def test_mobile_stats_only_count_matching_experiment(client, db):
    """home_view 与转化必须匹配移动端 key/variant，Web 曝光不混入。"""
    from sqlalchemy import select

    from app.models.analytics import AnalyticsEvent
    from app.models.user import User
    from app.modules.experiment import service

    await create_test_user("experiment-mobile-metrics@example.com")
    user = await db.scalar(
        select(User).where(User.email == "experiment-mobile-metrics@example.com")
    )
    now = __import__("app.core.time", fromlist=["now_utc"]).now_utc()
    mobile_props = {
        "experiment_key": "mobile_home_bento",
        "variant": "b_marker",
        "source": "auto",
    }
    web_props = {**mobile_props, "experiment_key": "web_home_bento", "variant": "b"}
    db.add_all(
        [
            AnalyticsEvent(
                user_id=user.id,
                name="home_view",
                props=mobile_props,
                platform="android",
                ts=now - timedelta(minutes=5),
            ),
            AnalyticsEvent(
                user_id=user.id,
                name="ddl_complete",
                props=mobile_props,
                platform="android",
                ts=now,
            ),
            AnalyticsEvent(
                user_id=user.id,
                name="web_home_view",
                props=web_props,
                platform="web-student",
                ts=now - timedelta(minutes=4),
            ),
        ]
    )
    await db.commit()

    rows = await service.experiment_stats(db, 7, service.MOBILE_HOME_EXPERIMENT_KEY)
    assert [row["variant"] for row in rows] == ["a", "b", "b_marker"]
    marker = next(row for row in rows if row["variant"] == "b_marker")
    assert marker["exposed_users"] == 1
    assert marker["converted_users"] == 1
    assert marker["conversion_rate"] == 1.0
    assert all(row["converted_users"] == 0 for row in rows if row["variant"] != "b_marker")


async def test_concurrent_first_assignment_unique_conflict_not_500(client, monkeypatch):
    """两个独立会话同时首建分组时，唯一键冲突后回滚重查并返回同一分组。"""
    from sqlalchemy import select
    from sqlalchemy.ext.asyncio import AsyncSession

    from app.models.experiment import Experiment, ExperimentAssignment
    from app.models.user import User
    from app.modules.experiment import service

    await create_test_user("experiment-concurrent@example.com")
    async with TestSessionFactory() as setup:
        user = await setup.scalar(
            select(User).where(User.email == "experiment-concurrent@example.com")
        )
        experiment = await setup.scalar(
            select(Experiment).where(Experiment.key == service.MOBILE_HOME_EXPERIMENT_KEY)
        )
        if experiment is None:
            experiment = await service.ensure_experiment(setup, service.MOBILE_HOME_EXPERIMENT_KEY)
        experiment.enabled = True
        experiment.traffic_percent = 100
        await setup.commit()
        user_id = user.id

    original_commit = AsyncSession.commit
    barrier = asyncio.Barrier(2)

    async def synchronized_commit(session):
        # 两个 assignment 都已 INSERT 后再一起提交，确保触发一次唯一键竞争。
        if any(isinstance(item, ExperimentAssignment) for item in session.new):
            await barrier.wait()
        await original_commit(session)

    monkeypatch.setattr(AsyncSession, "commit", synchronized_commit)
    results = await asyncio.gather(
        _resolve_in_new_session(user_id),
        _resolve_in_new_session(user_id),
    )
    assert len({item[1] for item in results}) == 1
    assert all(item[2] == "auto" for item in results)


async def _resolve_in_new_session(user_id):
    """并发测试辅助：每个请求使用独立会话，避免共享事务。"""
    from app.modules.experiment import service

    async with TestSessionFactory() as session:
        return await service.resolve_config(session, user_id, service.MOBILE_HOME_EXPERIMENT_KEY)
