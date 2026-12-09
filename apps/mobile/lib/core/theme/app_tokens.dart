/// 学委 · 尺寸、圆角、动效令牌
///
/// 所有数值集中在这里，业务代码只引用令牌，不写死数字。
library;

import 'package:material_ui/material_ui.dart';

/// 间距（4 的倍数）
abstract final class Gap {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 48;

  /// 页面左右安全边距
  static const double page = 16;

  /// 底部导航留白（避免内容被导航栏遮挡）
  static const double bottomNav = 96;
}

/// 圆角体系
abstract final class Radii {
  /// 标签、徽标
  static const double tag = 6;

  /// 输入框、小按钮
  static const double control = 10;

  /// 按钮
  static const double button = 12;

  /// 卡片
  static const double card = 16;

  /// 大卡片、弹窗
  static const double sheet = 24;

  /// 胶囊（全圆角）
  static const double pill = 999;

  static const BorderRadius tagBr = BorderRadius.all(Radius.circular(tag));
  static const BorderRadius controlBr = BorderRadius.all(
    Radius.circular(control),
  );
  static const BorderRadius buttonBr = BorderRadius.all(
    Radius.circular(button),
  );
  static const BorderRadius cardBr = BorderRadius.all(Radius.circular(card));
  static const BorderRadius sheetBr = BorderRadius.all(Radius.circular(sheet));
  static const BorderRadius pillBr = BorderRadius.all(Radius.circular(pill));
}

/// 动效时长
abstract final class Motion {
  /// 按压反馈
  static const Duration instant = Duration(milliseconds: 90);

  /// 悬停、颜色
  static const Duration fast = Duration(milliseconds: 160);

  /// 状态变化、字幕和短距离进场
  static const Duration base = Duration(milliseconds: 220);

  /// 荧光笔、图表生长等少量强调效果
  static const Duration slow = Duration(milliseconds: 360);

  /// 页面与较大内容区进场，避免让首屏等待太久
  static const Duration page = Duration(milliseconds: 280);

  /// 列表错峰间隔；最多播放前几项，避免长列表依次等待
  static const Duration stagger = Duration(milliseconds: 36);

  /// 慢速循环（呼吸、波形）
  static const Duration breathe = Duration(milliseconds: 1600);
  static const Duration wave = Duration(milliseconds: 1100);
  static const Duration shimmer = Duration(milliseconds: 1400);
}

/// 动效曲线
abstract final class Curves2 {
  /// 进场、展开：快进慢收
  static const Curve out = Cubic(0.2, 0, 0, 1);

  /// 状态切换
  static const Curve inOut = Cubic(0.4, 0, 0.2, 1);

  /// 退场
  static const Curve sharp = Cubic(0.4, 0, 1, 1);
}

/// 弹簧描述。用于弹性反馈（指示器、勾选、开关、按压回弹）。
abstract final class Springs {
  /// 轻弹：指示器、勾选
  static const SpringDescription snappy = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 24,
  );

  /// 柔和：卡片进场、浮层
  static const SpringDescription gentle = SpringDescription(
    mass: 1,
    stiffness: 220,
    damping: 22,
  );

  /// 弹跳：完成态、强调
  static const SpringDescription bouncy = SpringDescription(
    mass: 1,
    stiffness: 300,
    damping: 14,
  );
}

/// 阴影体系
///
/// 现代化重做后的核心：用「多层极淡阴影」表达层次，替代旧的单层投影。
/// 阴影颜色取自墨色而非纯黑，避免脏感。
abstract final class Shadows {
  /// 卡片静置：几乎不可见，只为了让白卡在纸白底上「浮」起来
  static List<BoxShadow> card(Color ink) => [
    BoxShadow(
      color: ink.withValues(alpha: 0.018),
      blurRadius: 1,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: ink.withValues(alpha: 0.024),
      blurRadius: 8,
      offset: const Offset(0, 2),
    ),
  ];

  /// 深色背景上不用黑色投影，改用微弱高光勾出层级。
  static List<BoxShadow> cardFor(Brightness brightness, Color ink) =>
      brightness == Brightness.dark
      ? const <BoxShadow>[
          BoxShadow(
            color: Color(0x24000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ]
      : card(ink);

  /// 卡片悬停 / 按下态
  static List<BoxShadow> cardHover(Color ink) => [
    BoxShadow(
      color: ink.withValues(alpha: 0.05),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: ink.withValues(alpha: 0.10),
      blurRadius: 24,
      offset: const Offset(0, 10),
    ),
  ];

  /// 浮层：底部导航、弹窗、悬浮按钮
  static List<BoxShadow> floating(Color ink) => [
    BoxShadow(
      color: ink.withValues(alpha: 0.06),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: ink.withValues(alpha: 0.12),
      blurRadius: 32,
      offset: const Offset(0, 12),
    ),
  ];

  /// 主按钮：带品牌色的柔和投影，让主操作「可按」
  static List<BoxShadow> primary(Color blue) => [
    BoxShadow(
      color: blue.withValues(alpha: 0.28),
      blurRadius: 18,
      offset: const Offset(0, 8),
    ),
  ];
}
