/// 考试、成绩汇总解析，以及专注云端事件同步测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/data/local/app_preferences.dart';
import 'package:xuewei_mobile/data/remote/http_study_repository.dart';
import 'package:xuewei_mobile/domain/study_records.dart';
import 'package:xuewei_mobile/features/exams/exams_page.dart';
import 'package:xuewei_mobile/features/focus/focus_controller.dart';
import 'package:xuewei_mobile/features/grades/grades_page.dart';
import 'package:xuewei_mobile/features/review/review_page.dart';
import 'package:xuewei_mobile/features/study/tonight_plan_page.dart';

/// 内存学习记录仓库；只实现测试会触发的方法，其余调用立即暴露失败。
class _FakeStudyRecordRepository implements StudyRecordRepository {
  _FakeStudyRecordRepository({
    this.examsList = const <ExamRecord>[],
    this.gradesList = const <GradeRecord>[],
    this.summary = GradeSummary.empty,
    this.failStart = false,
    this.startDelay = Duration.zero,
  });

  List<ExamRecord> examsList;
  List<GradeRecord> gradesList;
  GradeSummary summary;
  int summaryCalls = 0;
  bool failStart;
  Duration startDelay;
  int startAttempts = 0;
  final List<String> clientSessionIds = <String>[];
  final List<String> events = <String>[];
  String? startedDdlId;
  int? plannedMinutes;
  String? updatedExamId;
  String? updatedExamStatus;
  bool abandonedOnEnd = false;

  /// 返回预置考试列表。
  @override
  Future<List<ExamRecord>> exams({String? courseId}) async => examsList;

  /// 返回预置成绩列表。
  @override
  Future<List<GradeRecord>> grades() async => gradesList;

  /// 返回预置成绩汇总。
  @override
  Future<GradeSummary> gradeSummary() async {
    summaryCalls++;
    return summary;
  }

  /// 记录考试状态修改，便于页面测试断言。
  @override
  Future<ExamRecord> updateExamStatus(String id, String status) async {
    updatedExamId = id;
    updatedExamStatus = status;
    return examsList.first;
  }

  /// 记录开始专注及关联待办；可模拟网络失败。
  @override
  Future<FocusSessionRecord> startFocus({
    required String clientSessionId,
    required int plannedMinutes,
    required DateTime startedAt,
    String? ddlId,
    String? subtaskId,
    String? planItemId,
  }) async {
    startAttempts++;
    clientSessionIds.add(clientSessionId);
    await Future<void>.delayed(startDelay);
    if (failStart) throw StateError('network offline');
    events.add('start');
    startedDdlId = ddlId;
    this.plannedMinutes = plannedMinutes;
    return _session('active');
  }

  /// 记录暂停事件。
  @override
  Future<FocusSessionRecord> pauseFocus(String id, DateTime at) async {
    events.add('pause');
    return _session('paused');
  }

  /// 记录恢复事件。
  @override
  Future<FocusSessionRecord> resumeFocus(String id, DateTime at) async {
    events.add('resume');
    return _session('active');
  }

  /// 记录结束事件及是否放弃。
  @override
  Future<FocusSessionRecord> endFocus(
    String id,
    DateTime at, {
    bool abandoned = false,
  }) async {
    abandonedOnEnd = abandoned;
    events.add(abandoned ? 'end:abandoned' : 'end:completed');
    return _session(abandoned ? 'abandoned' : 'completed');
  }

  /// 云端统计只返回空值，避免失效刷新触发额外网络依赖。
  @override
  Future<FocusStats> todayFocusStats() async =>
      const FocusStats(focusSeconds: 0, sessionCount: 0);

  /// 以下计划与复习方法由新测试 Fake 实现。
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 计划与复习页面使用的可交互内存仓库。
class _FakePlanReviewRepository extends _FakeStudyRecordRepository {
  _FakePlanReviewRepository({this.cards = const <ReviewCard>[]});

