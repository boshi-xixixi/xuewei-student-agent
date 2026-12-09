"""可配置、确定性的百分制成绩与绩点计算。

默认规则只是通用方案，不代表任何具体学校的官方绩点政策。环境变量
``XUEWEI_GPA_RULES_JSON`` 可在不改代码、不修改 Settings 的情况下覆盖规则。

支持两种 JSON 形态：

1. 直接规则：
   {"scale": 4.0, "name": "自定义 4.0", "version": "school-2026-v1",
    "pass_score": 60, "bands": [{"min_score": 0, "gpa": 0}, ...]}
2. 按满分映射：
   {"4.0": {...}, "5.0": {...}}

也支持 {"rules": {"4.0": {...}, "5.0": {...}}}。只覆盖提供的 scale，
未提供的 scale 继续使用内置默认值。bands 按 min_score 升序解释，取
“分数不超过成绩的最高下限”对应绩点；为避免配置歧义，分数段必须覆盖 0 分，
且分数越高绩点不得下降。

汇总口径（固定且可测试）：数据库中的每一条 CourseGrade 都独立计入，
包括同一课程的重修、补考记录；不去重、不自动取最高分、不替换旧成绩。
0 学分记录计入记录数和通过记录数，但不进入学分加权分母。
"""

import copy
import json
import os
from collections.abc import Sequence
from decimal import ROUND_HALF_UP, Decimal
from typing import Any

from app.core.errors import AppError

GPA_RULES_ENV = "XUEWEI_GPA_RULES_JSON"
DEFAULT_PASS_SCORE = 60.0
DEFAULT_RULE_WARNING = "通用默认，待学校确认：该分段不是某校官方绩点公式。"
CUSTOM_RULE_WARNING = "当前绩点由环境变量配置，仍需学校确认后作为正式口径。"
RECORD_POLICY_DESCRIPTION = (
    "所有成绩记录均计入汇总，包括同一课程的重修记录，不去重、不自动取最高分。"
)

# 分数段采用“包含下限”：例如 90 分命中 90 档，89.99 分命中 85 档。
DEFAULT_GPA_RULES: dict[str, dict[str, Any]] = {
    "4.0": {
        "scale": 4.0,
        "name": "通用百分制 4.0 分段",
        "version": "generic-4.0-v1",
        "pass_score": 60.0,
        "warning": DEFAULT_RULE_WARNING,
        "bands": [
            {"min_score": 0, "gpa": 0.0},
            {"min_score": 60, "gpa": 1.0},
            {"min_score": 64, "gpa": 1.5},
            {"min_score": 68, "gpa": 2.0},
            {"min_score": 72, "gpa": 2.3},
            {"min_score": 75, "gpa": 2.7},
            {"min_score": 78, "gpa": 3.0},
            {"min_score": 82, "gpa": 3.3},
            {"min_score": 85, "gpa": 3.7},
            {"min_score": 90, "gpa": 4.0},
        ],
    },
    "5.0": {
        "scale": 5.0,
        "name": "通用百分制 5.0 分段",
        "version": "generic-5.0-v1",
        "pass_score": 60.0,
        "warning": DEFAULT_RULE_WARNING,
        "bands": [
            {"min_score": 0, "gpa": 0.0},
            {"min_score": 60, "gpa": 1.0},
            {"min_score": 65, "gpa": 2.0},
            {"min_score": 70, "gpa": 2.5},
            {"min_score": 75, "gpa": 3.0},
            {"min_score": 80, "gpa": 3.5},
            {"min_score": 85, "gpa": 4.0},
            {"min_score": 90, "gpa": 4.5},
            {"min_score": 95, "gpa": 5.0},
        ],
    },
}

_CENT = Decimal("0.01")


def _decimal(value: Any, field_name: str) -> Decimal:
    """把配置中的数字安全转换为 Decimal，并拒绝布尔值和非数字。"""
    if isinstance(value, bool):
        raise ValueError(f"{field_name} 必须是数字")
    try:
        result = Decimal(str(value))
    except Exception as exc:
        raise ValueError(f"{field_name} 必须是数字") from exc
    if not result.is_finite():
        raise ValueError(f"{field_name} 必须是有限数字")
    return result


