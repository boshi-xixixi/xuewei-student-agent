/// 下一步建议的优先级与真实数据规则测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/repositories.dart';
import 'package:xuewei_mobile/features/assistant/next_actions.dart';

/// 构造测试待办，避免每个用例重复填写无关字段。
Ddl todo(String id, String title, {DateTime? dueAt}) => Ddl(
  id: id,
  title: title,
  dueAt: dueAt,
  courseId: 'course-1',
  priority: DdlPriority.hard,
);

/// 构造测试通知。
Notice notice(String id, {String? action}) => Notice(
  id: id,
  source: '高等数学',
  rawText: '周五前提交作业',
  parsedAt: DateTime(2026, 12, 7, 9),
  fields: <NoticeField>[
    NoticeField(kind: NoticeFieldKind.action, value: action, selected: true),
  ],
);

/// 构造测试录音。
RecordingSummary recording(String id, {String asrStatus = 'completed'}) =>
    RecordingSummary(
      id: id,
      courseId: 'course-1',
      startedAt: DateTime(2026, 12, 7, 8),
      durationSec: 600,
      asrStatus: asrStatus,
      hasAudio: true,
    );

void main() {
  final now = DateTime(2026, 12, 7, 12);

  test('优先建议最近截止且尚未完成的待办', () {
    final actions = buildNextActions(
      now: now,
      todos: <Ddl>[
        todo('later', '实验报告', dueAt: now.add(const Duration(days: 3))),
        todo('soon', '高数作业', dueAt: now.add(const Duration(hours: 2))),
      ],
      limit: 1,
    );

    expect(actions.single.label, '先拆解最近的截止任务');
    expect(actions.single.question, contains('高数作业'));
    expect(actions.single.route, '/todos?ddl=soon');
  });

  test('已逾期待办使用补救话术，不继续制造截止焦虑', () {
    final actions = buildNextActions(
      now: now,
      todos: <Ddl>[
        todo('overdue', '高数作业', dueAt: now.subtract(const Duration(hours: 1))),
      ],
      limit: 1,
    );

    expect(actions.single.label, contains('已经截止'));
    expect(actions.single.question, contains('怎么补救'));
  });

  test('待确认通知排在录音和课程之前，并携带具体待办事项', () {
    final actions = buildNextActions(
      now: now,
      pendingNotices: <Notice>[notice('notice-1', action: '提交请假条')],
      recordings: <RecordingSummary>[recording('recording-1')],
      limit: 1,
    );

    expect(actions.single.label, contains('1 条通知'));
    expect(actions.single.question, contains('提交请假条'));
    expect(actions.single.route, '/notice/notice-1');
  });

  test('已有纪要的录音不再提示整理，处理中录音使用真实状态话术', () {
    final actions = buildNextActions(
      now: now,
      recordings: <RecordingSummary>[
        recording('recording-1', asrStatus: 'transcribing'),
      ],
      minutes: <Minutes>[],
      limit: 3,
    );
    final recordingAction = actions.firstWhere(
      (action) => action.route == '/record/minutes',
    );
    expect(recordingAction.label, contains('正在转写'));

    final readyMinute = Minutes(
      id: 'recording-1',
      courseId: 'course-1',
      recordedAt: now,
      durationSec: 600,
      topic: '高数',
      keyPoints: const <String>[],
      emphasis: const <EmphasisPoint>[],
      todos: const <MinutesTodo>[],
      keywords: const <String>[],
    );
    final afterReady = buildNextActions(
      now: now,
      recordings: <RecordingSummary>[recording('recording-1')],
      minutes: <Minutes>[readyMinute],
      limit: 3,
    );
    expect(
      afterReady.any((action) => action.route == '/record/minutes'),
      isFalse,
    );
  });

  test('空数据仍返回可执行的通用问题，limit 为零时不生成建议', () {
    final actions = buildNextActions(now: now, limit: 3);
    expect(actions, isNotEmpty);
    expect(actions.first.question, contains('作业'));
    expect(buildNextActions(now: now, limit: 0), isEmpty);
  });

  test('减少待办类后不再出现该类型，其他真实建议仍按优先级保留', () {
    final actions = buildNextActions(
      now: now,
      todos: <Ddl>[
        todo('soon', '高数作业', dueAt: now.add(const Duration(hours: 2))),
      ],
      pendingNotices: <Notice>[notice('notice-1', action: '提交请假条')],
      mutedKinds: <String>{'ddl', 'ddl_week'},
      limit: 3,
    );

    expect(actions, isNotEmpty);
    expect(actions.every((action) => action.kind != 'ddl'), isTrue);
    expect(actions.first.kind, 'notice');
  });

  test('屏蔽全部具体类型时保留通用询问，避免首页没有下一步', () {
    final actions = buildNextActions(
      now: now,
      todos: <Ddl>[todo('soon', '高数作业')],
      pendingNotices: <Notice>[notice('notice-1')],
      mutedKinds: <String>{
        'ddl',
        'notice',
        'recording',
        'class',
        'ddl_week',
      },
      limit: 3,
    );

    expect(actions, hasLength(1));
    expect(actions.single.kind, 'general');
  });
}
