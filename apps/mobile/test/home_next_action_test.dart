/// 首页建议执行、曝光去重、反馈与完成归因测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/data/local/app_preferences.dart';
import 'package:xuewei_mobile/data/remote/analytics_repository.dart';
import 'package:xuewei_mobile/domain/experiment.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/repositories.dart';
import 'package:xuewei_mobile/features/assistant/home_next_action_card.dart';
import 'package:xuewei_mobile/features/assistant/next_action_controller.dart';
import 'package:xuewei_mobile/features/assistant/next_actions.dart';
import 'package:xuewei_mobile/features/assistant/suggestion_analytics.dart';

/// 记录测试期间产生的埋点，不发起网络请求。
class FakeAnalyticsRepository implements AnalyticsRepository {
  final List<({String name, Map<String, Object?> props})> events =
      <({String name, Map<String, Object?> props})>[];
  int flushCount = 0;

  @override
  Future<void> track(
    String name, {
    Map<String, Object?> props = const {},
  }) async {
    events.add((name: name, props: Map<String, Object?>.from(props)));
  }

  @override
  Future<void> flush() async {
    flushCount += 1;
  }

  /// 按事件名筛选属性，便于断言漏斗各步骤。
  List<Map<String, Object?>> propsFor(String name) => events
      .where((event) => event.name == name)
      .map((event) => event.props)
      .toList();
}

/// 只实现首页完成操作所需的待办仓库，其余方法显式返回空结果。
class FakeDdlRepository implements DdlRepository {
  int toggleCalls = 0;
  final List<String> toggledIds = <String>[];

  @override
  Future<Ddl> toggleDone(String id, {bool? currentlyDone}) async {
    toggleCalls += 1;
    toggledIds.add(id);
    return Ddl(
      id: id,
      title: '高数作业',
      courseId: 'course-1',
      priority: DdlPriority.hard,
      status: DdlStatus.done,
    );
  }

  @override
  Future<List<Ddl>> all() async => const <Ddl>[];

  @override
  Future<List<Ddl>> today(DateTime now) async => const <Ddl>[];

  @override
  Future<Ddl> getById(String id) async => Ddl(
    id: id,
    title: '高数作业',
    courseId: 'course-1',
    priority: DdlPriority.hard,
  );

  @override
  Future<Ddl> add(Ddl ddl) async => ddl;

  @override
  Future<Ddl> update(
    String id, {
    String? title,
    DateTime? dueAt,
    String? courseId,
    DdlPriority? priority,
  }) async => throw UnimplementedError();

  @override
  Future<Ddl> postpone(String id, DateTime dueAt, {String? reason}) async =>
      throw UnimplementedError();

  @override
  Future<void> delete(String id) async {}
}

/// 构造一条与真实待办关联的首页建议。
AssistantNextAction buildAction(Ddl todo) => AssistantNextAction(
  id: 'ddl_urgent',
  kind: 'ddl',
  targetId: todo.id,
  todo: todo,
  quickActions: const <String>['breakdown', 'focus', 'plan', 'complete'],
  label: '先拆解最近的截止任务',
  question: '帮我拆解这项任务',
  route: '/todos?ddl=${todo.id}',
);

/// 构造测试待办。
Ddl buildTodo({String id = 'ddl-secret-1'}) => Ddl(
  id: id,
  title: '不应进入埋点的作业标题',
  dueAt: DateTime(2026, 12, 8, 20),
  courseId: 'course-1',
  priority: DdlPriority.hard,
);

/// 初始化带本地偏好的 Provider 测试环境。
Future<AppPreferences> buildPreferences() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  return AppPreferences(await SharedPreferences.getInstance());
}

