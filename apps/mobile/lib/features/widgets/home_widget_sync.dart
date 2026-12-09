/// 把适合在桌面展示的摘要同步到 Android 小组件。
///
/// 这里只写入课程名、上课时间、待办标题等非敏感摘要，不保存令牌、
/// 通知原文或完整转写。桌面组件展示的是最近一次 App 同步的数据。
library;

import 'package:home_widget/home_widget.dart';

import '../../domain/models.dart';

/// Android 原生 Provider 类名，必须与 Manifest 中注册的类一致。
const String kHomeWidgetProviderName = 'XueweiTodayWidgetProvider';

/// 桌面组件与 Flutter 共用的存储键。
abstract final class HomeWidgetKeys {
  static const String courseTitle = 'widget_course_title';
  static const String courseMeta = 'widget_course_meta';
  static const String todoTitle = 'widget_todo_title';
  static const String todoMeta = 'widget_todo_meta';
  static const String updatedAt = 'widget_updated_at';
}

/// 计算并推送一次桌面摘要。
///
/// 失败不应影响 App 正常使用，因此由调用方决定是否静默忽略。
Future<void> syncHomeWidgetSummary({
  required List<CourseSession> weekSessions,
  required Map<String, Course> courses,
  required List<Ddl> todos,
  required DateTime now,
}) async {
  final session = _nextSession(weekSessions, now);
  final course = session == null ? null : courses[session.courseId];

  final pending =
      todos.where((todo) => todo.status == DdlStatus.pending).toList()
        ..sort((a, b) {
          final ad = a.dueAt;
          final bd = b.dueAt;
          if (ad == null && bd == null) return 0;
          if (ad == null) return 1;
          if (bd == null) return -1;
          return ad.compareTo(bd);
        });
  final todo = pending.firstOrNull;

  await HomeWidget.saveWidgetData<String>(
    HomeWidgetKeys.courseTitle,
    course?.name ?? (session == null ? '本周课程结束啦' : '课程安排'),
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetKeys.courseMeta,
    session == null
        ? '点我看看下周课表'
        : '${_weekdayLabel(session.weekday)} ${session.startTime} - '
              '${session.endTime} · '
              '${course?.room.isEmpty ?? true ? '教室待定' : course!.room}',
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetKeys.todoTitle,
    todo?.title ?? '今天没有待办',
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetKeys.todoMeta,
    todo == null ? '点我看看全部安排' : todo.remainingLabel(now),
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetKeys.updatedAt,
    now.toIso8601String(),
  );

  await HomeWidget.updateWidget(androidName: kHomeWidgetProviderName);
}

/// 退出登录时清除摘要，避免桌面残留上一个账号的学习信息。
Future<void> clearHomeWidgetSummary() async {
  for (final key in <String>[
    HomeWidgetKeys.courseTitle,
    HomeWidgetKeys.courseMeta,
    HomeWidgetKeys.todoTitle,
    HomeWidgetKeys.todoMeta,
    HomeWidgetKeys.updatedAt,
  ]) {
    await HomeWidget.saveWidgetData<String>(key, null);
  }
  await HomeWidget.updateWidget(androidName: kHomeWidgetProviderName);
}

/// 找到本周还没下课的最近一节课；本周结束后返回 null。
CourseSession? _nextSession(List<CourseSession> sessions, DateTime now) {
  final candidates =
      sessions.where((session) {
        if (session.weekday < now.weekday) return false;
        if (session.weekday > now.weekday) return true;
        return session.endTime.compareTo(_hhmm(now)) >= 0;
      }).toList()..sort((a, b) {
        final day = a.weekday.compareTo(b.weekday);
        if (day != 0) return day;
        return a.startTime.compareTo(b.startTime);
      });
  return candidates.firstOrNull;
}

/// 桌面空间有限，周几使用最短写法。
String _weekdayLabel(int weekday) => switch (weekday) {
  1 => '周一',
  2 => '周二',
  3 => '周三',
  4 => '周四',
  5 => '周五',
  6 => '周六',
  _ => '周日',
};

/// 把 DateTime 转成课表使用的 HH:mm，便于比较是否已下课。
String _hhmm(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';
