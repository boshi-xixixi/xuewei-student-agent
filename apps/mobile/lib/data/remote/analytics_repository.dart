/// 轻量行为埋点：本机持久队列、批量上报与失败重试。
///
/// 只传事件名和受控属性；调用方不得传入正文、标题、令牌或完整资源 ID。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config.dart';
import '../../core/providers.dart';
import '../local/app_preferences.dart';
import 'api_client.dart';

/// 埋点仓库接口，测试可替换为内存实现。
abstract interface class AnalyticsRepository {
  /// 记录一条事件；登录失效或网络失败时保留在本地队列。
  Future<void> track(String name, {Map<String, Object?> props});

  /// 立即尝试发送队列，例如 App 回到前台或完成关键操作后。
  Future<void> flush();
}

/// 使用 SharedPreferences 保存最小事件队列的真实实现。
class HttpAnalyticsRepository implements AnalyticsRepository {
  HttpAnalyticsRepository(this._api, this._prefs);

  final ApiClient _api;
  final SharedPreferences _prefs;
  static const String _queueKey = 'analytics_queue_v1';
  static const int _maxQueue = 200;
  bool _flushing = false;

  /// 首条事件后短暂等待批量发送；连续操作不会不断推迟发送。
  Timer? _flushTimer;

  @override
  Future<void> track(
    String name, {
    Map<String, Object?> props = const {},
  }) async {
    final event = <String, Object?>{
      'name': name,
      'props': props,
      'platform': 'android',
      'app_version': '0.1.0',
      'ts': DateTime.now().toUtc().toIso8601String(),
    };
    final length = await _serializedQueue(() async {
      final raw = _prefs.getStringList(_queueKey) ?? <String>[];
      raw.add(jsonEncode(event));
      if (raw.length > _maxQueue) {
        raw.removeRange(0, raw.length - _maxQueue);
      }
      await _prefs.setStringList(_queueKey, raw);
      return raw.length;
    });
    if (length >= 20) {
      await flush();
    } else {
      _scheduleFlush();
    }
  }

  /// 将队列读写串行化，避免曝光、点击和完成事件并发追加时互相覆盖。
  Future<T> _serializedQueue<T>(Future<T> Function() operation) {
    final result = _queueWrite.then((_) => operation());
    _queueWrite = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// 最近一次队列写操作；始终捕获错误以保证后续事件仍可继续入队。
  Future<void> _queueWrite = Future<void>.value();

  /// 安排一次 5 秒后的批量发送；已有定时器时不重复创建。
  void _scheduleFlush() {
    _flushTimer ??= Timer(const Duration(seconds: 5), () {
      unawaited(flush());
    });
  }

  @override
  Future<void> flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_flushing) {
      await _flushInFlight;
      return;
    }
    // 等待已在进行的入队完成，避免把尚未写入的新事件计入旧批次。
    await _queueWrite;
    final raw = _prefs.getStringList(_queueKey) ?? <String>[];
    if (raw.isEmpty) return;
    _flushing = true;
    final future = _sendBatch(raw);
    _flushInFlight = future;
    try {
      await future;
    } finally {
      _flushing = false;
      _flushInFlight = null;
    }
  }

  /// 发送当前队列的前 100 条，并只在接口成功后移除对应原始事件。
  Future<void> _sendBatch(List<String> raw) async {
    try {
      final validRaw = <String>[];
      final events = <Map<String, dynamic>>[];
      for (final item in raw.take(100)) {
        try {
          final decoded = jsonDecode(item);
          if (decoded is! Map) continue;
          events.add(Map<String, dynamic>.from(decoded));
          validRaw.add(item);
        } on FormatException {
          // 损坏的单条事件直接丢弃，避免永久阻塞后续事件。
        }
      }
      final batchCount = raw.length > 100 ? 100 : raw.length;
      if (events.isEmpty) {
        await _removeSentPrefix(batchCount);
        return;
      }
      await _api.post<Map<String, dynamic>>(
        '/analytics/events',
        data: <String, dynamic>{'events': events},
      );
      await _removeSentPrefix(batchCount);
      final remainingCount =
          _prefs.getStringList(_queueKey)?.length ?? 0;
      if (remainingCount >= 20) _scheduleFlush();
    } on Object {
      // 埋点失败不能影响业务页面；保留队列，等待下次重试。
    }
  }

  /// 从最新队列头部移除已发送的一批，保留网络期间新追加的事件。
  Future<void> _removeSentPrefix(int count) async {
    await _serializedQueue(() async {
      final latest = _prefs.getStringList(_queueKey) ?? <String>[];
      if (latest.isEmpty) return;
      final removeCount = count > latest.length ? latest.length : count;
      final remaining = latest.skip(removeCount).toList();
      if (remaining.isEmpty) {
        await _prefs.remove(_queueKey);
      } else {
        await _prefs.setStringList(_queueKey, remaining);
      }
    });
  }

  /// 正在进行的发送；并发 flush 共用同一请求，避免重复上报。
  Future<void>? _flushInFlight;

  /// Provider 销毁时取消定时器；已持久化事件会在下次启动后继续发送。
  void dispose() {
    _flushTimer?.cancel();
    _flushTimer = null;
  }
}

/// Mock 或未登录环境使用的空实现，不产生网络请求。
class NoopAnalyticsRepository implements AnalyticsRepository {
  const NoopAnalyticsRepository();

  @override
  Future<void> track(
    String name, {
    Map<String, Object?> props = const {},
  }) async {}

  @override
  Future<void> flush() async {}
}

/// 全局埋点 Provider；Mock 模式不发送，真实模式使用同一 API 客户端。
final analyticsRepositoryProvider = Provider<AnalyticsRepository>((ref) {
  if (AppConfig.useMockData) return const NoopAnalyticsRepository();
  final prefs = ref.watch(appPreferencesProvider).raw;
  final repository = HttpAnalyticsRepository(
    ref.watch(apiClientProvider),
    prefs,
  );
  ref.onDispose(repository.dispose);
  return repository;
});