def _validate_rule(raw_rule: Any, expected_scale: float | None = None) -> dict[str, Any]:
    """校验并规范化单条绩点规则，防止非法环境变量导致静默错算。"""
    if not isinstance(raw_rule, dict):
        raise ValueError("绩点规则必须是 JSON 对象")
    scale = float(_decimal(raw_rule.get("scale", expected_scale), "scale"))
    if scale not in {4.0, 5.0}:
        raise ValueError("scale 仅支持 4.0 或 5.0")
    if expected_scale is not None and scale != expected_scale:
        raise ValueError("规则 scale 与映射键不一致")

    name = raw_rule.get("name", f"自定义 {scale:g} 分制")
    version = raw_rule.get("version", "custom-v1")
    warning = raw_rule.get("warning", CUSTOM_RULE_WARNING)
    if not isinstance(name, str) or not name.strip():
        raise ValueError("name 必须是非空字符串")
    if not isinstance(version, str) or not version.strip():
        raise ValueError("version 必须是非空字符串")
    if not isinstance(warning, str) or not warning.strip():
        raise ValueError("warning 必须是非空字符串")

    pass_score = float(_decimal(raw_rule.get("pass_score", DEFAULT_PASS_SCORE), "pass_score"))
    if not 0 <= pass_score <= 100:
        raise ValueError("pass_score 必须在 0~100 之间")

    raw_bands = raw_rule.get("bands")
    if not isinstance(raw_bands, list) or not raw_bands:
        raise ValueError("bands 必须是非空数组")
    bands: list[dict[str, float]] = []
    for index, item in enumerate(raw_bands):
        if not isinstance(item, dict):
            raise ValueError(f"bands[{index}] 必须是对象")
        min_score = float(_decimal(item.get("min_score"), f"bands[{index}].min_score"))
        gpa = float(_decimal(item.get("gpa"), f"bands[{index}].gpa"))
        if not 0 <= min_score <= 100:
            raise ValueError(f"bands[{index}].min_score 必须在 0~100 之间")
        if not 0 <= gpa <= scale:
            raise ValueError(f"bands[{index}].gpa 必须在 0~{scale:g} 之间")
        bands.append({"min_score": min_score, "gpa": gpa})

    bands.sort(key=lambda item: item["min_score"])
    if bands[0]["min_score"] != 0:
        raise ValueError("bands 必须包含 min_score=0 的兜底分段")
    for index in range(1, len(bands)):
        previous = bands[index - 1]
        current = bands[index]
        if current["min_score"] == previous["min_score"]:
            raise ValueError("bands 中不能有重复 min_score")
        if current["gpa"] < previous["gpa"]:
            raise ValueError("分数越高，gpa 不得下降")

    return {
        "scale": scale,
        "name": name.strip(),
        "version": version.strip(),
        "warning": warning.strip(),
        "pass_score": pass_score,
        "bands": bands,
    }


def load_gpa_rules() -> dict[str, dict[str, Any]]:
    """读取内置规则与环境变量覆盖；配置错误时返回明确的 500 业务异常。"""
    rules = copy.deepcopy(DEFAULT_GPA_RULES)
    raw_env = os.getenv(GPA_RULES_ENV, "").strip()
    if not raw_env:
        return rules
    try:
        payload = json.loads(raw_env)
        if not isinstance(payload, dict):
            raise ValueError("顶层 JSON 必须是对象")

        # 直接规则必须带 scale；否则按 scale -> rule 的映射解析。
        if "bands" in payload:
            custom_rules = {str(payload.get("scale", "")): payload}
        else:
            custom_rules = payload.get("rules", payload)
            if not isinstance(custom_rules, dict):
                raise ValueError("rules 必须是按 4.0/5.0 索引的对象")

        for key, raw_rule in custom_rules.items():
            try:
                expected_scale = float(key)
            except (TypeError, ValueError) as exc:
                raise ValueError(f"无效的绩点 scale 键：{key}") from exc
            scale_key = f"{expected_scale:.1f}"
            if scale_key not in rules:
                raise ValueError(f"不支持的 scale：{scale_key}")
            rules[scale_key] = _validate_rule(raw_rule, expected_scale)
    except (json.JSONDecodeError, ValueError, TypeError) as exc:
        raise AppError(
            "GPA_RULES_INVALID",
            "绩点规则配置无效，请检查 XUEWEI_GPA_RULES_JSON",
            500,
            details={"reason": str(exc)},
        ) from exc
    return rules


