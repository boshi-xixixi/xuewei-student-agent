/// 学委「学习搭子」系列头像绘制器。
///
/// 24 款头像全部使用 Canvas 本地绘制：0..11 为人物，12..23 为动物。
/// 统一的大头小肩比例、清爽色块和校园配饰保证系列感，不依赖图片资源。
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 现代头像绘制器；编号只向后追加，不能重排已有用户的选择。
class ModernStudentAvatarPainter extends CustomPainter {
  const ModernStudentAvatarPainter({required this.index});

  final int index;

  /// 人物配色：背景、上衣、肤色、发色和点缀色。
  static const List<ModernHumanPalette> people = <ModernHumanPalette>[
    ModernHumanPalette(
      background: Color(0xFFE8EEFD),
      shirt: Color(0xFF2F5BEA),
      skin: Color(0xFFF2CEB0),
      hair: Color(0xFF17191D),
      accent: Color(0xFFFFE27A),
    ),
    ModernHumanPalette(
      background: Color(0xFFE2F1ED),
      shirt: Color(0xFF0E8A8A),
      skin: Color(0xFFE8B98F),
      hair: Color(0xFF20242A),
      accent: Color(0xFFFFE27A),
    ),
    ModernHumanPalette(
      background: Color(0xFFFFF2D2),
      shirt: Color(0xFFC77700),
      skin: Color(0xFFF6D7BC),
      hair: Color(0xFF3B2A22),
      accent: Color(0xFF2F5BEA),
    ),
    ModernHumanPalette(
      background: Color(0xFFFBE9E5),
      shirt: Color(0xFFD4482F),
      skin: Color(0xFFEFC39F),
      hair: Color(0xFF171717),
      accent: Color(0xFFFFE27A),
    ),
    ModernHumanPalette(
      background: Color(0xFFE8F1E7),
      shirt: Color(0xFF2F8A4C),
      skin: Color(0xFFE8B58E),
      hair: Color(0xFF241D19),
      accent: Color(0xFFFFE27A),
    ),
    ModernHumanPalette(
      background: Color(0xFFECEEF2),
      shirt: Color(0xFF4B5563),
      skin: Color(0xFFB97C58),
      hair: Color(0xFF171717),
      accent: Color(0xFF8FD3C7),
    ),
    ModernHumanPalette(
      background: Color(0xFFE5EDF6),
      shirt: Color(0xFF355C9B),
      skin: Color(0xFFEFC39F),
      hair: Color(0xFF20242B),
      accent: Color(0xFFFFE27A),
    ),
    ModernHumanPalette(
      background: Color(0xFFF4EBDD),
      shirt: Color(0xFFB06B18),
      skin: Color(0xFFE3AE85),
      hair: Color(0xFF2A211C),
      accent: Color(0xFFFFE27A),
    ),
    ModernHumanPalette(
      background: Color(0xFFEAF0E4),
      shirt: Color(0xFF527A3A),
      skin: Color(0xFFF2CEB0),
      hair: Color(0xFF33251F),
      accent: Color(0xFFF2C230),
    ),
    ModernHumanPalette(
      background: Color(0xFFF8E9E4),
      shirt: Color(0xFFB54A3A),
      skin: Color(0xFFA96F50),
      hair: Color(0xFF211816),
      accent: Color(0xFFFFD8C9),
    ),
    ModernHumanPalette(
      background: Color(0xFFE2F1ED),
      shirt: Color(0xFF0E8A8A),
      skin: Color(0xFFE3AE85),
      hair: Color(0xFF1C1D20),
      accent: Color(0xFFFFE27A),
    ),
    ModernHumanPalette(
      background: Color(0xFFE8EEFD),
      shirt: Color(0xFF355C9B),
      skin: Color(0xFFE8B58E),
      hair: Color(0xFF2B211C),
      accent: Color(0xFFFFE27A),
    ),
  ];

