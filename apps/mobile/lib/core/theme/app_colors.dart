/// 学委 · 视觉系统（v2 · 现代化重做）
///
/// 保留的品牌资产：钢笔蓝主色、荧光琥珀「主动提醒」母题、圆球学委形象。
/// 重做的部分：圆角体系、层次表达（多层柔和阴影）、渐变、字号阶梯、动效曲线。
library;

import 'package:material_ui/material_ui.dart';

/// 颜色令牌。亮/暗两套，通过 [XueweiColors.of] 取得当前主题。
@immutable
class XueweiColors extends ThemeExtension<XueweiColors> {
  const XueweiColors({
    required this.paper,
    required this.paperElevated,
    required this.paperSunken,
    required this.ink,
    required this.inkSoft,
    required this.pencil,
    required this.pencilFaint,
    required this.blue,
    required this.blueDeep,
    required this.blueWash,
    required this.amber,
    required this.amberDeep,
    required this.amberWash,
    required this.red,
    required this.redWash,
    required this.green,
    required this.greenWash,
    required this.hairline,
    required this.hairlineStrong,
    required this.onBlue,
  });

  /// 页面背景
  final Color paper;

  /// 浮起卡片底色
  final Color paperElevated;

  /// 下沉容器底色（输入框、代码块、次级区块）
  final Color paperSunken;

  /// 主文字
  final Color ink;

  /// 次级主文字（标题下的说明）
  final Color inkSoft;

  /// 辅助文字
  final Color pencil;

  /// 极弱文字 / 占位符
  final Color pencilFaint;

  /// 主操作色 · 钢笔蓝
  final Color blue;

  /// 深钢笔蓝（按下态、渐变末端）
  final Color blueDeep;

  /// 钢笔蓝浅底（选中背景、标签底）
  final Color blueWash;

  /// 荧光琥珀 · 主动提醒专用
  final Color amber;

  /// 深琥珀（荧光笔上的文字强调、渐变末端）
  final Color amberDeep;

  /// 琥珀浅底
  final Color amberWash;

  /// 红笔 · 仅紧急
  final Color red;

  /// 红笔浅底
  final Color redWash;

  /// 成功绿
  final Color green;

  /// 成功绿浅底
  final Color greenWash;

  /// 极细分割线
  final Color hairline;

  /// 强调分割线（输入框描边）
  final Color hairlineStrong;

  /// 主操作色上的文字
  final Color onBlue;

  /// 亮色主题
  static const light = XueweiColors(
    paper: Color(0xFFF7F6F2),
    paperElevated: Color(0xFFFFFFFF),
    paperSunken: Color(0xFFEFEDE7),
    ink: Color(0xFF1C1B19),
    inkSoft: Color(0xFF4A4741),
    pencil: Color(0xFF77726A),
    pencilFaint: Color(0xFFA8A299),
    blue: Color(0xFF2F5BEA),
    blueDeep: Color(0xFF1E40C4),
    blueWash: Color(0xFFE8EEFD),
    amber: Color(0xFFFFE27A),
    amberDeep: Color(0xFFF2C230),
    amberWash: Color(0xFFFFF6D1),
    red: Color(0xFFD4482F),
    redWash: Color(0xFFFBE9E5),
    green: Color(0xFF2F8A4C),
    greenWash: Color(0xFFE5F2E9),
    hairline: Color(0x0F1C1B19),
    hairlineStrong: Color(0x1F1C1B19),
    onBlue: Color(0xFFFFFFFF),
  );

  /// 暗色主题
  static const dark = XueweiColors(
    paper: Color(0xFF151413),
    paperElevated: Color(0xFF1F1E1C),
    paperSunken: Color(0xFF262522),
    ink: Color(0xFFF2EFE8),
    inkSoft: Color(0xFFCFCBC2),
    pencil: Color(0xFF9C968C),
    pencilFaint: Color(0xFF6B665E),
    blue: Color(0xFF6C8BFF),
    blueDeep: Color(0xFF4A6BE8),
    blueWash: Color(0xFF1E2742),
    amber: Color(0xFFFFE27A),
    amberDeep: Color(0xFFF2C230),
    amberWash: Color(0xFF3A3214),
    red: Color(0xFFEB6A52),
    redWash: Color(0xFF3A1F1A),
    green: Color(0xFF4FB36F),
    greenWash: Color(0xFF1B3324),
    hairline: Color(0x1FFFFFFF),
    hairlineStrong: Color(0x33FFFFFF),
    // 深色主题的钢笔蓝偏亮，按钮文字改用深墨色以保证对比度。
    onBlue: Color(0xFF111318),
  );

