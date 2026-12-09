"""个人提醒规则覆盖的回归测试。"""

from app.models.notification import Rule
from app.modules.notification.service import list_rules, update_rule
from app.schemas.notification import RuleUpdate
from tests.conftest import create_test_user


async def test_list_rules_returns_only_effective_personal_override(db):
    """修改全局规则后，列表只返回个人覆盖，不能同时显示两个相同开关。"""
    user = await create_test_user()
    global_rule = Rule(
        user_id=None,
        name="DDL 前 1 小时",
        trigger_type="ddl_1h",
        condition={"hours_before": 1},
        action="show_ddl",
        channel="push",
        priority=95,
        cooldown_min=60,
        enabled=True,
    )
    db.add(global_rule)
    await db.commit()
    await db.refresh(global_rule)

    updated = await update_rule(
        db, user.id, global_rule.id, RuleUpdate(enabled=False, channel="inapp")
    )
    assert updated.id != global_rule.id
    assert updated.user_id == user.id

    rules = await list_rules(db, user.id)
    matching = [rule for rule in rules if rule.trigger_type == "ddl_1h"]
    assert len(matching) == 1
    assert matching[0].id == updated.id
    assert matching[0].enabled is False
    assert matching[0].channel == "inapp"

    # 再次修改应更新同一条个人覆盖，而不是继续复制。
    again = await update_rule(db, user.id, global_rule.id, RuleUpdate(enabled=True))
    assert again.id == updated.id
    rules_after = await list_rules(db, user.id)
    assert len([rule for rule in rules_after if rule.trigger_type == "ddl_1h"]) == 1