  TonightSuggestion suggestion = const TonightSuggestion(
    date: '2026-12-07',
    availableMinutes: 120,
    deferredCount: 1,
    items: <TonightItem>[
      TonightItem(
        ddlId: 'ddl-1',
        subtaskId: 'subtask-1',
        title: '完成数学第三章习题',
        estimatedMinutes: 45,
        score: 87,
        reasons: <String>['24 小时内截止', '高优先级'],
      ),
      TonightItem(
        ddlId: 'ddl-2',
        title: '背英语单词',
        estimatedMinutes: 25,
        score: 62,
        reasons: <String>['适合先完成小件'],
      ),
    ],
  );
  StudyPlan plan = const StudyPlan(
    id: 'plan-1',
    planDate: '2026-12-07',
    title: '今晚学习计划',
    status: 'draft',
    availableMinutes: 70,
    items: <StudyPlanItem>[
      StudyPlanItem(
        id: 'item-1',
        ddlId: 'ddl-1',
        subtaskId: 'subtask-1',
        title: '完成数学第三章习题',
        position: 0,
        estimatedMinutes: 45,
        actualSeconds: 0,
        status: 'pending',
      ),
    ],
  );
  List<ReviewCard> cards;
  final List<PlanItemDraft> createdItems = <PlanItemDraft>[];
  int createPlanCalls = 0;
  int confirmCalls = 0;
  String? updatedItemStatus;
  final List<int> ratings = <int>[];
  final List<String> reviewIds = <String>[];
  final List<String> attemptedReviewIds = <String>[];
  bool failNextReview = false;

  /// 返回固定建议。
  @override
  Future<TonightSuggestion> tonight({int availableMinutes = 120}) async =>
      suggestion;

  /// 返回已有计划，默认空列表，避免首页出现无关卡片。
  @override
  Future<List<StudyPlan>> plans({String? planDate}) async =>
      const <StudyPlan>[];

  /// 保存勾选的计划项并返回草稿。
  @override
  Future<StudyPlan> createPlan({
    required String planDate,
    required int availableMinutes,
    required List<PlanItemDraft> items,
  }) async {
    createPlanCalls++;
    createdItems
      ..clear()
      ..addAll(items);
    return plan;
  }

  /// 返回计划详情。
  @override
  Future<StudyPlan> getPlan(String id) async => plan;

  /// 将草稿改为已确认。
  @override
  Future<StudyPlan> confirmPlan(String id) async {
    confirmCalls++;
    plan = StudyPlan(
      id: plan.id,
      planDate: plan.planDate,
      title: plan.title,
      status: 'confirmed',
      availableMinutes: plan.availableMinutes,
      items: plan.items,
    );
    return plan;
  }

  /// 记录计划项状态并更新本地副本。
  @override
  Future<StudyPlanItem> updatePlanItem(
    String planId,
    String itemId, {
    required String status,
  }) async {
    updatedItemStatus = status;
    final item = plan.items.first;
    final updated = StudyPlanItem(
      id: item.id,
      ddlId: item.ddlId,
      subtaskId: item.subtaskId,
      title: item.title,
      position: item.position,
      estimatedMinutes: item.estimatedMinutes,
      actualSeconds: item.actualSeconds,
      status: status,
    );
    plan = StudyPlan(
      id: plan.id,
      planDate: plan.planDate,
      title: plan.title,
      status: status == 'completed' ? 'confirmed' : plan.status,
      availableMinutes: plan.availableMinutes,
      items: <StudyPlanItem>[updated],
    );
    return updated;
  }

  /// 按课程过滤今日卡片。
  @override
  Future<ReviewQueue> reviewQueue({String? courseId}) async {
    final filtered = courseId == null
        ? cards
        : cards.where((card) => card.courseId == courseId).toList();
    return ReviewQueue(items: filtered, totalDue: filtered.length);
  }