  /// 动物配色：背景、上衣、毛色、浅色口鼻、深色五官与点缀色。
  static const List<ModernAnimalPalette> animals = <ModernAnimalPalette>[
    ModernAnimalPalette(
      background: Color(0xFFFFF0DA),
      shirt: Color(0xFFC97416),
      fur: Color(0xFFE9A24C),
      cream: Color(0xFFFFF4DF),
      dark: Color(0xFF59351F),
      accent: Color(0xFF2F5BEA),
    ),
    ModernAnimalPalette(
      background: Color(0xFFFBE8DF),
      shirt: Color(0xFFB85432),
      fur: Color(0xFFD98A50),
      cream: Color(0xFFFFF1DE),
      dark: Color(0xFF4D3022),
      accent: Color(0xFFFFE27A),
    ),
    ModernAnimalPalette(
      background: Color(0xFFF7EAF0),
      shirt: Color(0xFFB95778),
      fur: Color(0xFFF2E4D8),
      cream: Color(0xFFFFFAF3),
      dark: Color(0xFF5D4844),
      accent: Color(0xFFE7A7B5),
    ),
    ModernAnimalPalette(
      background: Color(0xFFE8F0F3),
      shirt: Color(0xFF385E72),
      fur: Color(0xFFF4F1E9),
      cream: Color(0xFFFFFBF2),
      dark: Color(0xFF202629),
      accent: Color(0xFF2F5BEA),
    ),
    ModernAnimalPalette(
      background: Color(0xFFFDEBDD),
      shirt: Color(0xFFC35A2E),
      fur: Color(0xFFDF7C36),
      cream: Color(0xFFFFF2DE),
      dark: Color(0xFF533020),
      accent: Color(0xFFFFE27A),
    ),
    ModernAnimalPalette(
      background: Color(0xFFF1EBDD),
      shirt: Color(0xFF7A6248),
      fur: Color(0xFFB9946B),
      cream: Color(0xFFE7D4B8),
      dark: Color(0xFF44352A),
      accent: Color(0xFF8FD3C7),
    ),
    ModernAnimalPalette(
      background: Color(0xFFE4EFF5),
      shirt: Color(0xFF2F5BEA),
      fur: Color(0xFF303B43),
      cream: Color(0xFFF7F6F2),
      dark: Color(0xFF171B1E),
      accent: Color(0xFFFFE27A),
    ),
    ModernAnimalPalette(
      background: Color(0xFFF2E9DF),
      shirt: Color(0xFF7B5A43),
      fur: Color(0xFFA97C58),
      cream: Color(0xFFE8CDB0),
      dark: Color(0xFF3F2E24),
      accent: Color(0xFFFFE27A),
    ),
    ModernAnimalPalette(
      background: Color(0xFFFFF2D2),
      shirt: Color(0xFFC77700),
      fur: Color(0xFFE5C08A),
      cream: Color(0xFFFFF4DF),
      dark: Color(0xFF513B2B),
      accent: Color(0xFF2F5BEA),
    ),
    ModernAnimalPalette(
      background: Color(0xFFE9EEF2),
      shirt: Color(0xFF355C9B),
      fur: Color(0xFFF4F2EB),
      cream: Color(0xFFFFFBF3),
      dark: Color(0xFF20262A),
      accent: Color(0xFFFFE27A),
    ),
    ModernAnimalPalette(
      background: Color(0xFFE5F1E3),
      shirt: Color(0xFF2F8A4C),
      fur: Color(0xFF83B96A),
      cream: Color(0xFFE7F2D7),
      dark: Color(0xFF253D29),
      accent: Color(0xFFFFE27A),
    ),
    ModernAnimalPalette(
      background: Color(0xFFF6ECDC),
      shirt: Color(0xFF8A6238),
      fur: Color(0xFFC99A62),
      cream: Color(0xFFF3E2C8),
      dark: Color(0xFF463223),
      accent: Color(0xFFFFE27A),
    ),
  ];

