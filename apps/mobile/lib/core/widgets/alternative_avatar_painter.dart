/// 学委头像扩展风格包。
///
/// 编号 24..35 依次为极简线条、像素校园、潮流贴纸、几何积木，
/// 每种三款。全部使用本地 Canvas，不依赖图片或网络。
library;

import 'package:material_ui/material_ui.dart';

/// 扩展风格头像绘制器；只接受 24..35，越界时由上层回退到默认头像。
class AlternativeAvatarPainter extends CustomPainter {
  const AlternativeAvatarPainter({required this.index});

  final int index;

  static const List<Color> _backgrounds = <Color>[
    Color(0xFFF2F1EC),
    Color(0xFFE8EEFD),
    Color(0xFFF1EBDD),
    Color(0xFFFFF0DA),
    Color(0xFFE5F1E3),
    Color(0xFFE8EEFD),
    Color(0xFFFFF2D2),
    Color(0xFFFBE9E5),
    Color(0xFFE2F1ED),
    Color(0xFFE8EEFD),
    Color(0xFFFDEBDD),
    Color(0xFFE5F1E3),
  ];

  /// 按编号段选择画风，保证四种风格各自独立。
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    final type = index - 24;
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      Paint()..color = _backgrounds[type.clamp(0, _backgrounds.length - 1)],
    );
    if (type < 3) {
      _drawMinimal(canvas, type);
    } else if (type < 6) {
      _drawPixel(canvas, type - 3);
    } else if (type < 9) {
      _drawSticker(canvas, type - 6);
    } else {
      _drawGeometric(canvas, type - 9);
    }
  }

  /// 极简线条：只保留轮廓、五官和一处品牌色。
  void _drawMinimal(Canvas canvas, int type) {
    const ink = Color(0xFF25282C);
    const blue = Color(0xFF2F5BEA);
    const amber = Color(0xFFFFE27A);
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = const Color(0xFFFFFBF3);
    final blueFill = Paint()..color = blue.withValues(alpha: 0.12);

    // 简单的肩膀轮廓让头像与现有系列保持一致。
    final shirt = Path()
      ..moveTo(23, 91)
      ..quadraticBezierTo(25, 75, 50, 73)
      ..quadraticBezierTo(75, 75, 77, 91);
    canvas.drawPath(shirt, line);
    canvas.drawPath(
      Path()
        ..moveTo(43, 74)
        ..lineTo(50, 84)
        ..lineTo(57, 74),
      line,
    );

    if (type == 0) {
      canvas.drawCircle(const Offset(50, 44), 23, fill);
      canvas.drawCircle(const Offset(50, 44), 23, line);
      final hair = Path()
        ..moveTo(28, 40)
        ..cubicTo(28, 24, 39, 19, 51, 20)
        ..cubicTo(64, 20, 72, 28, 72, 40)
        ..cubicTo(65, 33, 59, 30, 53, 28)
        ..cubicTo(47, 34, 38, 38, 28, 40);
      canvas.drawPath(hair, line);
      _lineEyesAndSmile(canvas, line);
      canvas.drawCircle(const Offset(68, 76), 3, Paint()..color = amber);
    } else if (type == 1) {
      final head = Path()
        ..moveTo(29, 35)
        ..lineTo(31, 15)
        ..lineTo(45, 25)
        ..quadraticBezierTo(50, 23, 55, 25)
        ..lineTo(69, 15)
        ..lineTo(71, 35)
        ..cubicTo(75, 53, 64, 66, 50, 66)
        ..cubicTo(36, 66, 25, 53, 29, 35)
        ..close();
      canvas.drawPath(head, fill);
      canvas.drawPath(head, line);
      _lineEyesAndSmile(canvas, line, whiskers: true);
      canvas.drawCircle(const Offset(50, 72), 4, Paint()..color = amber);
    } else {
      for (final side in <double>[-1, 1]) {
        final ear = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(50 + side * 12, 18),
            width: 11,
            height: 29,
          ),
          const Radius.circular(5.5),
        );
        canvas.drawRRect(ear, fill);
        canvas.drawRRect(ear, line);
      }
      canvas.drawCircle(const Offset(50, 45), 23, fill);
      canvas.drawCircle(const Offset(50, 45), 23, line);
      _lineEyesAndSmile(canvas, line);
      canvas.drawPath(
        Path()
          ..moveTo(46, 56)
          ..lineTo(46, 61)
          ..moveTo(54, 56)
          ..lineTo(54, 61),
        line,
      );
    }

    // 少量蓝色块只用于衣领，不破坏线稿的轻盈感。
    canvas.drawCircle(const Offset(50, 88), 2.4, blueFill);
  }

  /// 极简风格的眼睛、鼻子和胡须。
  void _lineEyesAndSmile(Canvas canvas, Paint line, {bool whiskers = false}) {
    canvas.drawCircle(const Offset(42, 45), 1.8, line);
    canvas.drawCircle(const Offset(58, 45), 1.8, line);
    final smile = Path()
      ..moveTo(44, 53)
      ..quadraticBezierTo(50, 58, 56, 53);
    canvas.drawPath(smile, line);
    if (whiskers) {
      canvas.drawLine(const Offset(33, 50), const Offset(23, 47), line);
      canvas.drawLine(const Offset(33, 54), const Offset(23, 56), line);
      canvas.drawLine(const Offset(67, 50), const Offset(77, 47), line);
      canvas.drawLine(const Offset(67, 54), const Offset(77, 56), line);
    }
  }

  /// 像素校园：所有形体落在 4 像素网格上，关闭抗锯齿。
  void _drawPixel(Canvas canvas, int type) {
    canvas.save();
    final pixelPaint = Paint()..isAntiAlias = false;
    void block(double x, double y, double w, double h, Color color) {
      canvas.drawRect(Rect.fromLTWH(x, y, w, h), pixelPaint..color = color);
    }

    const grid = 5.0;
    // 像素肩膀和上衣。
    block(25, 75, 50, 25, const Color(0xFF2F5BEA));
    block(40, 75, 20, 10, const Color(0xFFFFFBF3));
    block(45, 85, 10, 15, const Color(0xFFE8EEFD));

    if (type == 0) {
      block(30, 25, 40, 40, const Color(0xFFF2CEB0));
      block(30, 20, 40, 10, const Color(0xFF1C1B19));
      block(30, 30, 10, 10, const Color(0xFF1C1B19));
      block(60, 25, 10, 10, const Color(0xFF1C1B19));
      block(35, 43, 5, 7, const Color(0xFF1C1B19));
      block(60, 43, 5, 7, const Color(0xFF1C1B19));
      block(45, 56, 10, 4, const Color(0xFF8A4B3A));
      block(25, 35, 5, 10, const Color(0xFFF2CEB0));
      block(70, 35, 5, 10, const Color(0xFFF2CEB0));
    } else if (type == 1) {
      const orange = Color(0xFFE9A24C);
      block(30, 25, 40, 40, orange);
      block(30, 15, 10, 15, orange);
      block(60, 15, 10, 15, orange);
      block(35, 20, 5, 10, const Color(0xFF70401F));
      block(60, 20, 5, 10, const Color(0xFF70401F));
      block(35, 43, 5, 7, const Color(0xFF3B281D));
      block(60, 43, 5, 7, const Color(0xFF3B281D));
      block(40, 52, 20, 10, const Color(0xFFFFF4DF));
      block(47, 50, 6, 4, const Color(0xFF3B281D));
      block(45, 59, 10, 3, const Color(0xFF70401F));
    } else {
      const green = Color(0xFF83B96A);
      block(25, 40, 50, 25, green);
      block(30, 25, 15, 15, green);
      block(55, 25, 15, 15, green);
      block(32, 28, 10, 10, const Color(0xFFF7F6F2));
      block(58, 28, 10, 10, const Color(0xFFF7F6F2));
      block(35, 31, 5, 6, const Color(0xFF253D29));
      block(60, 31, 5, 6, const Color(0xFF253D29));
      block(35, 52, 5, 3, const Color(0xFF29452C));
      block(60, 52, 5, 3, const Color(0xFF29452C));
      block(40, 58, 20, 3, const Color(0xFF29452C));
    }

    // 右上角的小星星使用同一网格，强化复古游戏感。
    block(82, 15, grid, grid, const Color(0xFFFFE27A));
    block(77, 20, grid * 3, grid, const Color(0xFFFFE27A));
    block(82, 25, grid, grid, const Color(0xFFFFE27A));
    canvas.restore();
  }

  /// 潮流贴纸：粗黑描边、夸张表情和荧光黄装饰。
  void _drawSticker(Canvas canvas, int type) {
    const outline = Color(0xFF202124);
    final stroke = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final dark = Paint()..color = outline;
    final white = Paint()..color = const Color(0xFFFFFBF3);

    // 贴纸式白色底框让角色像可撕下来的校园贴纸。
    canvas.drawCircle(const Offset(50, 47), 31, white);
    canvas.drawCircle(const Offset(50, 47), 31, stroke);

    final shirtColor = switch (type) {
      0 => const Color(0xFF2F5BEA),
      1 => const Color(0xFFC97416),
      _ => const Color(0xFFB95778),
    };
    final shirt = Paint()..color = shirtColor;
    final body = Path()
      ..moveTo(22, 96)
      ..quadraticBezierTo(24, 73, 50, 72)
      ..quadraticBezierTo(76, 73, 78, 96)
      ..close();
    canvas.drawPath(body, shirt);
    canvas.drawPath(body, stroke);
    canvas.drawPath(
      Path()
        ..moveTo(43, 73)
        ..lineTo(50, 83)
        ..lineTo(57, 73),
      stroke,
    );

    if (type == 0) {
      final face = Paint()..color = const Color(0xFFF2CEB0);
      canvas.drawCircle(const Offset(50, 45), 23, face);
      canvas.drawCircle(const Offset(50, 45), 23, stroke);
      final hair = Path()
        ..moveTo(28, 40)
        ..cubicTo(28, 22, 42, 18, 54, 21)
        ..cubicTo(66, 22, 73, 30, 72, 42)
        ..cubicTo(62, 32, 55, 29, 49, 28)
        ..cubicTo(43, 34, 36, 38, 28, 40)
        ..close();
      canvas.drawPath(hair, dark);
      // 一只眼眨眼，另一只睁大，突出活泼感。
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(42, 46), width: 5, height: 7),
        dark,
      );
      canvas.drawPath(
        Path()
          ..moveTo(55, 46)
          ..quadraticBezierTo(58, 42, 61, 46),
        stroke,
      );
      final smile = Path()
        ..moveTo(42, 54)
        ..quadraticBezierTo(50, 63, 58, 54);
      canvas.drawPath(smile, stroke);
      canvas.drawCircle(
        const Offset(63, 53),
        3.2,
        Paint()..color = const Color(0xFFFF8E82),
      );
    } else if (type == 1) {
      final fur = Paint()..color = const Color(0xFFE9A24C);
      final ears = Path()
        ..moveTo(29, 34)
        ..lineTo(30, 14)
        ..lineTo(45, 25)
        ..moveTo(71, 34)
        ..lineTo(70, 14)
        ..lineTo(55, 25);
      canvas.drawPath(ears, fur..style = PaintingStyle.fill);
      canvas.drawPath(ears, stroke);
      canvas.drawCircle(const Offset(50, 45), 23, fur);
      canvas.drawCircle(const Offset(50, 45), 23, stroke);
      // 墨镜是橘猫的潮流符号。
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(33, 39, 15, 11),
          const Radius.circular(4),
        ),
        dark,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(52, 39, 15, 11),
          const Radius.circular(4),
        ),
        dark,
      );
      canvas.drawLine(const Offset(48, 43), const Offset(52, 43), stroke);
      canvas.drawPath(
        Path()
          ..moveTo(44, 55)
          ..quadraticBezierTo(50, 60, 56, 55),
        stroke,
      );
    } else {
      final fur = Paint()..color = const Color(0xFFF2E4D8);
      for (final side in <double>[-1, 1]) {
        final ear = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(50 + side * 12, 18),
            width: 12,
            height: 30,
          ),
          const Radius.circular(6),
        );
        canvas.drawRRect(ear, fur);
        canvas.drawRRect(ear, stroke);
      }
      canvas.drawCircle(const Offset(50, 45), 23, fur);
      canvas.drawCircle(const Offset(50, 45), 23, stroke);
      canvas.drawCircle(const Offset(42, 45), 2.5, dark);
      canvas.drawCircle(const Offset(58, 45), 2.5, dark);
      canvas.drawPath(
        Path()
          ..moveTo(43, 54)
          ..quadraticBezierTo(50, 62, 57, 54),
        stroke,
      );
      // 脸颊爱心贴纸。
      final heart = Path()
        ..moveTo(68, 55)
        ..cubicTo(64, 51, 61, 55, 68, 61)
        ..cubicTo(75, 55, 72, 51, 68, 55);
      canvas.drawPath(heart, Paint()..color = const Color(0xFFFF8E9B));
      canvas.drawPath(heart, stroke..strokeWidth = 1.8);
    }

    _drawSpark(canvas, const Offset(82, 20), const Color(0xFFFFE27A), stroke);
  }

  /// 绘制贴纸右上角的四角星。
  void _drawSpark(Canvas canvas, Offset center, Color color, Paint stroke) {
    final path = Path()
      ..moveTo(center.dx, center.dy - 8)
      ..quadraticBezierTo(
        center.dx + 2,
        center.dy - 2,
        center.dx + 8,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx + 2,
        center.dy + 2,
        center.dx,
        center.dy + 8,
      )
      ..quadraticBezierTo(
        center.dx - 2,
        center.dy + 2,
        center.dx - 8,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx - 2,
        center.dy - 2,
        center.dx,
        center.dy - 8,
      )
      ..close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, stroke..strokeWidth = 2);
  }

  /// 几何积木：用圆、圆角矩形和三角形组成现代科技感角色。
  void _drawGeometric(Canvas canvas, int type) {
    if (type == 0) {
      _drawRobot(canvas);
    } else if (type == 1) {
      _drawGeometryFox(canvas);
    } else {
      _drawGeometryCat(canvas);
    }
  }

  /// 几何机器人：深色屏幕脸、蓝色耳机和琥珀天线。
  void _drawRobot(Canvas canvas) {
    const blue = Color(0xFF2F5BEA);
    const ink = Color(0xFF20242A);
    const amber = Color(0xFFFFE27A);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(29, 72, 42, 28),
        const Radius.circular(12),
      ),
      Paint()..color = blue,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(27, 24, 46, 43),
        const Radius.circular(16),
      ),
      Paint()..color = Colors.white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(33, 31, 34, 28),
        const Radius.circular(10),
      ),
      Paint()..color = ink,
    );
    canvas.drawCircle(const Offset(43, 44), 3, Paint()..color = amber);
    canvas.drawCircle(const Offset(57, 44), 3, Paint()..color = amber);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(45, 52, 10, 3),
        const Radius.circular(1.5),
      ),
      Paint()..color = Colors.white,
    );
    canvas.drawLine(
      const Offset(50, 24),
      const Offset(50, 15),
      Paint()
        ..color = ink
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(const Offset(50, 13), 4.5, Paint()..color = amber);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(22, 38, 7, 16),
        const Radius.circular(3.5),
      ),
      Paint()..color = blue,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(71, 38, 7, 16),
        const Radius.circular(3.5),
      ),
      Paint()..color = blue,
    );
  }

  /// 几何狐狸：三角耳、圆形脸和多边形浅色脸颊。
  void _drawGeometryFox(Canvas canvas) {
    const orange = Color(0xFFDF7C36);
    const cream = Color(0xFFFFF2DE);
    const ink = Color(0xFF4D2D1D);
    canvas.drawCircle(
      const Offset(50, 83),
      23,
      Paint()..color = const Color(0xFFC35A2E),
    );
    canvas.drawPath(
      Path()
        ..moveTo(26, 37)
        ..lineTo(29, 12)
        ..lineTo(47, 27)
        ..close(),
      Paint()..color = orange,
    );
    canvas.drawPath(
      Path()
        ..moveTo(74, 37)
        ..lineTo(71, 12)
        ..lineTo(53, 27)
        ..close(),
      Paint()..color = orange,
    );
    canvas.drawCircle(const Offset(50, 45), 25, Paint()..color = orange);
    final cheeks = Path()
      ..moveTo(29, 47)
      ..lineTo(50, 65)
      ..lineTo(71, 47)
      ..lineTo(61, 43)
      ..lineTo(50, 51)
      ..lineTo(39, 43)
      ..close();
    canvas.drawPath(cheeks, Paint()..color = cream);
    canvas.drawCircle(const Offset(42, 42), 2.6, Paint()..color = ink);
    canvas.drawCircle(const Offset(58, 42), 2.6, Paint()..color = ink);
    canvas.drawTriangle(
      const Offset(50, 50),
      const Offset(46.5, 53),
      const Offset(53.5, 53),
      Paint()..color = ink,
    );
  }

  /// 几何星球猫：圆形头盔、三角耳和轨道线，偏抽象科技风。
  void _drawGeometryCat(Canvas canvas) {
    const blue = Color(0xFF355C9B);
    const ink = Color(0xFF20262A);
    const amber = Color(0xFFFFE27A);
    final orbit = Paint()
      ..color = blue.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.save();
    canvas.translate(50, 47);
    canvas.rotate(-0.28);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 76, height: 30),
      orbit,
    );
    canvas.restore();

    canvas.drawPath(
      Path()
        ..moveTo(31, 34)
        ..lineTo(33, 15)
        ..lineTo(46, 26)
        ..close(),
      Paint()..color = ink,
    );
    canvas.drawPath(
      Path()
        ..moveTo(69, 34)
        ..lineTo(67, 15)
        ..lineTo(54, 26)
        ..close(),
      Paint()..color = ink,
    );
    canvas.drawCircle(const Offset(50, 45), 23, Paint()..color = Colors.white);
    canvas.drawCircle(const Offset(42, 44), 3, Paint()..color = blue);
    canvas.drawCircle(const Offset(58, 44), 3, Paint()..color = blue);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(45, 53, 10, 3),
        const Radius.circular(1.5),
      ),
      Paint()..color = ink,
    );
    canvas.drawCircle(const Offset(78, 24), 4, Paint()..color = amber);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(31, 75, 38, 24),
        const Radius.circular(10),
      ),
      Paint()..color = blue,
    );
  }

  /// 编号未变时不重绘。
  @override
  bool shouldRepaint(covariant AlternativeAvatarPainter oldDelegate) =>
      oldDelegate.index != index;
}

/// Canvas 没有直接三角形 API，用路径补充一个便捷方法。
extension on Canvas {
  /// 绘制由三个顶点组成的实心三角形。
  void drawTriangle(Offset a, Offset b, Offset c, Paint paint) {
    drawPath(
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..close(),
      paint,
    );
  }
}