  /// 记录评分；可让下一次提交失败以验证幂等重试。
  @override
  Future<void> submitReview(
    String cardId, {
    required int rating,
    required String clientReviewId,
    int? timeSpentSec,
  }) async {
    attemptedReviewIds.add(clientReviewId);
    if (failNextReview) {
      failNextReview = false;
      throw StateError('timeout');
    }
    ratings.add(rating);
    reviewIds.add(clientReviewId);
  }
}

/// 构造复习卡。
ReviewCard _reviewCard({String id = 'card-1', String? courseId = 'course-1'}) =>
    ReviewCard(
      id: id,
      courseId: courseId,
      question: '什么是牛顿第二定律？',
      answer: '物体加速度与合外力成正比，与质量成反比，方向与合外力相同。',
      status: 'confirmed',
      nextReviewAt: DateTime.now(),
      intervalDays: 1,
      knowledgePoints: const <String>['力学', '牛顿定律'],
    );

/// 构造云端会话响应。
FocusSessionRecord _session(String status) =>
    FocusSessionRecord(id: 'cloud-session-1', status: status, focusSeconds: 0);

/// 构造一条测试成绩。
GradeRecord _grade() => const GradeRecord(
  id: 'grade-1',
  courseId: 'course-1',
  courseName: '线性代数',
  score: 88.5,
  credits: 3,
  isPassed: true,
  gradeType: 'retake',
);

/// 构造一场未来考试。
ExamRecord _exam() => ExamRecord(
  id: 'exam-1',
  courseId: 'course-1',
  courseName: '线性代数',
  title: '线性代数期末考试',
  startAt: DateTime.now().add(const Duration(days: 5, hours: 2)),
  location: '教学楼 A201',
  seat: '12 号',
  scopeText: '第 1～4 章',
);

/// 等待未 await 的云端事件 Future 完成。
Future<void> _flushMicrotasks() async {
  await Future<void>.delayed(const Duration(milliseconds: 20));
  await Future<void>.delayed(Duration.zero);
}

void main() {
  test('学习记录模型兼容数字字符串并保留未知状态', () {
    final exam = ExamRecord.fromJson(<String, dynamic>{
      'id': 'e1',
      'course_id': 'c1',
      'title': '高等数学',
      'course_name': '高等数学',
      'start_at': '2026-12-20T09:00:00+08:00',
      'status': 'future_status',
    });
    expect(exam.status, 'future_status');
    expect(exam.startAt.toUtc(), DateTime.utc(2026, 12, 20, 1));

    final grade = GradeRecord.fromJson(<String, dynamic>{
      'id': 'g1',
      'course_id': 'c1',
      'score': '92.5',
      'credits': '4',
      'is_passed': true,
    });
    expect(grade.score, 92.5);
    expect(grade.credits, 4);

    final summary = GradeSummary.fromJson(<String, dynamic>{
      'has_data': true,
      'record_count': '2',
      'course_count': '1',
      'attempted_credits': '6',
      'earned_credits': '3',
      'weighted_average': '88.50',
      'gpa': '3.72',
      'scale': '5.0',
      'rule_warning': '待学校确认',
      'record_policy_description': '所有记录均计入',
    });
    expect(summary.recordCount, 2);
    expect(summary.attemptedCredits, 6);
    expect(summary.gpa, 3.72);
    expect(summary.ruleWarning, '待学校确认');

    final session = FocusSessionRecord.fromJson(<String, dynamic>{
      'id': 's1',
      'status': 'paused',
      'focus_seconds': '120',
    });
    expect(session.focusSeconds, 120);
    final stats = FocusStats.fromJson(<String, dynamic>{
      'focus_seconds': '600',
      'session_count': '2',
    });
    expect(stats.focusSeconds, 600);
    expect(stats.sessionCount, 2);
  });

  testWidgets('有服务端汇总时展示加权绩点、均分、学分和成绩批次', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final repository = _FakeStudyRecordRepository(
      gradesList: <GradeRecord>[_grade()],
      summary: const GradeSummary(
        hasData: true,
        recordCount: 1,
        courseCount: 1,
        attemptedCredits: 3,
        earnedCredits: 3,
        weightedAverage: 88.5,
        gpa: 3.72,
        scale: 5,
        recordPolicyDescription: '所有成绩记录均计入汇总',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: GradesPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('加权绩点'), findsOneWidget);
    expect(find.textContaining('3.72'), findsOneWidget);
    expect(find.text('88.5'), findsOneWidget);
    expect(find.text('3.0'), findsWidgets);
    expect(find.text('线性代数'), findsOneWidget);
    expect(find.text('3.0 学分 · 重修'), findsOneWidget);
    expect(find.text('所有成绩记录均计入汇总'), findsOneWidget);
  });

  testWidgets('无成绩记录时保留手填绩点并显示空态', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    await prefs.setGradePoint(3.6);
    final repository = _FakeStudyRecordRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: GradesPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('我的绩点'), findsOneWidget);
    expect(find.textContaining('3.60'), findsOneWidget);
    expect(find.text('还没有成绩记录'), findsOneWidget);
    expect(find.text('录入第一条成绩'), findsOneWidget);
  });

  testWidgets('课程成绩只统计本课记录，不展示全校绩点或手填入口', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final otherCourse = GradeRecord(
      id: 'grade-2',
      courseId: 'course-2',
      courseName: '大学物理',
      score: 100,
      credits: 4,
      isPassed: true,
    );
    final secondCourseGrade = GradeRecord(
      id: 'grade-3',
      courseId: 'course-1',
      courseName: '线性代数',
      score: 60,
      credits: 2,
      isPassed: false,
    );
    final repository = _FakeStudyRecordRepository(
      gradesList: <GradeRecord>[_grade(), secondCourseGrade, otherCourse],
      summary: const GradeSummary(
        hasData: true,
        recordCount: 99,
        courseCount: 9,
        attemptedCredits: 30,
        earnedCredits: 28,
        weightedAverage: 91,
        gpa: 4.8,
        scale: 5,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: GradesPage(courseId: 'course-1')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('本课加权均分'), findsOneWidget);
    expect(find.textContaining('77.1'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.text('大学物理'), findsNothing);
    expect(find.text('手填绩点'), findsNothing);
    expect(find.textContaining('4.80'), findsNothing);
    expect(repository.summaryCalls, 0);
  });

  testWidgets('考试列表展示倒计时、地点座位，并可标记已结束', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _FakeStudyRecordRepository(
      examsList: <ExamRecord>[_exam()],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: ExamsPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('线性代数期末考试'), findsOneWidget);
    expect(find.text('还有 5 天'), findsOneWidget);
    expect(find.text('教学楼 A201 · 座位 12 号'), findsOneWidget);
    expect(find.text('范围：第 1～4 章'), findsOneWidget);

    await tester.tap(find.text('标记已结束'));
    await tester.pump();
    await tester.pump();
    expect(repository.updatedExamId, 'exam-1');
    expect(repository.updatedExamStatus, 'completed');
  });

  testWidgets('考试空态提供添加入口', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(
            _FakeStudyRecordRepository(),
          ),
        ],
        child: const MaterialApp(home: ExamsPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('暂无考试安排'), findsOneWidget);
    expect(find.text('手动录入考试时间、地点和座位，近期考试会在这里按时间排列。'), findsOneWidget);
  });

  test('专注开始、暂停、恢复和放弃按顺序同步并保留 DDL 关联', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final repository = _FakeStudyRecordRepository();
    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        studyRecordRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(focusControllerProvider.notifier);

    controller.attachTask('线性代数作业', taskId: 'ddl-1');
    controller.setDurations(focusMinutes: 15);
    controller.start();
    await _flushMicrotasks();

    final started = container.read(focusControllerProvider);
    expect(started.cloudSessionId, 'cloud-session-1');
    expect(started.cloudSyncFailed, isFalse);
    expect(repository.startedDdlId, 'ddl-1');
    expect(repository.plannedMinutes, 15);

    controller.pause();
    await _flushMicrotasks();
    controller.start();
    await _flushMicrotasks();
    await controller.discard();

    expect(repository.events, <String>[
      'start',
      'pause',
      'resume',
      'end:abandoned',
    ]);
    expect(repository.abandonedOnEnd, isTrue);
    expect(
      container.read(focusControllerProvider).status,
      FocusTimerStatus.idle,
    );
  });

  test('开始请求尚未返回时暂停，事件仍按创建后暂停的顺序提交', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final repository = _FakeStudyRecordRepository(
      startDelay: const Duration(milliseconds: 40),
    );
    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        studyRecordRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(focusControllerProvider.notifier);

    controller.start();
    controller.pause();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(repository.events, <String>['start', 'pause']);
    expect(
      container.read(focusControllerProvider).cloudSessionId,
      'cloud-session-1',
    );
  });

  test('首次创建失败后结束会用同一幂等键补建并提交结束', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final repository = _FakeStudyRecordRepository(failStart: true);
    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        studyRecordRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(focusControllerProvider.notifier);

    controller.start();
    await _flushMicrotasks();
    expect(repository.startAttempts, 1);
    expect(container.read(focusControllerProvider).cloudSyncFailed, isTrue);

    // 恢复网络后结束，应先补建同一会话，而不是直接丢弃云端记录。
    repository.failStart = false;
    await controller.discard();

    expect(repository.startAttempts, 2);
    expect(repository.clientSessionIds.first, repository.clientSessionIds.last);
    expect(repository.events, <String>['start', 'end:abandoned']);
  });

  test('云端开始失败只标记同步失败，不改变已暂停的本地计时', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final repository = _FakeStudyRecordRepository(failStart: true);
    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        studyRecordRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(focusControllerProvider.notifier);

    controller.start();
    controller.pause();
    final pausedRemaining = container
        .read(focusControllerProvider)
        .remainingSec;
    await _flushMicrotasks();

    final failed = container.read(focusControllerProvider);
    expect(failed.cloudSyncFailed, isTrue);
    expect(failed.cloudSyncing, isFalse);
    expect(failed.cloudSessionId, isNull);
    expect(failed.status, FocusTimerStatus.paused);
    expect(failed.remainingSec, pausedRemaining);
    expect(failed.endsAt, isNull);
  });

  test('今晚建议解析保留关联 ID、排序原因与延后数量', () {
    final suggestion = TonightSuggestion.fromJson(<String, dynamic>{
      'date': '2026-12-07',
      'available_minutes': '90',
      'deferred_count': '3',
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'ddl_id': 'ddl-1',
          'subtask_id': 'sub-1',
          'title': '习题',
          'estimated_minutes': '35',
          'score': '88',
          'reasons': <String>['24 小时内截止'],
        },
      ],
    });
    expect(suggestion.availableMinutes, 90);
    expect(suggestion.deferredCount, 3);
    expect(suggestion.items.single.subtaskId, 'sub-1');
    expect(suggestion.items.single.toDraft().estimatedMinutes, 35);
    expect(suggestion.items.single.reasons.single, '24 小时内截止');
  });

  testWidgets('今晚计划可取消勾选并创建草稿，确认后更新计划状态', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _FakePlanReviewRepository();
    final router = GoRouter(
      initialLocation: '/study/tonight',
      routes: <RouteBase>[
        GoRoute(
          path: '/study/tonight',
          builder: (context, state) => const TonightPlanPage(),
        ),
        GoRoute(
          path: '/study/plans/:id',
          builder: (context, state) =>
              StudyPlanPage(planId: state.pathParameters['id']!),
        ),
        GoRoute(path: '/focus', builder: (context, state) => const SizedBox()),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('完成数学第三章习题'), findsOneWidget);
    expect(find.text('背英语单词'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    await tester.tap(find.textContaining('生成计划草稿'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(repository.createPlanCalls, 1);
    expect(repository.createdItems, hasLength(1));
    expect(repository.createdItems.single.subtaskId, 'subtask-1');
    expect(find.text('确认计划并开始'), findsOneWidget);

    await tester.tap(find.text('确认计划并开始'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.confirmCalls, 1);
    expect(find.text('已确认'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.updatedItemStatus, 'completed');
    expect(find.text('已完成'), findsOneWidget);
  });

  testWidgets('复习卡先翻答案再评分，完成后显示本轮结束', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _FakePlanReviewRepository(
      cards: <ReviewCard>[_reviewCard()],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: ReviewPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('什么是牛顿第二定律？'), findsOneWidget);
    expect(find.textContaining('物体加速度与合外力'), findsNothing);
    expect(find.text('显示答案'), findsOneWidget);
    await tester.tap(find.text('显示答案'));
    await tester.pump();
    expect(find.textContaining('物体加速度与合外力'), findsOneWidget);

    await tester.tap(find.text('记住'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(repository.ratings, <int>[3]);
    expect(repository.reviewIds.single.length, greaterThanOrEqualTo(8));
    expect(find.text('本轮复习完成'), findsOneWidget);
  });

  testWidgets('复习评分失败后重试沿用同一幂等 ID', (tester) async {
    final repository = _FakePlanReviewRepository(
      cards: <ReviewCard>[_reviewCard()],
    );
    repository.failNextReview = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: ReviewPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('显示答案'));
    await tester.pump();
    await tester.tap(find.text('忘记'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('评分提交失败'), findsOneWidget);
    expect(repository.reviewIds, isEmpty);

    // 失败后改选“记住”不应发出另一个评分请求。
    await tester.tap(find.text('记住'));
    await tester.pump();
    expect(repository.attemptedReviewIds, hasLength(1));

    await tester.tap(find.text('忘记'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.ratings, <int>[1]);
    expect(repository.reviewIds, hasLength(1));
    expect(repository.attemptedReviewIds, hasLength(2));
    expect(
      repository.attemptedReviewIds.first,
      repository.attemptedReviewIds.last,
    );
    expect(find.text('本轮复习完成'), findsOneWidget);
  });

  testWidgets('课程复习只请求并展示当前课程的卡片', (tester) async {
    final repository = _FakePlanReviewRepository(
      cards: <ReviewCard>[
        _reviewCard(),
        _reviewCard(id: 'card-2', courseId: 'course-2'),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: ReviewPage(courseId: 'course-1')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('课程复习'), findsOneWidget);
    expect(find.text('本轮已完成 0 / 1'), findsOneWidget);
    expect(find.text('什么是牛顿第二定律？'), findsOneWidget);
  });
}