  /// 绘制头像背景、人物或动物；画布统一使用 100×100 逻辑坐标。
  @override
  void paint(Canvas canvas, Size size) {
    final safeIndex = index < 0 || index >= 24 ? 0 : index;
    canvas.scale(size.width / 100, size.height / 100);
    final background = safeIndex < 12
        ? people[safeIndex].background
        : animals[safeIndex - 12].background;
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      Paint()..color = background,
    );
    _drawBackgroundMotif(canvas, safeIndex, background);
    if (safeIndex < 12) {
      _drawPerson(canvas, safeIndex, people[safeIndex]);
    } else {
      _drawAnimal(canvas, safeIndex - 12, animals[safeIndex - 12]);
    }
  }

  /// 背景只放一个低对比几何元素，增加活力但不与头部争夺注意力。
  void _drawBackgroundMotif(Canvas canvas, int index, Color background) {
    final accent = index < 12
        ? people[index].accent
        : animals[index - 12].accent;
    final paint = Paint()
      ..color = accent.withValues(alpha: index == 0 ? 0.5 : 0.24);
    if (index.isEven) {
      canvas.drawCircle(const Offset(84, 18), 11, paint);
      canvas.drawCircle(const Offset(16, 64), 2.4, paint);
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(79, 12, 12, 12),
          const Radius.circular(4),
        ),
        paint,
      );
      canvas.drawCircle(const Offset(18, 24), 3, paint);
    }
  }

  /// 绘制现代连帽衫和白色内搭，人物与动物共用，形成统一系列。
  void _drawOutfit(Canvas canvas, Color shirt, Color accent) {
    final paint = Paint()..color = shirt;
    final body = Path()
      ..moveTo(15, 104)
      ..cubicTo(17, 81, 30, 71, 50, 71)
      ..cubicTo(70, 71, 83, 81, 85, 104)
      ..close();
    canvas.drawPath(body, paint);

    final shade = Paint()..color = Colors.black.withValues(alpha: 0.12);
    final hood = Path()
      ..moveTo(34, 74)
      ..quadraticBezierTo(50, 87, 66, 74)
      ..quadraticBezierTo(60, 69, 50, 69)
      ..quadraticBezierTo(40, 69, 34, 74)
      ..close();
    canvas.drawPath(hood, shade);

    final tee = Paint()..color = Colors.white.withValues(alpha: 0.88);
    final neckline = Path()
      ..moveTo(44, 72)
      ..lineTo(50, 83)
      ..lineTo(56, 72)
      ..lineTo(53, 70)
      ..lineTo(50, 76)
      ..lineTo(47, 70)
      ..close();
    canvas.drawPath(neckline, tee);

    final string = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(45, 82), const Offset(44, 91), string);
    canvas.drawLine(const Offset(55, 82), const Offset(56, 91), string);
    canvas.drawCircle(Offset(44, 92), 1.3, Paint()..color = accent);
    canvas.drawCircle(Offset(56, 92), 1.3, Paint()..color = accent);
  }

  /// 绘制人物：脖子、后置发型、帽子、脸、前发和配饰按顺序叠加。
  void _drawPerson(Canvas canvas, int index, ModernHumanPalette p) {
    final skin = Paint()..color = p.skin;
    final hair = Paint()..color = p.hair;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(45, 60, 10, 12),
        const Radius.circular(4),
      ),
      skin,
    );
    _drawHumanBackHair(canvas, index, hair);
    _drawOutfit(canvas, p.shirt, p.accent);

    canvas.drawCircle(const Offset(28, 45), 3.8, skin);
    canvas.drawCircle(const Offset(72, 45), 3.8, skin);
    canvas.drawPath(_facePath(), skin);

    _drawHumanFrontHair(canvas, index, hair);
    _drawHumanFeatures(canvas, index, p);
    _drawHumanAccessory(canvas, index, p);
  }

  /// 人物脸部轮廓：圆润额头和略收的下巴，比正圆更现代。
  Path _facePath() {
    return Path()
      ..moveTo(28, 42)
      ..cubicTo(28, 27, 37, 21, 50, 21)
      ..cubicTo(63, 21, 72, 27, 72, 42)
      ..cubicTo(72, 56, 63, 65, 50, 65)
      ..cubicTo(37, 65, 28, 56, 28, 42)
      ..close();
  }

  /// 绘制长发、马尾、丸子和卷发等后置轮廓。
  void _drawHumanBackHair(Canvas canvas, int index, Paint hair) {
    if (index == 3 || index == 8) {
      final long = Path()
        ..moveTo(25, 39)
        ..cubicTo(23, 20, 35, 16, 50, 16)
        ..cubicTo(65, 16, 77, 20, 75, 39)
        ..lineTo(77, 66)
        ..cubicTo(72, 72, 66, 69, 64, 63)
        ..lineTo(36, 63)
        ..cubicTo(34, 69, 28, 72, 23, 66)
        ..close();
      canvas.drawPath(long, hair);
    } else if (index == 4) {
      canvas.drawCircle(const Offset(75, 22), 9, hair);
      final tail = Path()
        ..moveTo(73, 27)
        ..cubicTo(86, 35, 84, 56, 74, 65)
        ..cubicTo(70, 54, 69, 42, 67, 31)
        ..close();
      canvas.drawPath(tail, hair);
    } else if (index == 5 || index == 9) {
      for (final offset in <Offset>[
        const Offset(29, 34),
        const Offset(27, 47),
        const Offset(31, 59),
        const Offset(71, 34),
        const Offset(73, 47),
        const Offset(69, 59),
      ]) {
        canvas.drawCircle(offset, 7.5, hair);
      }
    } else if (index == 7) {
      canvas.drawCircle(const Offset(50, 16), 11, hair);
    }
  }

  /// 绘制不同发型的前额和顶部，避免 12 个人物看起来完全相同。
  void _drawHumanFrontHair(Canvas canvas, int index, Paint hair) {
    final cap = Path()
      ..moveTo(27.5, 43)
      ..lineTo(27.5, 35)
      ..cubicTo(27.5, 23, 37, 18, 50, 18)
      ..cubicTo(63, 18, 72.5, 23, 72.5, 35)
      ..lineTo(72.5, 43)
      ..lineTo(68, 39)
      ..cubicTo(62, 34, 56, 33, 50, 34)
      ..cubicTo(43, 33, 36, 35, 31, 39)
      ..close();
    canvas.drawPath(cap, hair);

    if (index == 0 || index == 6) {
      final fringe = Path()
        ..moveTo(30, 38)
        ..cubicTo(34, 29, 41, 25, 49, 24)
        ..lineTo(45, 34)
        ..lineTo(52, 30)
        ..lineTo(49, 38)
        ..cubicTo(42, 34, 36, 35, 30, 40)
        ..close();
      canvas.drawPath(fringe, hair);
    } else if (index == 1 || index == 8) {
      final sweep = Path()
        ..moveTo(30, 38)
        ..cubicTo(37, 26, 52, 22, 68, 30)
        ..cubicTo(61, 31, 56, 34, 51, 39)
        ..cubicTo(45, 35, 38, 35, 31, 40)
        ..close();
      canvas.drawPath(sweep, hair);
    } else if (index == 2 || index == 5 || index == 9) {
      for (final offset in <Offset>[
        const Offset(32, 29),
        const Offset(40, 23),
        const Offset(49, 21),
        const Offset(58, 23),
        const Offset(67, 29),
      ]) {
        canvas.drawCircle(offset, index == 9 ? 6.2 : 7.2, hair);
      }
    } else if (index == 3 || index == 11) {
      final bangs = Path()
        ..moveTo(29, 39)
        ..cubicTo(32, 26, 41, 22, 50, 22)
        ..lineTo(48, 36)
        ..lineTo(43, 32)
        ..lineTo(39, 39)
        ..cubicTo(36, 36, 32, 36, 29, 40)
        ..close();
      canvas.drawPath(bangs, hair);
      if (index == 3) {
        canvas.drawPath(
          Path()
            ..moveTo(51, 23)
            ..cubicTo(62, 24, 69, 30, 71, 40)
            ..lineTo(66, 37)
            ..cubicTo(62, 32, 57, 29, 51, 28)
            ..close(),
          hair,
        );
      }
    } else if (index == 4) {
      canvas.drawPath(
        Path()
          ..moveTo(30, 38)
          ..cubicTo(37, 25, 55, 22, 69, 31)
          ..cubicTo(60, 31, 54, 35, 49, 40)
          ..cubicTo(44, 35, 37, 35, 30, 39)
          ..close(),
        hair,
      );
    } else if (index == 7) {
      // 丸子头保留轻薄齐刘海，黄色发夹在配饰阶段绘制。
      canvas.drawPath(
        Path()
          ..moveTo(29, 39)
          ..cubicTo(31, 27, 40, 23, 50, 23)
          ..cubicTo(61, 23, 69, 28, 71, 39)
          ..cubicTo(63, 35, 57, 34, 50, 35)
          ..cubicTo(43, 34, 36, 35, 29, 39)
          ..close(),
        hair,
      );
    } else if (index == 10) {
      // 棒球帽会遮住大部分前额，这里只保留两侧短发。
      canvas.drawCircle(const Offset(29, 39), 5, hair);
      canvas.drawCircle(const Offset(71, 39), 5, hair);
    }
  }

  /// 绘制眉眼、鼻子和笑容；部分款式加入雀斑或腮红。
  void _drawHumanFeatures(Canvas canvas, int index, ModernHumanPalette p) {
    final eye = Paint()..color = const Color(0xFF202124);
    final glint = Paint()..color = Colors.white.withValues(alpha: 0.9);
    final brow = Paint()
      ..color = p.hair.withValues(alpha: 0.82)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    final smile = Paint()
      ..color = const Color(0xFF6B4032).withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    for (final x in <double>[42, 58]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 45), width: 4.2, height: 5.4),
        eye,
      );
      canvas.drawCircle(Offset(x - 0.7, 43.7), 0.85, glint);
    }

    final serious = index == 0 || index == 6 || index == 10;
    canvas.drawLine(
      Offset(38, serious ? 38.5 : 37.5),
      Offset(45, serious ? 39 : 38),
      brow,
    );
    canvas.drawLine(
      Offset(55, serious ? 39 : 38),
      Offset(62, serious ? 38.5 : 37.5),
      brow,
    );

    final mouth = Path()
      ..moveTo(45.5, 55)
      ..quadraticBezierTo(50, index == 7 ? 59 : 57.5, 54.5, 55);
    canvas.drawPath(mouth, smile);

    if (index == 4 || index == 8) {
      final blush = Paint()
        ..color = const Color(0xFFE88D7B).withValues(alpha: 0.2);
      canvas.drawCircle(const Offset(36, 52), 3.4, blush);
      canvas.drawCircle(const Offset(64, 52), 3.4, blush);
    }

    if (index == 9) {
      final freckle = Paint()
        ..color = const Color(0xFF6B4032).withValues(alpha: 0.55);
      for (final offset in <Offset>[
        const Offset(36, 50),
        const Offset(39, 52),
        const Offset(61, 50),
        const Offset(64, 52),
      ]) {
        canvas.drawCircle(offset, 0.75, freckle);
      }
    }
  }

  /// 绘制耳机、圆框眼镜、发夹、头带和棒球帽等现代化配饰。
  void _drawHumanAccessory(Canvas canvas, int index, ModernHumanPalette p) {
    if (index == 1 || index == 8) {
      final band = Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(50, 43), radius: 24),
        math.pi * 1.08,
        math.pi * 0.84,
        false,
        band,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(24.5, 41, 5.5, 11),
          const Radius.circular(2.5),
        ),
        Paint()..color = Colors.white,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(70, 41, 5.5, 11),
          const Radius.circular(2.5),
        ),
        Paint()..color = Colors.white,
      );
    }

    if (index == 2 || index == 11) {
      final glasses = Paint()
        ..color = index == 2 ? p.accent : const Color(0xFF202124)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawCircle(const Offset(42, 45), 5.3, glasses);
      canvas.drawCircle(const Offset(58, 45), 5.3, glasses);
      canvas.drawLine(const Offset(47.3, 45), const Offset(52.7, 45), glasses);
    }

    if (index == 3 || index == 7) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(index == 3 ? 61 : 57, index == 3 ? 27 : 17, 9, 3.4),
          const Radius.circular(1.7),
        ),
        Paint()..color = p.accent,
      );
    }

    if (index == 6) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(28, 30, 44, 5.5),
          const Radius.circular(2.7),
        ),
        Paint()..color = p.accent,
      );
    }

    if (index == 10) {
      final cap = Paint()..color = p.shirt;
      final dome = Path()
        ..moveTo(27, 31)
        ..cubicTo(28, 18, 38, 15, 50, 15)
        ..cubicTo(63, 15, 72, 20, 73, 30)
        ..close();
      canvas.drawPath(dome, cap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(45, 28, 35, 6),
          const Radius.circular(3),
        ),
        Paint()..color = p.shirt,
      );
      canvas.drawCircle(const Offset(50, 16), 1.8, Paint()..color = p.accent);
    }
  }

  /// 绘制动物：先画耳朵和衣服，再画头部、斑纹、五官与配饰。
  void _drawAnimal(Canvas canvas, int type, ModernAnimalPalette p) {
    final fur = Paint()..color = p.fur;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(44, 59, 12, 17),
        const Radius.circular(5),
      ),
      fur,
    );
    _drawOutfit(canvas, p.shirt, p.accent);
    _drawAnimalEars(canvas, type, p);

    if (type == 5) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(26, 28, 48, 39),
          const Radius.circular(17),
        ),
        fur,
      );
    } else if (type == 10) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(24, 34, 52, 32),
          const Radius.circular(16),
        ),
        fur,
      );
    } else {
      canvas.drawCircle(const Offset(50, 44), 23, fur);
    }

    _drawAnimalMarkings(canvas, type, p);
    if (type == 6) {
      _drawPenguinFace(canvas, p);
    } else if (type == 10) {
      _drawFrogFace(canvas, p);
    } else {
      _drawAnimalFace(canvas, type, p);
    }
    _drawAnimalAccessory(canvas, type, p);
  }

  /// 绘制猫、狗、兔、熊猫、狐狸、水豚、熊和鹿的耳形。
  void _drawAnimalEars(Canvas canvas, int type, ModernAnimalPalette p) {
    final fur = Paint()..color = p.fur;
    final dark = Paint()..color = p.dark;
    final inner = Paint()
      ..color = p.accent.withValues(alpha: type == 2 ? 0.7 : 0.45);

    if (type == 0 || type == 4 || type == 9) {
      final left = Path()
        ..moveTo(27, 33)
        ..lineTo(type == 4 ? 24 : 29, type == 4 ? 10 : 13)
        ..lineTo(44, 25)
        ..close();
      final right = Path()
        ..moveTo(73, 33)
        ..lineTo(type == 4 ? 76 : 71, type == 4 ? 10 : 13)
        ..lineTo(56, 25)
        ..close();
      canvas.drawPath(left, type == 9 ? dark : fur);
      canvas.drawPath(right, type == 9 ? dark : fur);
      canvas.drawPath(
        Path()
          ..moveTo(31, 29)
          ..lineTo(32, 19)
          ..lineTo(39, 25)
          ..close(),
        inner,
      );
      canvas.drawPath(
        Path()
          ..moveTo(69, 29)
          ..lineTo(68, 19)
          ..lineTo(61, 25)
          ..close(),
        inner,
      );
    } else if (type == 1) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(28, 39), width: 14, height: 25),
        fur,
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(72, 39), width: 14, height: 25),
        fur,
      );
    } else if (type == 2) {
      for (final side in <double>[-1, 1]) {
        canvas.save();
        canvas.translate(50 + side * 12, 17);
        canvas.rotate(side * 0.12);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: 11, height: 30),
            const Radius.circular(5.5),
          ),
          fur,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: const Offset(0, 1), width: 5, height: 20),
            const Radius.circular(2.5),
          ),
          inner,
        );
        canvas.restore();
      }
    } else if (type == 3 || type == 7 || type == 8) {
      final radius = type == 8 ? 6.0 : 8.0;
      final color = type == 3 ? dark : fur;
      canvas.drawCircle(const Offset(32, 26), radius, color);
      canvas.drawCircle(const Offset(68, 26), radius, color);
    } else if (type == 5) {
      canvas.drawCircle(const Offset(33, 28), 5.5, fur);
      canvas.drawCircle(const Offset(67, 28), 5.5, fur);
    } else if (type == 11) {
      final antler = Paint()
        ..color = p.dark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(const Offset(36, 28), const Offset(30, 12), antler);
      canvas.drawLine(const Offset(32, 19), const Offset(24, 15), antler);
      canvas.drawLine(const Offset(64, 28), const Offset(70, 12), antler);
      canvas.drawLine(const Offset(68, 19), const Offset(76, 15), antler);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(29, 29), width: 12, height: 17),
        fur,
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(71, 29), width: 12, height: 17),
        fur,
      );
    }
  }

  /// 绘制猫纹、熊猫眼圈、仓鼠腮囊、奶牛猫黑斑和鹿点。
  void _drawAnimalMarkings(Canvas canvas, int type, ModernAnimalPalette p) {
    if (type == 0) {
      final stripe = Paint()
        ..color = p.dark.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(const Offset(50, 24), const Offset(50, 31), stripe);
      canvas.drawLine(const Offset(41, 26), const Offset(43, 32), stripe);
      canvas.drawLine(const Offset(59, 26), const Offset(57, 32), stripe);
    } else if (type == 3) {
      for (final side in <double>[-1, 1]) {
        canvas.save();
        canvas.translate(50 + side * 9, 44);
        canvas.rotate(side * 0.24);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 11, height: 14),
          Paint()..color = p.dark,
        );
        canvas.restore();
      }
    } else if (type == 8) {
      canvas.drawCircle(const Offset(35, 52), 9, Paint()..color = p.cream);
      canvas.drawCircle(const Offset(65, 52), 9, Paint()..color = p.cream);
    } else if (type == 9) {
      canvas.drawCircle(const Offset(62, 32), 10, Paint()..color = p.dark);
    } else if (type == 11) {
      for (final offset in <Offset>[
        const Offset(38, 33),
        const Offset(44, 29),
        const Offset(62, 33),
        const Offset(56, 29),
        const Offset(33, 41),
        const Offset(67, 41),
      ]) {
        canvas.drawCircle(offset, 1.7, Paint()..color = p.cream);
      }
    }
  }

  /// 绘制除企鹅和青蛙外的动物眼睛、口鼻、鼻子和嘴。
  void _drawAnimalFace(Canvas canvas, int type, ModernAnimalPalette p) {
    final eye = Paint()..color = p.dark;
    final glint = Paint()..color = Colors.white.withValues(alpha: 0.88);
    final cream = Paint()..color = p.cream;

    if (type == 1 || type == 4) {
      canvas.drawCircle(const Offset(35, 52), 9, cream);
      canvas.drawCircle(const Offset(65, 52), 9, cream);
    }
    if (type != 8) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(50, type == 5 ? 54 : 53),
          width: type == 5 ? 28 : 22,
          height: type == 5 ? 15 : 12,
        ),
        cream,
      );
    }

    final eyeY = type == 5 ? 42.0 : 44.0;
    for (final x in <double>[42, 58]) {
      if (type == 3) {
        canvas.drawCircle(Offset(x, eyeY), 3.4, glint);
      }
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, eyeY),
          width: type == 8 ? 3 : 3.8,
          height: type == 8 ? 3.6 : 4.4,
        ),
        eye,
      );
      canvas.drawCircle(Offset(x - 0.6, eyeY - 0.8), 0.65, glint);
    }

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(50, type == 5 ? 50 : 49.5),
        width: type == 5 ? 6 : 4.8,
        height: 3.5,
      ),
      eye,
    );
    final mouth = Paint()
      ..color = p.dark.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final mouthY = type == 5 ? 55.0 : 53.0;
    final path = Path()
      ..moveTo(50, mouthY)
      ..lineTo(50, mouthY + 2)
      ..moveTo(50, mouthY + 2)
      ..quadraticBezierTo(46, mouthY + 5, 43, mouthY + 2)
      ..moveTo(50, mouthY + 2)
      ..quadraticBezierTo(54, mouthY + 5, 57, mouthY + 2);
    canvas.drawPath(path, mouth);

    if (type == 0 || type == 9) {
      final whisker = Paint()
        ..color = p.dark.withValues(alpha: 0.38)
        ..strokeWidth = 0.9
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(const Offset(35, 52), const Offset(23, 49), whisker);
      canvas.drawLine(const Offset(35, 55), const Offset(23, 56), whisker);
      canvas.drawLine(const Offset(65, 52), const Offset(77, 49), whisker);
      canvas.drawLine(const Offset(65, 55), const Offset(77, 56), whisker);
    }

    if (type == 2) {
      final tooth = Paint()..color = Colors.white;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(46.5, 55, 3.2, 4.5),
          const Radius.circular(1),
        ),
        tooth,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(50.3, 55, 3.2, 4.5),
          const Radius.circular(1),
        ),
        tooth,
      );
    }
  }

  /// 绘制企鹅的白色脸盘、圆眼和黄色喙。
  void _drawPenguinFace(Canvas canvas, ModernAnimalPalette p) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(50, 46), width: 34, height: 34),
      Paint()..color = p.cream,
    );
    final eye = Paint()..color = p.dark;
    canvas.drawCircle(const Offset(42, 42), 2.2, eye);
    canvas.drawCircle(const Offset(58, 42), 2.2, eye);
    final beak = Path()
      ..moveTo(45.5, 48)
      ..lineTo(54.5, 48)
      ..lineTo(50, 54)
      ..close();
    canvas.drawPath(beak, Paint()..color = p.accent);
  }

  /// 绘制青蛙的凸眼、鼻孔和宽嘴。
  void _drawFrogFace(Canvas canvas, ModernAnimalPalette p) {
    final fur = Paint()..color = p.fur;
    canvas.drawCircle(const Offset(34, 29), 10, fur);
    canvas.drawCircle(const Offset(66, 29), 10, fur);
    final white = Paint()..color = p.cream;
    canvas.drawCircle(const Offset(34, 29), 6.2, white);
    canvas.drawCircle(const Offset(66, 29), 6.2, white);
    final pupil = Paint()..color = p.dark;
    canvas.drawCircle(const Offset(34.5, 30), 2.7, pupil);
    canvas.drawCircle(const Offset(65.5, 30), 2.7, pupil);
    canvas.drawCircle(const Offset(46, 45), 1.2, pupil);
    canvas.drawCircle(const Offset(54, 45), 1.2, pupil);
    final smile = Paint()
      ..color = p.dark.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(38, 51)
        ..quadraticBezierTo(50, 61, 62, 51),
      smile,
    );
  }

  /// 给部分动物添加耳机、帽子或围巾，强化“学习搭子”的现代感。
  void _drawAnimalAccessory(Canvas canvas, int type, ModernAnimalPalette p) {
    if (type == 0 || type == 7) {
      final band = Paint()
        ..color = p.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(50, 43), radius: 24),
        math.pi * 1.08,
        math.pi * 0.84,
        false,
        band,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(24, 41, 5.5, 10),
          const Radius.circular(2.5),
        ),
        Paint()..color = p.accent,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(70.5, 41, 5.5, 10),
          const Radius.circular(2.5),
        ),
        Paint()..color = p.accent,
      );
    } else if (type == 3) {
      final glasses = Paint()
        ..color = p.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawCircle(const Offset(42, 44), 5.2, glasses);
      canvas.drawCircle(const Offset(58, 44), 5.2, glasses);
      canvas.drawLine(const Offset(47.2, 44), const Offset(52.8, 44), glasses);
    } else if (type == 6 || type == 11) {
      final scarf = Paint()..color = const Color(0xFFFFE27A);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(35, 66, 30, 7),
          const Radius.circular(3.5),
        ),
        scarf,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(55, 69, 8, 18),
          const Radius.circular(3),
        ),
        scarf,
      );
    } else if (type == 10) {
      final cap = Paint()..color = p.shirt;
      canvas.drawPath(
        Path()
          ..moveTo(31, 28)
          ..quadraticBezierTo(34, 16, 48, 17)
          ..lineTo(47, 28)
          ..close(),
        cap,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(43, 26, 27, 5),
          const Radius.circular(2.5),
        ),
        cap,
      );
    }
  }

  /// 编号不变时不需要重绘；父组件更新编号才替换画家。
  @override
  bool shouldRepaint(covariant ModernStudentAvatarPainter oldDelegate) =>
      oldDelegate.index != index;
}

/// 人物头像的一组纯色配置。
class ModernHumanPalette {
  const ModernHumanPalette({
    required this.background,
    required this.shirt,
    required this.skin,
    required this.hair,
    required this.accent,
  });

  final Color background;
  final Color shirt;
  final Color skin;
  final Color hair;
  final Color accent;
}

/// 动物头像的一组纯色配置。
class ModernAnimalPalette {
  const ModernAnimalPalette({
    required this.background,
    required this.shirt,
    required this.fur,
    required this.cream,
    required this.dark,
    required this.accent,
  });

  final Color background;
  final Color shirt;
  final Color fur;
  final Color cream;
  final Color dark;
  final Color accent;
}
