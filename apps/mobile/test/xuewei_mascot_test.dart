/// 学委表情动效的组件测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/theme/app_theme.dart';
import 'package:xuewei_mobile/core/widgets/brand_avatar.dart';

/// 构建带学委主题的测试页面，并允许覆写系统无障碍媒体信息。
Widget _app({
  XueweiMascotMood mood = XueweiMascotMood.idle,
  VoidCallback? onTap,
  bool animated = true,
  MediaQueryData? mediaQuery,
}) {
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: MediaQuery(
        data: mediaQuery ?? const MediaQueryData(),
        child: Center(
          child: XueweiMascotAvatar(
            size: 96,
            mood: mood,
            animated: animated,
            onTap: onTap,
          ),
        ),
      ),
    ),
  );
}

/// 返回学委当前实际使用的本地表情资源路径。
String _expressionAsset(String expression) {
  return 'assets/brand/xuewei-$expression.webp';
}

void main() {
  testWidgets('不同情绪使用对应本地表情，点击触发回调', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(onTap: () => taps++));

    expect(find.image(AssetImage(_expressionAsset('default'))), findsOneWidget);

    await tester.tap(find.byType(XueweiMascotAvatar));
    expect(taps, 1);

    await tester.pumpWidget(_app(mood: XueweiMascotMood.thinking));
    await tester.pump();
    expect(find.image(AssetImage(_expressionAsset('strict'))), findsOneWidget);

    await tester.pumpWidget(_app(mood: XueweiMascotMood.happy));
    await tester.pump();
    expect(find.image(AssetImage(_expressionAsset('done'))), findsOneWidget);

    await tester.pumpWidget(_app(mood: XueweiMascotMood.concerned));
    await tester.pump();
    expect(find.image(AssetImage(_expressionAsset('anxious'))), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('系统减少动态效果时保持静止且不显示循环位移', (tester) async {
    const reduced = MediaQueryData(disableAnimations: true);
    await tester.pumpWidget(
      _app(mood: XueweiMascotMood.idle, mediaQuery: reduced),
    );
    await tester.pump();

    final before = tester.getTopLeft(find.byType(Image));
    // 待机计时器在 4 秒后启动；推进到呼吸中段，确认仍没有位移。
    await tester.pump(const Duration(milliseconds: 4450));
    final after = tester.getTopLeft(find.byType(Image));

    expect(after, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('普通模式会在待机间隔后播放轻微呼吸', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    final before = tester.getTopLeft(find.byType(Image));
    await tester.pump(const Duration(milliseconds: 4000));
    await tester.pump(const Duration(milliseconds: 450));
    final duringBreath = tester.getTopLeft(find.byType(Image));

    expect(duringBreath, isNot(before));
    expect(tester.takeException(), isNull);
  });
}