void main() {
  test('匿名目标键稳定、区分资源，且不包含原始 ID', () {
    final first = analyticsTargetKey('ddl', 'ddl-secret-1');
    final repeated = analyticsTargetKey('ddl', 'ddl-secret-1');
    final other = analyticsTargetKey('ddl', 'ddl-secret-2');
    final otherKind = analyticsTargetKey('notice', 'ddl-secret-1');

    expect(first, repeated);
    expect(first, isNot(other));
    expect(first, isNot(otherKind));
    expect(first, startsWith('ddl:'));
    expect(first, isNot(contains('ddl-secret-1')));
    expect(analyticsTargetKey('class', null), 'class');
  });

  test('曝光追踪按目标和分组去重，重置后可再次记录', () {
    final tracker = SuggestionExposureTracker();
    final key = analyticsTargetKey('ddl', 'ddl-1');

    expect(tracker.shouldReport(key, 'a'), isTrue);
    expect(tracker.shouldReport(key, 'a'), isFalse);
    expect(tracker.shouldReport(key, 'b'), isTrue);
    tracker.reset();
    expect(tracker.shouldReport(key, 'a'), isTrue);
  });

  testWidgets('首页卡只曝光一次，取消完成不写转化，确认后才上报完成', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await buildPreferences();
    final analytics = FakeAnalyticsRepository();
    final ddlRepository = FakeDdlRepository();
    final todo = buildTodo();
    final action = buildAction(todo);

    Widget buildCard() => ProviderScope(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        analyticsRepositoryProvider.overrideWithValue(analytics),
        ddlRepositoryProvider.overrideWithValue(ddlRepository),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: HomeNextActionCard(action: action),
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildCard());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(analytics.propsFor('briefing_view'), hasLength(1));
    final exposure = analytics.propsFor('briefing_view').single;
    expect(exposure['surface'], 'home_next');
    expect(exposure['suggestion_type'], 'ddl');
    expect(exposure['variant'], 'a');
    expect(exposure['experiment_key'], kMobileHomeExperimentKey);
    expect(exposure['source'], 'manual_local');
    expect(exposure['target_key'], isNot(contains(todo.id)));
    expect(analytics.events.toString(), isNot(contains(todo.title)));

    // 首页卡销毁后重新创建，也应通过本机日期去重避免重复曝光。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(buildCard());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(analytics.propsFor('briefing_view'), hasLength(1));

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('确认这项任务已经完成？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(ddlRepository.toggleCalls, 0);
    expect(analytics.propsFor('ddl_complete'), isEmpty);
    expect(
      analytics
          .propsFor('briefing_action')
          .singleWhere((props) => props['operation'] == 'complete')['result'],
      'cancelled',
    );

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认完成'));
    await tester.pumpAndSettle();

    expect(ddlRepository.toggleCalls, 1);
    expect(ddlRepository.toggledIds.single, todo.id);
    expect(analytics.propsFor('ddl_complete'), hasLength(1));
    final completion = analytics.propsFor('ddl_complete').single;
    expect(completion['operation'], 'quick_complete');
    expect(completion['source'], 'manual_local');
    expect(completion['experiment_key'], kMobileHomeExperimentKey);
    expect(completion['entry_source'], 'home_next');
    expect(
      analytics
          .propsFor('briefing_action')
          .where(
            (props) =>
                props['operation'] == 'complete' &&
                props['result'] == 'success',
          ),
      hasLength(1),
    );
  });

  testWidgets('有用与减少此类只记录受控反馈，并持久化屏蔽类型', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await buildPreferences();
    final analytics = FakeAnalyticsRepository();
    final todo = buildTodo();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          analyticsRepositoryProvider.overrideWithValue(analytics),
          ddlRepositoryProvider.overrideWithValue(FakeDdlRepository()),
        ],
        child: MaterialApp(
          home: Scaffold(body: HomeNextActionCard(action: buildAction(todo))),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('这条建议有用'));
    await tester.pump();
    await tester.tap(find.byTooltip('减少此类建议'));
    await tester.pump();

    expect(prefs.mutedSuggestionKinds, contains('ddl'));
    expect(
      analytics
          .propsFor('briefing_action')
          .any((props) => props['operation'] == 'feedback_useful'),
      isTrue,
    );
    expect(
      analytics
          .propsFor('briefing_action')
          .any((props) => props['operation'] == 'feedback_less'),
      isTrue,
    );
  });

  testWidgets('从首页进入待办后，仅匹配的新完成操作归因一次', (tester) async {
    final prefs = await buildPreferences();
    final analytics = FakeAnalyticsRepository();
    final todo = buildTodo();
    final action = buildAction(todo);
    late WidgetRef ref;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          analyticsRepositoryProvider.overrideWithValue(analytics),
        ],
        child: Consumer(
          builder: (context, widgetRef, child) {
            ref = widgetRef;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    // 未建立首页来源时不归因。
    expect(
      await reportDdlCompletionFromHome(ref, ddlId: todo.id, wasDone: false),
      isFalse,
    );

    rememberHomeCompletionTarget(ref, action);
    expect(
      await reportDdlCompletionFromHome(ref, ddlId: todo.id, wasDone: true),
      isFalse,
    );
    expect(analytics.propsFor('ddl_complete'), isEmpty);

    // 取消原有完成状态不是“新完成”，随后真正完成仍可归因。
    expect(
      await reportDdlCompletionFromHome(ref, ddlId: todo.id, wasDone: false),
      isTrue,
    );
    expect(
      await reportDdlCompletionFromHome(ref, ddlId: todo.id, wasDone: false),
      isFalse,
    );
    expect(analytics.propsFor('ddl_complete'), hasLength(1));
    final completion = analytics.propsFor('ddl_complete').single;
    expect(completion['operation'], 'open_original');
    expect(completion['source'], 'manual_local');
    expect(completion['experiment_key'], kMobileHomeExperimentKey);
    expect(
      analytics.propsFor('ddl_complete').single['target_key'],
      analyticsTargetKey('ddl', todo.id),
    );
  });

  testWidgets('不同待办不能继承上一条首页建议的完成归因', (tester) async {
    final prefs = await buildPreferences();
    final analytics = FakeAnalyticsRepository();
    late WidgetRef ref;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          analyticsRepositoryProvider.overrideWithValue(analytics),
        ],
        child: Consumer(
          builder: (context, widgetRef, child) {
            ref = widgetRef;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    rememberHomeCompletionTarget(ref, buildAction(buildTodo(id: 'ddl-1')));
    expect(
      await reportDdlCompletionFromHome(ref, ddlId: 'ddl-2', wasDone: false),
      isFalse,
    );
    expect(analytics.propsFor('ddl_complete'), isEmpty);
  });
}
