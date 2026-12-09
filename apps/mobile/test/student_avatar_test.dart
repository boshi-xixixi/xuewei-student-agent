/// 学生内置头像的组件渲染测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuewei_mobile/core/widgets/brand_avatar.dart';
import 'package:xuewei_mobile/core/theme/app_theme.dart';
import 'package:xuewei_mobile/data/local/app_preferences.dart';

void main() {
  testWidgets('三十六款学生头像均可绘制，并保留选中状态', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Wrap(
            children: <Widget>[
              for (
                var index = 0;
                index < AppPreferences.avatarStyleCount;
                index++
              )
                StudentAvatar(index: index, size: 72, selected: index == 35),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(StudentAvatar), findsNWidgets(36));
    expect(tester.takeException(), isNull);

    final selected = tester.widget<StudentAvatar>(
      find.byType(StudentAvatar).last,
    );
    expect(selected.selected, isTrue);
  });

  testWidgets('小屏头像选择面板可滚动并选择第三十六款', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [appPreferencesProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) => MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (pageContext) => CurrentUserAvatar(
                  onTap: () => showAvatarPickerSheet(pageContext, ref),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(CurrentUserAvatar));
    await tester.pumpAndSettle();
    expect(find.text('三十六款头像，六种画风；选择后保存在这台手机。'), findsOneWidget);
    expect(find.text('人物'), findsOneWidget);
    expect(find.text('动物'), findsOneWidget);
    expect(find.text('极简线条'), findsOneWidget);
    expect(find.text('像素校园'), findsOneWidget);
    expect(find.text('潮流贴纸'), findsOneWidget);
    expect(find.text('几何积木'), findsOneWidget);
    expect(find.byType(StudentAvatar), findsNWidgets(37));

    // 连续向上滚动，让最后一个风格分组的星球猫进入小屏可视区域。
    final scrollable = find.byType(SingleChildScrollView).last;
    for (var i = 0; i < 5; i++) {
      await tester.drag(scrollable, const Offset(0, -560));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.bySemanticsLabel('几何头像 星球猫'));
    await tester.pumpAndSettle();

    expect(container.read(avatarStyleProvider), 35);
    expect(preferences.avatarStyleIndex, 35);
    expect(find.text('几何积木'), findsNothing);
  });
}
