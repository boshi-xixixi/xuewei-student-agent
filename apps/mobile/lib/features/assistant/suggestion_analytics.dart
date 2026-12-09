/// 首页建议的匿名关联键与曝光去重。
library;

import 'dart:convert';
import 'dart:math';

/// 对资源 ID 做不可逆的短摘要，仅用于串联同一建议的转化事件。
///
/// 这里不追求密码学安全，只是避免把业务记录 ID 直接写入分析事件；
/// 不传输标题、正文、成绩或任何用户内容。
String analyticsTargetKey(String kind, String? id) {
  if (id == null || id.isEmpty) return kind;
  final bytes = utf8.encode('xuewei-home-v1:$kind:$id');
  var hash = 0x811c9dc5;
  for (final byte in bytes) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final random = Random(hash);
  final value = List<int>.generate(
    8,
    (_) => random.nextInt(256),
  ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '$kind:$value';
}

/// 一次首页建议曝光的稳定标识；同一页面生命周期内只上报一次。
class SuggestionExposureTracker {
  SuggestionExposureTracker({Iterable<String> reported = const <String>[]})
    : _reported = reported.toSet();

  final Set<String> _reported;

  /// 生成包含日期和实验组的去重键；日期为空时仅按分组去重。
  static String keyFor(String targetKey, String group, {String day = ''}) =>
      '$day:$group:$targetKey';

  /// 合并本机已上报记录，避免首页重建后重复计数。
  void seed(Iterable<String> reported) => _reported.addAll(reported);

  /// 是否应上报本次曝光；同一天、同一建议和分组不重复记录。
  bool shouldReport(String targetKey, String group, {String day = ''}) {
    final key = keyFor(targetKey, group, day: day);
    if (_reported.contains(key)) return false;
    _reported.add(key);
    return true;
  }

  /// 数据刷新后允许新的一天或新的建议重新曝光。
  void reset() => _reported.clear();
}