def get_gpa_rule(scale: float = 4.0) -> dict[str, Any]:
    """获取指定满分的当前规则；每次汇总读取，便于运维调整后实时生效。"""
    scale_key = f"{float(scale):.1f}"
    rule = load_gpa_rules().get(scale_key)
    if rule is None:
        raise AppError("GPA_SCALE_UNSUPPORTED", "仅支持 4.0 或 5.0 分制", 400)
    return rule


def is_score_passed(score: Decimal | float, pass_score: float = DEFAULT_PASS_SCORE) -> bool:
    """按当前默认规则判断分数是否通过；用户显式传入的通过状态优先。"""
    return _decimal(score, "score") >= _decimal(pass_score, "pass_score")


def grade_point_for_score(score: Decimal | float, rule: dict[str, Any]) -> Decimal:
    """按“最高已达下限”计算单条成绩绩点，返回 Decimal 避免浮点误差。"""
    numeric_score = _decimal(score, "score")
    matched_gpa = Decimal("0")
    for band in rule["bands"]:
        if numeric_score >= _decimal(band["min_score"], "min_score"):
            matched_gpa = _decimal(band["gpa"], "gpa")
        else:
            break
    return matched_gpa


def _round2(value: Decimal) -> Decimal:
    """统一保留两位小数，采用四舍五入，保证接口与测试口径一致。"""
    return value.quantize(_CENT, rounding=ROUND_HALF_UP)


def calculate_summary(
    grades: Sequence[Any],
    rule: dict[str, Any],
    semester_id=None,
) -> dict[str, Any]:
    """计算一组成绩的学分、加权均分、通过情况与平均绩点。

    所有记录均参与计算；只有 is_passed=True 的记录计入已修学分。总学分为 0
    时，加权均分和绩点返回 0，避免除零；记录数和通过率仍正常返回。
    """
    attempted_credits = Decimal("0")
    earned_credits = Decimal("0")
    weighted_score = Decimal("0")
    weighted_gpa = Decimal("0")
    passed_records = 0
    course_ids = set()

    for grade in grades:
        score = _decimal(grade.score, "score")
        credits = _decimal(grade.credits, "credits")
        attempted_credits += credits
        weighted_score += score * credits
        weighted_gpa += grade_point_for_score(score, rule) * credits
        if grade.is_passed:
            passed_records += 1
            earned_credits += credits
        course_ids.add(grade.course_id)

    record_count = len(grades)
    failed_records = record_count - passed_records
    if attempted_credits > 0:
        weighted_average = _round2(weighted_score / attempted_credits)
        gpa = _round2(weighted_gpa / attempted_credits)
    else:
        weighted_average = Decimal("0.00")
        gpa = Decimal("0.00")

    return {
        "semester_id": semester_id,
        "has_data": record_count > 0,
        "record_count": record_count,
        "course_count": len(course_ids),
        "attempted_credits": float(_round2(attempted_credits)),
        "earned_credits": float(_round2(earned_credits)),
        "passed_records": passed_records,
        "failed_records": failed_records,
        "pass_rate": round(passed_records / record_count, 4) if record_count else None,
        "weighted_average": float(weighted_average),
        "gpa": float(gpa),
        "scale": float(rule["scale"]),
        "rule_name": rule["name"],
        "rule_version": rule["version"],
        "rule_warning": rule["warning"],
        "pass_score": float(rule["pass_score"]),
        "score_bands": [
            {"min_score": band["min_score"], "gpa": band["gpa"]} for band in rule["bands"]
        ],
        "record_policy": "all_records",
        "record_policy_description": RECORD_POLICY_DESCRIPTION,
    }
