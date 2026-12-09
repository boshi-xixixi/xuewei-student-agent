/// 实时 ASR WebSocket 客户端。
///
/// JWT 只通过建立连接后的第一条 auth 消息发送，不放进 URL。
library;

import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/config.dart';

/// 一条实时转写结果
class AsrTranscript {
  const AsrTranscript({required this.text, required this.definite});

  final String text;
  final bool definite;
}

/// 转写连接状态
enum AsrConnectionState { connecting, ready, listening, stopped, error }

/// 管理录音会话的 PCM 上行与字幕下行
class RealtimeAsrClient {
  RealtimeAsrClient();

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  final StreamController<AsrTranscript> _transcripts =
      StreamController<AsrTranscript>.broadcast();
  final StreamController<String> _errors = StreamController<String>.broadcast();
  bool _ready = false;

  Stream<AsrTranscript> get transcripts => _transcripts.stream;
  Stream<String> get errors => _errors.stream;
  bool get isReady => _ready;

  /// 连接后端录音 WebSocket 并完成鉴权。
  Future<void> connect({
    required String recordingId,
    required String accessToken,
  }) async {
    final base = AppConfig.apiBaseUrl.replaceFirst(RegExp(r'/?$'), '');
    final wsBase = base
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    final uri = Uri.parse('$wsBase/ws/recordings/$recordingId');
    final channel = WebSocketChannel.connect(uri);
    _channel = channel;
    await channel.ready;
    channel.sink.add(
      jsonEncode(<String, dynamic>{'type': 'auth', 'token': accessToken}),
    );

    final ready = Completer<void>();
    _subscription = channel.stream.listen(
      (dynamic raw) {
        if (raw is! String) return;
        final message = jsonDecode(raw);
        if (message is! Map) return;
        final type = message['type'];
        if (type == 'ready' && !ready.isCompleted) {
          _ready = true;
          ready.complete();
        } else if (type == 'transcript') {
          final segments = message['segments'];
          if (segments is List) {
            for (final item in segments) {
              if (item is Map && item['text'] is String) {
                _transcripts.add(
                  AsrTranscript(
                    text: item['text'] as String,
                    definite: item['definite'] == true,
                  ),
                );
              }
            }
          }
        } else if (type == 'error') {
          final text = message['message'] as String? ?? '语音识别连接失败';
          _errors.add(text);
          if (!ready.isCompleted) {
            ready.completeError(StateError(text));
          }
        }
      },
      onError: (Object error) {
        if (!ready.isCompleted) ready.completeError(error);
        _errors.add('语音识别连接中断');
      },
      onDone: () {
        _ready = false;
        if (!ready.isCompleted) {
          ready.completeError(StateError('语音识别连接已关闭'));
        }
      },
      cancelOnError: true,
    );
    return ready.future.timeout(const Duration(seconds: 20));
  }

  /// 发送 16kHz、16bit、单声道 PCM 二进制帧。
  void sendPcm(List<int> bytes) {
    if (_ready) _channel?.sink.add(bytes);
  }

  /// 通知后端结束识别。
  Future<void> stop() async {
    if (_ready) {
      _channel?.sink.add(jsonEncode(<String, String>{'type': 'stop'}));
    }
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }

  /// 关闭连接和事件流。
  Future<void> close() async {
    _ready = false;
    await _subscription?.cancel();
    await _channel?.sink.close();
    await _transcripts.close();
    await _errors.close();
  }
}
