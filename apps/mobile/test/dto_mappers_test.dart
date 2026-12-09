/// 后端 DTO 转换测试：防止时间、枚举和通知 item id 在联调中丢失。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/data/remote/dto_mappers.dart';

void main() {
  test('DdlDtoX 正确映射完成状态、来源和可空截止时间', () {
    // 按运行环境的本地时区构造 23:59，再转成后端使用的 UTC ISO 字符串，
    // 避免测试在 UTC CI 上把固定的 15:59Z 与本地 20:59 错配。
    final referenceNow = DateTime(2026, 12, 10, 20, 59);
    final localDue = DateTime(2026, 12, 10, 23, 59);
    final pending = <String, dynamic>{
      'id': 'ddl-1',
      'title': '提交作业',
      'due_at': localDue.toUtc().toIso8601String(),
      'course_id': null,
      'hardness': 'hard',
      'status': 'pending',
      'source': 'notice',
      'source_id': 'notice-1',
    }.toDdl();

    expect(pending.id, 'ddl-1');
    expect(pending.priority.name, 'hard');
    expect(pending.source.name, 'notice');
    expect(pending.dueAt?.isUtc, isFalse); // 已转本地时间
    expect(pending.remainingLabel(referenceNow), '还剩 3 小时');

    final done = <String, dynamic>{
      'id': 'ddl-2',
      'title': '无日期事项',
      'due_at': null,
      'hardness': 'soft',
      'status': 'completed',
      'source': 'manual',
    }.toDdl();
    expect(done.status.name, 'done');
    expect(done.remainingLabel(DateTime(2026, 12, 4)), '时间待定');
    expect(done.isOverdue(DateTime(2026, 12, 4)), isFalse);
  });

  test('NoticeDtoX 为多个候选保留独立 itemId 和证据', () {
    final notice = <String, dynamic>{
      'id': 'notice-1',
      'source_type': 'wechat',
      'source_label': '高数通知',
      'raw_text': '请提交作业并打印实验报告。',
      'status': 'needs_confirmation',
      'created_at': '2026-12-04T10:00:00Z',
      'confirmed_at': null,
      'parsed_result': <String, dynamic>{
        'deadline': <String, dynamic>{
          'text': '明天 23:59',
          'due_at': null,
          'evidence': '明天 23:59 前提交',
        },
        'task': <String, dynamic>{'items': <dynamic>[]},
        'materials': <String, dynamic>{
          'mentioned': true,
          'text': '实验报告',
          'evidence': '打印实验报告',
        },
        'conflicts': <String, dynamic>{'reported_text': null, 'evidence': null},
        'evidence': <String, dynamic>{
          'quotes': <String>['请提交作业并打印实验报告。'],
        },
      },
      'items': <dynamic>[
        <String, dynamic>{
          'id': 'item-1',
          'title': '提交作业',
          'evidence': '请提交作业',
          'selected': true,
          'confirmed': false,
          'due_at': null,
        },
        <String, dynamic>{
          'id': 'item-2',
          'title': '打印实验报告',
          'evidence': '打印实验报告',
          'selected': false,
          'confirmed': false,
          'due_at': null,
        },
      ],
    }.toNotice();

    final actions = notice.fields
        .where((f) => f.kind.name == 'action')
        .toList();
    expect(actions, hasLength(2));
    expect(actions[0].itemId, 'item-1');
    expect(actions[1].itemId, 'item-2');
    expect(actions[0].selected, isTrue);
    expect(actions[1].selected, isFalse);
    expect(notice.isConfirmed, isFalse);
    expect(notice.source, '高数通知');
  });

  test('通知来源中的联调与粘贴字样转成学生口吻', () {
    Map<String, dynamic> raw(String label, String type) => <String, dynamic>{
      'id': 'notice-source',
      'source_type': type,
      'source_label': label,
      'raw_text': '明天交作业',
      'created_at': '2026-12-04T10:00:00Z',
      'parsed_result': <String, dynamic>{},
      'items': <dynamic>[],
    };

    expect(raw('AI联调测试', 'manual').toNotice().source, '班群通知');
    expect(raw('手动粘贴', 'paste').toNotice().source, '粘贴通知');
    expect(raw('高数班群', 'wechat').toNotice().source, '高数班群');
  });

  test('CourseSessionDtoX 兼容 schedule/week 的 occurrence 字段', () {
    final session = <String, dynamic>{
      'occurrence_key': 'session:abc',
      'session_id': 'abc',
      'course_id': 'course-1',
      'weekday': 5,
      'period_start': 3,
      'period_end': 4,
      'start_time': '10:00:00',
      'end_time': '11:40:00',
      'status': 'ended',
    }.toCourseSession();

    expect(session.id, 'abc');
    expect(session.weekday, 5);
    expect(session.startTime, '10:00');
    expect(session.endTime, '11:40');
    expect(session.periodEnd, 4);
  });

  test('CourseSessionDtoX 保留调课/停课痕迹与说明', () {
    final moved = <String, dynamic>{
      'occurrence_key': 'override:1',
      'session_id': 'abc',
      'course_id': 'course-1',
      'weekday': 3,
      'period_start': 1,
      'period_end': 2,
      'start_time': '08:00:00',
      'end_time': '09:40:00',
      'status': 'moved',
      'changed': true,
      'change_note': '调至 2026-12-09',
    }.toCourseSession();

    expect(moved.isRemovedFromSchedule, isTrue);
    expect(moved.changed, isTrue);
    expect(moved.changeNote, '调至 2026-12-09');

    final added = <String, dynamic>{
      'occurrence_key': 'override:2',
      'course_id': 'course-1',
      'weekday': 5,
      'period_start': 1,
      'period_end': 2,
      'start_time': '08:00:00',
      'end_time': '09:40:00',
      'status': 'scheduled',
      'changed': true,
      'change_note': '调课',
    }.toCourseSession();

    expect(added.isRemovedFromSchedule, isFalse);
    expect(added.changeNote, '调课');
  });
}
