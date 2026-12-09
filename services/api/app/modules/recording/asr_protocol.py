"""火山大模型流式 ASR 二进制协议编解码。

参考官方协议：4 字节头 + 4 字节 payload 长度（大端）+ payload。
音频请求使用 gzip 压缩，识别结果按 JSON 解析。
"""

import gzip
import json
import struct
from dataclasses import dataclass

PROTOCOL_VERSION = 0b0001
FULL_CLIENT_REQUEST = 0b0001
AUDIO_ONLY_REQUEST = 0b0010
FULL_SERVER_RESPONSE = 0b1001
SERVER_ERROR_RESPONSE = 0b1111
POS_SEQUENCE = 0b0001
NEG_WITH_SEQUENCE = 0b0011
NO_SERIALIZATION = 0b0000
JSON_SERIALIZATION = 0b0001
GZIP_COMPRESSION = 0b0001


def _header(message_type: int, flags: int, serialization: int = JSON_SERIALIZATION) -> bytes:
    """构造 4 字节协议头，保留字节固定为 0。"""
    return bytes(
        [
            (PROTOCOL_VERSION << 4) | 1,
            (message_type << 4) | flags,
            (serialization << 4) | GZIP_COMPRESSION,
            0,
        ]
    )


def build_full_request(
    user_id: str,
    *,
    format: str = "pcm",
    sample_rate: int = 16000,
    enable_nonstream: bool = True,
    model_name: str = "bigmodel",
) -> bytes:
    """构造初始化请求；模型名由配置传入，默认保持旧协议兼容。"""
    payload = {
        "user": {"uid": user_id[:64], "platform": "api"},
        "audio": {
            "format": format,
            "codec": "raw",
            "rate": sample_rate,
            "bits": 16,
            "channel": 1,
        },
        "request": {
            "model_name": model_name,
            "enable_punc": True,
            "enable_itn": True,
            "enable_ddc": True,
            "show_utterances": True,
            "result_type": "single",
            "enable_nonstream": enable_nonstream,
            "end_window_size": 800,
        },
    }
    compressed = gzip.compress(json.dumps(payload, ensure_ascii=False).encode("utf-8"))
    # 初始化包序号固定为 1。
    return (
        _header(FULL_CLIENT_REQUEST, POS_SEQUENCE)
        + struct.pack(">i", 1)
        + struct.pack(">I", len(compressed))
        + compressed
    )


def build_audio_request(chunk: bytes, sequence: int, is_last: bool = False) -> bytes:
    """构造音频包；最后一包使用负序号通知服务端结束。"""
    compressed = gzip.compress(chunk)
    flags = NEG_WITH_SEQUENCE if is_last else POS_SEQUENCE
    seq = -sequence if is_last else sequence
    return (
        _header(AUDIO_ONLY_REQUEST, flags, NO_SERIALIZATION)
        + struct.pack(">i", seq)
        + struct.pack(">I", len(compressed))
        + compressed
    )


@dataclass
class AsrServerMessage:
    """解析后的服务端消息。"""

    code: int | None
    event: int | None
    payload: dict
    is_error: bool = False


def parse_server_message(data: bytes) -> AsrServerMessage:
    """解析服务端二进制帧并解压 JSON；错误帧也尽量提取可读信息。"""
    if len(data) < 8:
        return AsrServerMessage(None, None, {}, True)
    message_type = data[1] >> 4
    flags = data[1] & 0x0F
    compression = data[2] & 0x0F
    offset = 4
    sequence = None
    if flags in {POS_SEQUENCE, NEG_WITH_SEQUENCE}:
        if len(data) < 12:
            return AsrServerMessage(None, None, {}, True)
        sequence = struct.unpack(">i", data[offset : offset + 4])[0]
        offset += 4
    payload_size = struct.unpack(">I", data[offset : offset + 4])[0]
    offset += 4
    payload_bytes = data[offset : offset + payload_size]
    if compression == GZIP_COMPRESSION and payload_bytes:
        try:
            payload_bytes = gzip.decompress(payload_bytes)
        except OSError:
            return AsrServerMessage(None, None, {}, True)
    try:
        payload = json.loads(payload_bytes.decode("utf-8")) if payload_bytes else {}
    except (UnicodeDecodeError, json.JSONDecodeError):
        payload = {}
    code = payload.get("code") if isinstance(payload, dict) else None
    if message_type == SERVER_ERROR_RESPONSE:
        return AsrServerMessage(code, sequence, payload, True)
    return AsrServerMessage(code, sequence, payload, False)


def extract_utterances(payload: dict) -> list[dict]:
    """从 ASR 响应中提取分句，统一为 text/start_ms/end_ms/definite。"""
    result = payload.get("result") if isinstance(payload, dict) else None
    if not isinstance(result, dict):
        return []
    raw_utterances = result.get("utterances")
    if not isinstance(raw_utterances, list):
        text = result.get("text")
        return [{"text": text, "start_ms": 0, "end_ms": 0, "definite": True}] if text else []
    utterances = []
    for item in raw_utterances:
        if not isinstance(item, dict) or not item.get("text"):
            continue
        utterances.append(
            {
                "text": str(item["text"]),
                "start_ms": int(item.get("start_time") or 0),
                "end_ms": int(item.get("end_time") or 0),
                "definite": bool(item.get("definite", False)),
            }
        )
    return utterances
