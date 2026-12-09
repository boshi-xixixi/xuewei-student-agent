/// 学委 · 图标
///
/// 统一走 Lucide 线性图标：24×24 网格、1.5~2px 描边、无填充、颜色继承 currentColor。
/// 不使用 emoji，不使用彩色图标。
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 图标语义表。业务代码用 `AppIcons.today` 而不是直接写 `LucideIcons.calendar`，
/// 将来换图标库只改这一处。
abstract final class AppIcons {
  // 导航
  static const IconData today = LucideIcons.sun;
  static const IconData timetable = LucideIcons.calendarDays;
  static const IconData record = LucideIcons.mic;
  static const IconData notice = LucideIcons.inbox;
  static const IconData mail = LucideIcons.mail;
  static const IconData profile = LucideIcons.circleUser;

  // 内容
  static const IconData doc = LucideIcons.fileText;
  static const IconData book = LucideIcons.bookOpen;
  static const IconData bell = LucideIcons.bell;
  static const IconData clock = LucideIcons.clock;
  static const IconData history = LucideIcons.history;
  static const IconData hourglass = LucideIcons.hourglass;
  static const IconData pin = LucideIcons.mapPin;
  static const IconData alert = LucideIcons.triangleAlert;
  static const IconData sparkle = LucideIcons.sparkles;
  static const IconData chat = LucideIcons.messageCircle;
  static const IconData send = LucideIcons.arrowUp;
  static const IconData quote = LucideIcons.quote;
  static const IconData layers = LucideIcons.layers;
  static const IconData graduation = LucideIcons.graduationCap;
  static const IconData timer = LucideIcons.timer;
  static const IconData calculator = LucideIcons.calculator;
  static const IconData files = LucideIcons.files;
  static const IconData scan = LucideIcons.scanLine;
  static const IconData scissors = LucideIcons.scissors;
  static const IconData archive = LucideIcons.fileArchive;
  static const IconData coffee = LucideIcons.coffee;
  static const IconData listChecks = LucideIcons.listChecks;

  // 操作
  static const IconData check = LucideIcons.check;
  static const IconData plus = LucideIcons.plus;
  static const IconData x = LucideIcons.x;
  static const IconData search = LucideIcons.search;
  static const IconData arrowRight = LucideIcons.arrowRight;
  static const IconData arrowLeft = LucideIcons.arrowLeft;
  static const IconData chevronDown = LucideIcons.chevronDown;
  static const IconData chevronRight = LucideIcons.chevronRight;
  static const IconData chevronLeft = LucideIcons.chevronLeft;
  static const IconData download = LucideIcons.download;
  static const IconData upload = LucideIcons.upload;
  static const IconData share = LucideIcons.share2;
  static const IconData externalOpen = LucideIcons.externalLink;
  static const IconData file = LucideIcons.file;
  static const IconData refresh = LucideIcons.rotateCw;
  static const IconData settings = LucideIcons.settings;
  static const IconData filter = LucideIcons.listFilter;
  static const IconData more = LucideIcons.ellipsis;
  static const IconData edit = LucideIcons.pencilLine;

  // 录音控制
  static const IconData play = LucideIcons.play;
  static const IconData pause = LucideIcons.pause;
  static const IconData stop = LucideIcons.square;
  static const IconData waveform = LucideIcons.audioLines;

  // 状态
  static const IconData flame = LucideIcons.flame;
  static const IconData circleCheck = LucideIcons.circleCheck;
  static const IconData circleAlert = LucideIcons.circleAlert;
  static const IconData moon = LucideIcons.moon;
  static const IconData sun = LucideIcons.sun;
  static const IconData zap = LucideIcons.zap;
  static const IconData target = LucideIcons.target;
  static const IconData trendingUp = LucideIcons.trendingUp;
  static const IconData thumbsUp = LucideIcons.thumbsUp;
  static const IconData thumbsDown = LucideIcons.thumbsDown;
  static const IconData camera = LucideIcons.camera;
  static const IconData image = LucideIcons.image;
  static const IconData link = LucideIcons.link;
  static const IconData logout = LucideIcons.logOut;
  static const IconData shield = LucideIcons.shieldCheck;
  static const IconData eye = LucideIcons.eye;
  static const IconData eyeOff = LucideIcons.eyeOff;
  static const IconData trash = LucideIcons.trash2;
}

/// 图标尺寸三档
abstract final class IconSize {
  /// 行内辅助
  static const double sm = 16;

  /// 导航与正文
  static const double md = 20;

  /// 强调
  static const double lg = 24;

  /// 录音控制按钮
  static const double xl = 30;
}

/// 统一的线性图标渲染
class LineIcon extends StatelessWidget {
  const LineIcon(
    this.icon, {
    super.key,
    this.size = IconSize.md,
    this.color,
    this.strokeWidth = 1.75,
  });

  final IconData icon;
  final double size;
  final Color? color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      size: size,
      color: color ?? IconTheme.of(context).color,
      weight: strokeWidth,
    );
  }
}
