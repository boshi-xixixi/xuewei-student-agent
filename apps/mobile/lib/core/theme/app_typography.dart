/// 学委 · 字体与文字样式
///
/// 字体栈走系统字体（不引 Google Fonts，国内零外链）：
/// iOS/macOS → PingFang SC；Android → HarmonyOS Sans / Noto Sans CJK。
/// 会跳动的数字一律等宽（tabular），避免滚动时字宽抖动。
library;

import 'package:material_ui/material_ui.dart';

/// 系统字体栈
const List<String> kFontFallback = <String>[
  'PingFang SC',
  'HarmonyOS Sans SC',
  'Noto Sans CJK SC',
  'Source Han Sans SC',
  'Microsoft YaHei',
  'Heiti SC',
  'sans-serif',
];

/// 文字样式集合
abstract final class AppText {
  /// 页面大标题
  static const TextStyle display = TextStyle(
    fontSize: 28,
    height: 1.18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
  );

  /// 页面标题
  static const TextStyle title = TextStyle(
    fontSize: 23,
    height: 1.22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.35,
  );

  /// 区块标题
  static const TextStyle headline = TextStyle(
    fontSize: 19,
    height: 1.28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );

  /// 卡片标题
  static const TextStyle cardTitle = TextStyle(
    fontSize: 15.5,
    height: 1.35,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
  );

  /// 正文
  static const TextStyle body = TextStyle(
    fontSize: 14.5,
    height: 1.55,
    fontWeight: FontWeight.w400,
  );

  /// 正文强调
  static const TextStyle bodyStrong = TextStyle(
    fontSize: 14.5,
    height: 1.45,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
  );

  /// 次要正文
  static const TextStyle bodySm = TextStyle(
    fontSize: 13.5,
    height: 1.5,
    fontWeight: FontWeight.w400,
  );

  /// 辅助说明
  static const TextStyle caption = TextStyle(
    fontSize: 12,
    height: 1.4,
    fontWeight: FontWeight.w400,
  );

  /// 标签
  static const TextStyle label = TextStyle(
    fontSize: 10.5,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.15,
  );

  /// 时间戳 / 等宽数字
  static const TextStyle mono = TextStyle(
    fontSize: 11.5,
    height: 1.3,
    fontWeight: FontWeight.w500,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
  );

  /// 指标大数字
  static const TextStyle metric = TextStyle(
    fontSize: 30,
    height: 1.08,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
  );

  /// 录音计时器
  static const TextStyle timer = TextStyle(
    fontSize: 50,
    height: 1,
    fontWeight: FontWeight.w300,
    letterSpacing: -1.8,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
  );
}
