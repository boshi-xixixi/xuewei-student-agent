/// 周报模型、目标交互和按周请求测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/data/remote/weekly_review_repository.dart';
import 'package:xuewei_mobile/domain/weekly_review.dart';
import 'package:xuewei_mobile/features/profile/weekly_review_page.dart';

/// 内存周报仓库，记录请求周和保存参数。
class FakeWeeklyReviewRepository implements WeeklyReviewRepository {
  WeeklyReport reportValue = const WeeklyReport(
    weekStart: '2026-12-07',
    weekEnd: '2026-12-13',
    completedDdls: 3,
    postponedDdls: 1,
    overdueDdls: 0,
    focusMinutes: 75,
    focusSessions: 3,
    reviewCount: 4,
    reviewAccuracy: 0.75,
    wrongAdded: 2,
    goodAdded: 1,
    summary: '本周完成 3 项待办，专注 75 分钟，复习 4 次。',
  );

  WeeklyGoals goalsValue = WeeklyGoals(
    weekStart: '2026-12-07',
    weekEnd: '2026-12-13',
    confirmedAt: null,
    reflection: '',
    goals: <WeeklyGoal>[
      WeeklyGoal(
        id: 'focus-1',
        type: 'focus_minutes',
        title: '本周专注 100 分钟',
        target: 100,
        done: false,
        current: 75,
        completed: false,
        progress: 0.75,
      ),
    ],
    completedCount: 0,
    totalCount: 1,
  );

  final List<String> requestedWeeks = <String>[];
  final List<({String week, bool confirmed, String reflection, int goals})> saves =
      <({String week, bool confirmed, String reflection, int goals})>[];

  @override
  Future<WeeklyReport> report(String weekStart) async {
    requestedWeeks.add('report:$weekStart');
    return reportValue;
  }

  @override
  Future<WeeklyGoals> goals(String weekStart) async {
    requestedWeeks.add('goals:$weekStart');
    return goalsValue;
  }

  @override
  Future<WeeklyGoals> saveGoals(
    String weekStart, {
    required List<WeeklyGoal> goals,
    required bool confirmed,
    required String reflection,
  }) async {
    saves.add((
      week: weekStart,
      confirmed: confirmed,
      reflection: reflection,
      goals: goals.length,
    ));
    goalsValue = WeeklyGoals(
      weekStart: weekStart,
      weekEnd: goalsValue.weekEnd,
      confirmedAt: confirmed ? '2026-12-08T08:00:00Z' : goalsValue.confirmedAt,
      reflection: reflection,
      goals: goals,
      completedCount: goals.where((goal) => goal.completed).length,
      totalCount: goals.length,
    );
    return goalsValue;
  }
}

void main() {
  test('周报和目标 JSON 正确映射真实统计与进度', () {
    final report = WeeklyReport.fromJson(<String, dynamic>{
      'week_start': '2026-12-07',
      'week_end': '2026-12-13',
      'ddl': {'completed': 2, 'postponed': 0, 'overdue': 1},
      'focus': {'focus_seconds': 1500, 'sessions': 1},
      'review': {'reviews': 3, 'accuracy': 0.6667},
      'questions': {'wrong_added': 4, 'good_added': 1},
      'summary': '测试汇总',
    });
    expect(report.focusMinutes, 25);
    expect(report.completedDdls, 2);
    expect(report.reviewAccuracy, 0.6667);

    final goal = WeeklyGoal.fromJson(<String, dynamic>{
      'id': 'ddl',
      'type': 'ddl_completed',
      'title': '完成 3 项',
      'target': 3,
      'current': 2,
      'completed': false,
      'progress': 0.666,
    });
    expect(goal.isCustom, isFalse);
    expect(goal.current, 2);
    expect(goal.toSaveJson()['target'], 3);
  });

  testWidgets('展示真实周报和目标进度，可添加并确认自定义目标', (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeWeeklyReviewRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [weeklyReviewRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(
          home: WeeklyReviewPage(initialWeekStart: '2026-12-09'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('本周复盘'), findsOneWidget);
    expect(find.text('75'), findsNWidgets(2));
    expect(find.text('本周专注 100 分钟'), findsOneWidget);
    expect(find.text('真实进度 75/100'), findsOneWidget);
    expect(repository.requestedWeeks, contains('report:2026-12-07'));

    await tester.tap(find.text('添加目标'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义目标'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '整理高数错题');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('整理高数错题'), findsOneWidget);
    expect(repository.saves, isEmpty);

    await tester.tap(find.text('确认本周目标'));
    await tester.pumpAndSettle();
    expect(repository.saves, hasLength(1));
    expect(repository.saves.single.confirmed, isTrue);
    expect(repository.saves.single.goals, 2);
    expect(repository.saves.single.week, '2026-12-07');
  });

  testWidgets('自定义目标勾选后保存，复盘文本一并提交', (tester) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeWeeklyReviewRepository()
      ..goalsValue = WeeklyGoals(
        weekStart: '2026-12-07',
        weekEnd: '2026-12-13',
        confirmedAt: '2026-12-08T08:00:00Z',
        reflection: '',
        goals: <WeeklyGoal>[WeeklyGoal.custom(id: 'c1', title: '整理错题')],
        completedCount: 0,
        totalCount: 1,
      );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [weeklyReviewRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(
          home: WeeklyReviewPage(initialWeekStart: '2026-12-07'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '下周先完成最重要的一项');
    await tester.tap(find.text('保存本周进度'));
    await tester.pumpAndSettle();

    expect(repository.saves.single.confirmed, isTrue);
    expect(repository.saves.single.reflection, '下周先完成最重要的一项');
  });

  testWidgets('删除目标后保存会同步整份列表', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeWeeklyReviewRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [weeklyReviewRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(
          home: WeeklyReviewPage(initialWeekStart: '2026-12-07'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('删除这项目标'));
    await tester.pump();
    expect(find.text('本周专注 100 分钟'), findsNothing);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(repository.saves, hasLength(1));
    expect(repository.saves.single.goals, 0);
    expect(repository.saves.single.confirmed, isFalse);
  });
}
