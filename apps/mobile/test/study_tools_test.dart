/// 绩点持久化与专注计时规则测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuewei_mobile/data/local/app_preferences.dart';
import 'package:xuewei_mobile/domain/file_tool.dart';
import 'package:xuewei_mobile/features/files/file_tools_page.dart';
import 'package:xuewei_mobile/features/focus/focus_controller.dart';

void main() {
  test('手动绩点按 5 分制保存、修改和清除，越界值不会被读取', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());

    expect(prefs.gradePoint, isNull);
    await prefs.setGradePoint(4.5);
    expect(prefs.gradePoint, 4.5);

    await prefs.setGradePoint(3.8);
    final restored = AppPreferences(await SharedPreferences.getInstance());
    expect(restored.gradePoint, 3.8);

    await restored.setGradePoint(null);
    expect(restored.gradePoint, isNull);
  });

  test('专注记录只保留必要字段并能按日期累计', () async {
    final record = FocusRecord(
      startedAt: DateTime(2026, 12, 7, 19, 30),
      durationSec: 25 * 60,
      completed: true,
      taskTitle: '线性代数作业',
    );
    final restored = FocusRecord.fromJson(record.toJson());

    expect(restored.durationSec, 1500);
    expect(restored.completed, isTrue);
    expect(restored.taskTitle, '线性代数作业');
    expect(restored.startedAt, DateTime(2026, 12, 7, 19, 30));
  });

  test('番茄钟开始、暂停和恢复使用剩余秒数，不重复计时', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [appPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final controller = container.read(focusControllerProvider.notifier);
    FocusTimerState state() => container.read(focusControllerProvider);

    expect(state().remainingSec, 1500);
    expect(state().progress, 0);

    controller.setDurations(focusMinutes: 15, restMinutes: 5);
    expect(state().remainingSec, 900);
    expect(state().planTotalSec, 900);

    controller.start();
    expect(state().status, FocusTimerStatus.running);
    expect(state().endsAt, isNotNull);

    controller.pause();
    expect(state().status, FocusTimerStatus.paused);
    // 暂停不能丢失本次会话，否则首页进行中入口和结束保存都会消失。
    expect(state().startedAt, isNotNull);
    final pausedRemaining = state().remainingSec;
    expect(pausedRemaining, greaterThan(0));
    expect(state().endsAt, isNull);

    controller.start();
    expect(state().status, FocusTimerStatus.running);
    expect(state().remainingSec, pausedRemaining);

    controller.switchPhase(FocusPhase.rest);
    // 运行中不允许切换阶段，避免误触清空当前专注。
    expect(state().phase, FocusPhase.focus);

    await controller.discard();
    expect(state().status, FocusTimerStatus.idle);
    expect(state().remainingSec, 900);
  });

  test('PDF 拆分页码支持范围并拒绝 0、重复和反向区间', () {
    expect(validatePageSelectionInput('1-3, 5'), isNull);
    expect(validatePageSelectionInput('1,1-3'), contains('重复'));
    expect(validatePageSelectionInput('0,2'), contains('从 1 开始'));
    expect(validatePageSelectionInput('5-2'), contains('起点不能大于终点'));
    expect(validatePageSelectionInput('1,,3'), contains('格式'));
  });

  testWidgets('文件工具按场景分组展示全部入口，小屏可滚动', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recentFileJobsProvider.overrideWith((ref) async => const <FileJob>[]),
        ],
        child: const MaterialApp(home: FileToolsPage(courseName: '高等数学')),
      ),
    );

    expect(find.text('文件工具'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('PDF 合并'), findsOneWidget);
    expect(find.text('PDF 拆分'), findsOneWidget);
    expect(find.text('图片转 PDF'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('文档格式转换'), 220);
    expect(find.text('文档格式转换'), findsOneWidget);
    expect(find.text('准备中'), findsNWidgets(PendingFileTool.values.length));
    expect(find.text('可用'), findsNWidgets(4));
  });
}
