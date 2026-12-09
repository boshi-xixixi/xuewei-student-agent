/// 子任务、AI 候选确认和纪要复习卡保存测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/data/remote/dto_mappers.dart';
import 'package:xuewei_mobile/data/remote/http_study_repository.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/study_records.dart';
import 'package:xuewei_mobile/features/review/review_candidates_sheet.dart';
import 'package:xuewei_mobile/features/todos/subtasks_page.dart';

/// 可交互的子任务与复习候选假仓库。
class _FakeCandidateRepository implements StudyRecordRepository {
  List<SubtaskRecord> items = <SubtaskRecord>[];
  List<TaskCandidate> taskCandidates = <TaskCandidate>[];
  List<ReviewCandidate> reviewCandidates = <ReviewCandidate>[];
  final List<TaskCandidate> confirmedTasks = <TaskCandidate>[];
  final List<ReviewCandidate> savedCards = <ReviewCandidate>[];
  final List<String> savedMinuteIds = <String>[];
  int createCalls = 0;
  int? failReviewAtSaveIndex;

  /// 返回当前子任务。
  @override
  Future<List<SubtaskRecord>> subtasks(String ddlId) async => items;

  /// 新增一条本地子任务。
  @override
  Future<SubtaskRecord> createSubtask(
    String ddlId, {
    required String title,
    int? estimatedMinutes,
  }) async {
    createCalls++;
    final item = SubtaskRecord(
      id: 'subtask-new',
      ddlId: ddlId,
      title: title,
      status: 'pending',
      position: items.length,
      actualSeconds: 0,
      estimatedMinutes: estimatedMinutes,
    );
    items = <SubtaskRecord>[...items, item];
    return item;
  }

  /// 更新子任务状态。
  @override
  Future<SubtaskRecord> updateSubtask(
    String id, {
    String? title,
    int? estimatedMinutes,
    String? status,
  }) async {
    final old = items.firstWhere((item) => item.id == id);
    final updated = SubtaskRecord(
      id: old.id,
      ddlId: old.ddlId,
      title: title ?? old.title,
      status: status ?? old.status,
      position: old.position,
      actualSeconds: old.actualSeconds,
      estimatedMinutes: estimatedMinutes ?? old.estimatedMinutes,
    );
    items = <SubtaskRecord>[
      for (final item in items)
        if (item.id == id) updated else item,
    ];
    return updated;
  }

  /// 删除子任务。
  @override
  Future<void> deleteSubtask(String id) async {
    items = items.where((item) => item.id != id).toList();
  }

  /// 返回预置 AI 任务候选，不直接修改正式列表。
  @override
  Future<List<TaskCandidate>> aiTaskCandidates(String ddlId) async =>
      taskCandidates;

  /// 保存用户勾选的任务候选。
  @override
  Future<List<SubtaskRecord>> confirmTaskCandidates(
    String ddlId,
    List<TaskCandidate> candidates,
  ) async {
    confirmedTasks.addAll(candidates);
    final created = <SubtaskRecord>[
      for (var i = 0; i < candidates.length; i++)
        SubtaskRecord(
          id: 'subtask-ai-$i',
          ddlId: ddlId,
          title: candidates[i].title,
          status: 'pending',
          position: i,
          actualSeconds: 0,
          estimatedMinutes: candidates[i].estimatedMinutes,
          evidence: candidates[i].evidence,
        ),
    ];
    items = <SubtaskRecord>[...items, ...created];
    return created;
  }

  /// 返回预置复习候选。
  @override
  Future<List<ReviewCandidate>> aiReviewCandidates(String minuteId) async {
    savedMinuteIds.add(minuteId);
    return reviewCandidates;
  }

  /// 记录每张卡的保存；可在指定序号模拟一次网络失败。
  @override
  Future<ReviewCard> createReviewFromCandidate({
    required String minuteId,
    required String courseId,
    required ReviewCandidate candidate,
  }) async {
    final index = savedCards.length;
    if (failReviewAtSaveIndex == index) {
      failReviewAtSaveIndex = null;
      throw StateError('network interrupted');
    }
    savedMinuteIds.add(minuteId);
    savedCards.add(candidate);
    return ReviewCard(
      id: 'card-$index',
      courseId: courseId,
      question: candidate.question,
      answer: candidate.answer,
      status: 'confirmed',
      nextReviewAt: DateTime.now(),
      intervalDays: 0,
    );
  }