  /// 取得当前主题下的颜色
  static XueweiColors of(BuildContext context) =>
      Theme.of(context).extension<XueweiColors>() ?? light;

  @override
  XueweiColors copyWith({
    Color? paper,
    Color? paperElevated,
    Color? paperSunken,
    Color? ink,
    Color? inkSoft,
    Color? pencil,
    Color? pencilFaint,
    Color? blue,
    Color? blueDeep,
    Color? blueWash,
    Color? amber,
    Color? amberDeep,
    Color? amberWash,
    Color? red,
    Color? redWash,
    Color? green,
    Color? greenWash,
    Color? hairline,
    Color? hairlineStrong,
    Color? onBlue,
  }) {
    return XueweiColors(
      paper: paper ?? this.paper,
      paperElevated: paperElevated ?? this.paperElevated,
      paperSunken: paperSunken ?? this.paperSunken,
      ink: ink ?? this.ink,
      inkSoft: inkSoft ?? this.inkSoft,
      pencil: pencil ?? this.pencil,
      pencilFaint: pencilFaint ?? this.pencilFaint,
      blue: blue ?? this.blue,
      blueDeep: blueDeep ?? this.blueDeep,
      blueWash: blueWash ?? this.blueWash,
      amber: amber ?? this.amber,
      amberDeep: amberDeep ?? this.amberDeep,
      amberWash: amberWash ?? this.amberWash,
      red: red ?? this.red,
      redWash: redWash ?? this.redWash,
      green: green ?? this.green,
      greenWash: greenWash ?? this.greenWash,
      hairline: hairline ?? this.hairline,
      hairlineStrong: hairlineStrong ?? this.hairlineStrong,
      onBlue: onBlue ?? this.onBlue,
    );
  }

  @override
  XueweiColors lerp(ThemeExtension<XueweiColors>? other, double t) {
    if (other is! XueweiColors) return this;
    return XueweiColors(
      paper: Color.lerp(paper, other.paper, t)!,
      paperElevated: Color.lerp(paperElevated, other.paperElevated, t)!,
      paperSunken: Color.lerp(paperSunken, other.paperSunken, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkSoft: Color.lerp(inkSoft, other.inkSoft, t)!,
      pencil: Color.lerp(pencil, other.pencil, t)!,
      pencilFaint: Color.lerp(pencilFaint, other.pencilFaint, t)!,
      blue: Color.lerp(blue, other.blue, t)!,
      blueDeep: Color.lerp(blueDeep, other.blueDeep, t)!,
      blueWash: Color.lerp(blueWash, other.blueWash, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      amberDeep: Color.lerp(amberDeep, other.amberDeep, t)!,
      amberWash: Color.lerp(amberWash, other.amberWash, t)!,
      red: Color.lerp(red, other.red, t)!,
      redWash: Color.lerp(redWash, other.redWash, t)!,
      green: Color.lerp(green, other.green, t)!,
      greenWash: Color.lerp(greenWash, other.greenWash, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      hairlineStrong: Color.lerp(hairlineStrong, other.hairlineStrong, t)!,
      onBlue: Color.lerp(onBlue, other.onBlue, t)!,
    );
  }
}

/// 课程色板。用于课表格子与课程标识。
/// 统一从钢笔蓝出发做明度变化，避免引入紫色等品牌外色相。
abstract final class CoursePalette {
  /// 课程色（亮色主题用）
  static const light = <Color>[
    Color(0xFF2F5BEA), // 钢笔蓝
    Color(0xFF0E8A8A), // 青
    Color(0xFF2F8A4C), // 绿
    Color(0xFFC77700), // 赭
    Color(0xFFD4482F), // 红笔
    Color(0xFF4B5563), // 石墨
  ];

  /// 课程色（暗色主题用，整体提亮）
  static const dark = <Color>[
    Color(0xFF6C8BFF),
    Color(0xFF3FBDBD),
    Color(0xFF4FB36F),
    Color(0xFFE39B2E),
    Color(0xFFEB6A52),
    Color(0xFF9AA3B2),
  ];

  /// 按索引取色（循环使用）
  static Color at(int index, {required bool isDark}) {
    final list = isDark ? dark : light;
    return list[index.abs() % list.length];
  }
}
