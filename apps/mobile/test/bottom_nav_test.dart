/// 底部导航与本地显示偏好测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuewei_mobile/core/widgets/bottom_nav.dart';
import 'package:xuewei_mobile/core/widgets/buttons.dart';
import 'package:xuewei_mobile/data/local/app_preferences.dart';

/// 构建带学委主题的测试页面
Widget _app({required bool hideLabels}) {
  return MaterialApp(
    theme: ThemeData(brightness: Brightness.light),
    home: Scaffold(
      bottomNavigationBar: XueweiBottomNav(
        current: NavTab.assistant,
        hideLabels: hideLabels,
        onChanged: (_) {},
      ),
    ),
  );
}

void main() {
  testWidgets('默认显示五项文字，隐藏后只保留图标', (tester) async {
    await tester.pumpWidget(_app(hideLabels: false));
    expect(find.text('学委'), findsOneWidget);
    expect(find.text('课程'), findsOneWidget);
    expect(find.text('录音'), findsOneWidget);
    expect(find.text('待办'), findsOneWidget);
    expect(find.text('通知'), findsOneWidget);

    await tester.pumpWidget(_app(hideLabels: true));
    await tester.pump();
    expect(find.text('学委'), findsNothing);
    expect(find.text('课程'), findsNothing);
    expect(find.text('录音'), findsNothing);
    expect(find.text('待办'), findsNothing);
    expect(find.text('通知'), findsNothing);
    expect(find.byType(Tooltip), findsNWidgets(5));
  });

  testWidgets('录音入口为中央 56dp 凸起圆钮，并保留文字', (tester) async {
    await tester.pumpWidget(_app(hideLabels: false));

    final recordLabel = find.text('录音');
    expect(recordLabel, findsOneWidget);
    final recordStack = tester.widget<Stack>(
      find
          .descendant(
            of: find
                .ancestor(of: recordLabel, matching: find.byType(Semantics))
                .first,
            matching: find.byType(Stack),
          )
          .first,
    );
    expect(recordStack.clipBehavior, Clip.none);

    final micContainer = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.ancestor(of: recordLabel, matching: find.byType(Pressable)),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(micContainer.constraints?.maxWidth, 56);
    expect(micContainer.constraints?.maxHeight, 56);
  });

  test('三十六款头像支持扩展风格编号、重启恢复和越界回退', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [appPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(AppPreferences.avatarStyleCount, 36);
    expect(AppPreferences.animalAvatarStart, 12);
    expect(AppPreferences.alternativeAvatarStart, 24);
    expect(container.read(avatarStyleProvider), 0);

    // 旧的人物、动物编号必须保持原含义，扩展风格从 24 开始。
    await container.read(avatarStyleProvider.notifier).select(11);
    expect(container.read(avatarStyleProvider), 11);
    expect(prefs.avatarStyleIndex, 11);

    await container.read(avatarStyleProvider.notifier).select(23);
    expect(container.read(avatarStyleProvider), 23);
    expect(prefs.avatarStyleIndex, 23);

    await container.read(avatarStyleProvider.notifier).select(35);
    expect(container.read(avatarStyleProvider), 35);
    expect(prefs.avatarStyleIndex, 35);

    final restored = AppPreferences(await SharedPreferences.getInstance());
    expect(restored.avatarStyleIndex, 35);
    await restored.setAvatarStyleIndex(99);
    expect(restored.avatarStyleIndex, 0);
  });

  test('隐藏文字偏好写入本地并可在下次启动恢复', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [appPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(hideNavLabelsProvider), isFalse);
    await container.read(hideNavLabelsProvider.notifier).setHidden(true);
    expect(container.read(hideNavLabelsProvider), isTrue);
    expect(prefs.hideNavLabels, isTrue);

    final restored = AppPreferences(await SharedPreferences.getInstance());
    expect(restored.hideNavLabels, isTrue);

    await container.read(hideNavLabelsProvider.notifier).setHidden(false);
    expect(prefs.hideNavLabels, isFalse);
  });
}