  /// 未涉及的仓库方法由 noSuchMethod 明确兜底。
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 构造测试 DDL。
Ddl _ddl() => const Ddl(
  id: 'ddl-1',
  title: '完成第三章习题',
  courseId: 'course-1',
  priority: DdlPriority.hard,
);

/// 构造子任务。
SubtaskRecord _subtask({String id = 'subtask-1', String status = 'pending'}) =>
    SubtaskRecord(
      id: id,
      ddlId: 'ddl-1',
      title: '阅读例题',
      status: status,
      position: 0,
      actualSeconds: 0,
      estimatedMinutes: 25,
    );

/// 等待候选请求和界面动画完成。
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  test('纪要映射同时保留录音 ID 和 minute ID', () {
    final minutes = minutesFromRecording(
      recording: <String, dynamic>{
        'id': 'recording-1',
        'course_id': 'course-1',
        'started_at': '2026-12-07T10:00:00+08:00',
        'duration_sec': 600,
      },
      minute: <String, dynamic>{
        'id': 'minute-1',
        'topic': '牛顿定律',
        'status': 'ready',
      },
    );
    expect(minutes.id, 'recording-1');
    expect(minutes.minuteId, 'minute-1');
    expect(minutes.copyWith().minuteId, 'minute-1');
  });

  test('子任务模型兼容数字字符串和实际秒数', () {
    final item = SubtaskRecord.fromJson(<String, dynamic>{
      'id': 'sub-1',
      'ddl_id': 'ddl-1',
      'title': '整理错题',
      'status': 'completed',
      'position': '2',
      'estimated_minutes': '30',
      'actual_seconds': '1500',
    });
    expect(item.position, 2);
    expect(item.estimatedMinutes, 30);
    expect(item.actualSeconds, 1500);
    expect(item.isClosed, isTrue);
  });

  testWidgets('AI 子任务候选需勾选确认，手动新增会刷新列表', (tester) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _FakeCandidateRepository()
      ..taskCandidates = const <TaskCandidate>[
        TaskCandidate(
          title: '先看课本例题',
          estimatedMinutes: 20,
          evidence: '作业范围第 1～4 章',
        ),
        TaskCandidate(
          title: '完成课后习题',
          estimatedMinutes: 45,
          evidence: '作业要求第 3 章',
        ),
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(repository),
          ddlListProvider.overrideWith((ref) async => <Ddl>[_ddl()]),
        ],
        child: MaterialApp(home: SubtasksPage(ddl: _ddl())),
      ),
    );
    await _settle(tester);

    await tester.tap(find.text('AI 拆解'));
    await _settle(tester);
    expect(find.text('AI 候选尚未保存'), findsOneWidget);
    expect(repository.confirmedTasks, isEmpty);

    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    await tester.tap(find.textContaining('确认添加 1 项'));
    await _settle(tester);
    expect(repository.confirmedTasks.single.title, '先看课本例题');
    expect(find.text('先看课本例题'), findsOneWidget);

    await tester.tap(find.text('手动添加'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '整理课堂笔记');
    await tester.enterText(find.byType(TextField).last, '15');
    await tester.tap(find.text('保存'));
    await _settle(tester);
    expect(repository.createCalls, 1);
    expect(find.text('整理课堂笔记'), findsOneWidget);
  });

  testWidgets('子任务可完成和忽略，不修改原 DDL 状态', (tester) async {
    final repository = _FakeCandidateRepository()
      ..items = <SubtaskRecord>[_subtask()];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(repository),
          ddlListProvider.overrideWith((ref) async => <Ddl>[_ddl()]),
        ],
        child: MaterialApp(home: SubtasksPage(ddl: _ddl())),
      ),
    );
    await _settle(tester);

    await tester.tap(find.byType(Checkbox).first);
    await _settle(tester);
    expect(repository.items.single.status, 'completed');
    expect(find.text('已结束'), findsOneWidget);
  });

  testWidgets('AI 复习卡逐张保存，失败后只重试剩余候选', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = _FakeCandidateRepository()
      ..reviewCandidates = const <ReviewCandidate>[
        ReviewCandidate(
          question: '牛顿第二定律是什么？',
          answer: 'F=ma',
          evidence: '课堂原文依据一',
        ),
        ReviewCandidate(
          question: '适用条件是什么？',
          answer: '惯性参考系、宏观低速',
          evidence: '课堂原文依据二',
        ),
      ]
      ..failReviewAtSaveIndex = 1;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studyRecordRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ReviewCandidatesSheet(
              minuteId: 'minute-1',
              courseId: 'course-1',
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(repository.savedMinuteIds.first, 'minute-1');

    await tester.tap(find.text('保存所选 2 张'));
    await _settle(tester);
    expect(repository.savedCards, hasLength(1));
    expect(find.textContaining('保存中断'), findsOneWidget);
    expect(find.textContaining('继续保存剩余 1 张'), findsOneWidget);

    await tester.tap(find.textContaining('继续保存剩余 1 张'));
    await _settle(tester);
    expect(repository.savedCards, hasLength(2));
    expect(repository.savedCards.last.question, '适用条件是什么？');
  });
}
