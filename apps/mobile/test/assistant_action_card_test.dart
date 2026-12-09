/// 助手回答工具卡的来源约束、二次确认和计划草稿测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/repositories.dart';
import 'package:xuewei_mobile/data/remote/http_study_repository.dart';
import 'package:xuewei_mobile/domain/study_records.dart';
import 'package:xuewei_mobile/features/assistant/assistant_action_card.dart';

/// 可控的待办仓库，记录读取和完成调用。
class FakeDdlRepository implements DdlRepository {
  FakeDdlRepository(this.todo);

  Ddl todo;
  int getCalls = 0;
  int toggleCalls = 0;

  @override
  Future<Ddl> getById(String id) async {
    getCalls += 1;
    if (id != todo.id) throw StateError('not found');
    return todo;
  }

  @override
  Future<Ddl> toggleDone(String id, {bool? currentlyDone}) async {
    toggleCalls += 1;
    todo = Ddl(
      id: todo.id,
      title: todo.title,
      courseId: todo.courseId,
      priority: todo.priority,
      status: DdlStatus.done,
    );
    return todo;
  }

  @override
  Future<List<Ddl>> all() async => <Ddl>[todo];

  @override
  Future<List<Ddl>> today(DateTime now) async => <Ddl>[todo];

  @override
  Future<Ddl> add(Ddl ddl) async => ddl;

  @override
  Future<Ddl> update(
    String id, {
    String? title,
    DateTime? dueAt,
    String? courseId,
    DdlPriority? priority,
  }) async => todo;

  @override
  Future<Ddl> postpone(String id, DateTime dueAt, {String? reason}) async => todo;

  @override
  Future<void> delete(String id) async {}
}

/// 只记录创建计划参数的学习记录仓库。
class FakeStudyRepository implements StudyRecordRepository {
  int createCalls = 0;
  final List<PlanItemDraft> createdItems = <PlanItemDraft>[];

  @override
  Future<StudyPlan> createPlan({
    required String planDate,
    required int availableMinutes,
    required List<PlanItemDraft> items,
  }) async {
    createCalls += 1;
    createdItems.addAll(items);
    return StudyPlan(
      id: 'plan-1',
      planDate: planDate,
      title: '今晚学习计划',
      status: 'draft',
      availableMinutes: availableMinutes,
      items: const <StudyPlanItem>[],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 构造真实待办。
Ddl buildTodo({DdlStatus status = DdlStatus.pending}) => Ddl(
  id: 'ddl-real-1',
  title: '高数第三章习题',
  courseId: 'course-1',
  priority: DdlPriority.hard,
  status: status,
);

void main() {
  testWidgets('没有 DDL 来源时不显示工具卡', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: AssistantActionCards(ddlSourceIds: <String>[]))),
      ),
    );
    expect(find.text('可以接着做'), findsNothing);
  });

  testWidgets('工具卡重新读取真实待办，取消完成不修改状态', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ddl = FakeDdlRepository(buildTodo());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ddlRepositoryProvider.overrideWithValue(ddl)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AssistantActionCards(ddlSourceIds: <String>['ddl-real-1']),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(ddl.getCalls, 1);
    expect(find.text('高数第三章习题'), findsOneWidget);
    expect(find.text('确认完成'), findsOneWidget);

    await tester.tap(find.text('确认完成'));
    await tester.pumpAndSettle();
    expect(find.text('确认完成这项待办？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(ddl.toggleCalls, 0);
    expect(find.text('确认完成'), findsOneWidget);
  });

  testWidgets('确认完成后才调用接口并隐藏写操作', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ddl = FakeDdlRepository(buildTodo());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ddlRepositoryProvider.overrideWithValue(ddl)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AssistantActionCards(ddlSourceIds: <String>['ddl-real-1']),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('确认完成'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认完成').last);
    await tester.pumpAndSettle();

    expect(ddl.toggleCalls, 1);
    expect(find.text('这项待办已经完成，可查看原文或继续拆解。'), findsOneWidget);
    expect(find.text('加入计划'), findsNothing);
  });

  testWidgets('创建计划前必须确认，取消时不调用接口', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ddl = FakeDdlRepository(buildTodo());
    final study = FakeStudyRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ddlRepositoryProvider.overrideWithValue(ddl),
          studyRecordRepositoryProvider.overrideWithValue(study),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AssistantActionCards(ddlSourceIds: <String>['ddl-real-1']),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('加入计划'));
    await tester.pumpAndSettle();
    expect(find.text('加入今晚计划草稿？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(study.createCalls, 0);

    await tester.tap(find.text('加入计划'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建草稿'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(study.createCalls, 1);
    expect(study.createdItems.single.ddlId, 'ddl-real-1');
    expect(study.createdItems.single.title, '高数第三章习题');
    expect(study.createdItems.single.estimatedMinutes, 25);
  });
}
