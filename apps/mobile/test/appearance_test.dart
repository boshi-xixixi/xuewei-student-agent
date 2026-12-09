/// 外观偏好与按钮加载态测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuewei_mobile/core/widgets/buttons.dart';
import 'package:xuewei_mobile/data/local/app_preferences.dart';

void main() {
  test('主题默认跟随系统，选择深色后重启仍然保留', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [appPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(themeModeProvider), AppThemeMode.system);
    await container.read(themeModeProvider.notifier).setMode(AppThemeMode.dark);
    expect(container.read(themeModeProvider), AppThemeMode.dark);
    expect(prefs.themeMode, AppThemeMode.dark);

    final restored = AppPreferences(await SharedPreferences.getInstance());
    expect(restored.themeMode, AppThemeMode.dark);

    await container
        .read(themeModeProvider.notifier)
        .setMode(AppThemeMode.light);
    expect(prefs.themeMode, AppThemeMode.light);
  });

  test('定时主题支持白天/夜晚边界、跨夜区间和默认时间', () {
    expect(ThemeScheduleDefaults.lightStart, 7 * 60);
    expect(ThemeScheduleDefaults.darkStart, 19 * 60);

    const schedule = ThemeSchedule(lightStart: 7 * 60, darkStart: 19 * 60);
    Brightness at(int hour, [int minute = 0]) =>
        schedule.brightnessAt(DateTime(2026, 12, 5, hour, minute));

    expect(at(6, 59), Brightness.dark);
    expect(at(7), Brightness.light);
    expect(at(12), Brightness.light);
    expect(at(18, 59), Brightness.light);
    expect(at(19), Brightness.dark);
    expect(at(23), Brightness.dark);

    const overnight = ThemeSchedule(lightStart: 22 * 60, darkStart: 8 * 60);
    expect(overnight.brightnessAt(DateTime(2026, 12, 5, 23)), Brightness.light);
    expect(
      overnight.brightnessAt(DateTime(2026, 12, 5, 7, 59)),
      Brightness.light,
    );
    expect(overnight.brightnessAt(DateTime(2026, 12, 5, 8)), Brightness.dark);
    expect(
      overnight.brightnessAt(DateTime(2026, 12, 5, 21, 59)),
      Brightness.dark,
    );
  });

  test('定时模式与自定义时间可持久化恢复', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [appPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    await container
        .read(themeModeProvider.notifier)
        .setMode(AppThemeMode.scheduled);
    await container
        .read(themeScheduleProvider.notifier)
        .setTimes(lightStart: 6 * 60 + 30, darkStart: 21 * 60 + 15);

    expect(prefs.themeMode, AppThemeMode.scheduled);
    expect(prefs.themeLightStart, 390);
    expect(prefs.themeDarkStart, 1275);

    final restored = AppPreferences(await SharedPreferences.getInstance());
    expect(restored.themeMode, AppThemeMode.scheduled);
    expect(restored.themeLightStart, 390);
    expect(restored.themeDarkStart, 1275);
  });

  testWidgets('按钮提交中显示进度且不会重复触发', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrimaryButton(
            label: '正在保存',
            loading: true,
            onTap: () => taps++,
          ),
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(PrimaryButton));
    expect(taps, 0);
  });
}
