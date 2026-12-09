"""AI/ASR 协议与失败降级测试，不访问真实外部模型。"""

import gzip
import json
import struct

import pytest

from app.core.errors import AppError
from app.modules.ai.client import parse_json_object
from app.modules.notice.parser import normalize_parsed_result
from app.modules.recording import asr_protocol


def test_parse_json_object_accepts_code_fence():
    """模型返回 Markdown 代码块时仍能解析 JSON。"""
    result = parse_json_object('```json\n{"deadline": null, "task": {"items": []}}\n```')
    assert result["task"]["items"] == []


def test_parse_json_object_rejects_bad_output():
    """非法 JSON 必须抛错，不能返回编造的空待办并冒充成功。"""
    with pytest.raises(AppError) as exc:
        parse_json_object("好的，我认为截止日期是明天")
    assert exc.value.code == "AI_INVALID_JSON"


def test_notice_normalization_keeps_evidence_and_missing_time():
    """缺年份的相对时间只保留原文说法，不自动补全 due_at。"""
    normalized = normalize_parsed_result(
        {
            "task": {
                "items": [
                    {
                        "title": "交作业",
                        "due_text": "下周三 23:59",
                        "due_at": None,
                        "evidence": "下周三 23:59 前交作业",
                    }
                ]
            }
        }
    )
    task = normalized["task"]["items"][0]
    assert task["due_text"] == "下周三 23:59"
    assert task["due_at"] is None
    assert task["evidence"] == "下周三 23:59 前交作业"
    assert normalized["materials"]["mentioned"] is False


def test_asr_full_request_binary_header():
    """初始化帧包含正确版本、消息类型和 gzip JSON。"""
    frame = asr_protocol.build_full_request("user-1")
    assert frame[0] >> 4 == 1
    assert frame[1] >> 4 == asr_protocol.FULL_CLIENT_REQUEST
    payload_size = struct.unpack(">I", frame[8:12])[0]
    payload = json.loads(gzip.decompress(frame[12 : 12 + payload_size]))
    assert payload["audio"]["rate"] == 16000
    assert payload["request"]["show_utterances"] is True


def test_asr_audio_last_frame_negative_sequence():
    """最后一包使用负序号，服务端据此结束识别。"""
    frame = asr_protocol.build_audio_request(b"abc", 7, is_last=True)
    sequence = struct.unpack(">i", frame[4:8])[0]
    assert sequence == -7
    assert frame[1] & 0x0F == asr_protocol.NEG_WITH_SEQUENCE
