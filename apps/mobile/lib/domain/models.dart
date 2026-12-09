/// 学委 · 领域模型
///
/// 与后端表结构一一对应（见 技术栈方案.md 第四章）。
/// 后端接口就绪后，这些模型直接由 JSON 反序列化，界面层不需要改。
library;

import 'package:material_ui/material_ui.dart';

import '../core/theme/app_colors.dart';

/// 课程
@immutable
class Course {
  const Course({
    required this.id,
    required this.name,
    required this.shortName,
    required this.teacher,
    required this.room,
    required this.colorIndex,
    this.credits = 0,
  });

  final String id;
  final String name;

  /// 课表格子里显示的短名（2~4 字）
  final String shortName;
  final String teacher;
  final String room;

  /// 课程色板索引
  final int colorIndex;
  final int credits;

  /// 取课程色
  Color color({required bool isDark}) =>
      CoursePalette.at(colorIndex, isDark: isDark);
}

/// 周次类型：全周 / 单周 / 双周
enum WeekType {
  all,
  odd,
  even;

  /// 判断指定教学周是否上课
  bool matches(int week) => switch (this) {
    WeekType.all => true,
    WeekType.odd => week.isOdd,
    WeekType.even => week.isEven,
  };

  String get label => switch (this) {
    WeekType.all => '全周',
    WeekType.odd => '单周',
    WeekType.even => '双周',
  };
}

/// 周课次：一门课在一周里的一个时间段
@immutable
class CourseSession {
  const CourseSession({
    required this.id,
    required this.courseId,
    required this.weekday,
    required this.periodStart,
    required this.periodEnd,
    required this.startTime,
    required this.endTime,
    this.weekType = WeekType.all,
    this.validFromWeek = 1,
    this.validToWeek = 20,
    this.occurrenceStatus = 'scheduled',
    this.changed = false,
    this.changeNote,
  });

  final String id;
  final String courseId;

  /// 1=周一 … 7=周日
  final int weekday;

  /// 节次（1 起）
  final int periodStart;
  final int periodEnd;

  /// 上课时间，如 08:00
  final String startTime;

  /// 下课时间，如 09:40
  final String endTime;
  final WeekType weekType;
  final int validFromWeek;
  final int validToWeek;

  /// 当次课程状态：scheduled/ongoing/ended/cancelled/moved。
  final String occurrenceStatus;

  /// 是否被单次调课或停课修改，以及给用户看的变更说明。
  final bool changed;
  final String? changeNote;

  /// 原日期的停课/迁出课次，仅用于展示变更痕迹，不参与实际上课。
  bool get isRemovedFromSchedule =>
      occurrenceStatus == 'cancelled' || occurrenceStatus == 'moved';

  /// 指定教学周是否有效
  bool activeInWeek(int week) =>
      week >= validFromWeek && week <= validToWeek && weekType.matches(week);
}

/// 学期
@immutable
class Semester {
  const Semester({
    required this.id,
    required this.name,
    required this.startDate,
    required this.totalWeeks,
    this.holidays = const <DateTime>[],
  });

  final String id;
  final String name;

  /// 第 1 教学周的周一
  final DateTime startDate;
  final int totalWeeks;

  /// 节假日（不上课）
  final List<DateTime> holidays;

  /// 计算指定日期是第几教学周（1 起）。学期开始前返回 0，结束后返回 totalWeeks+1。
  int weekOf(DateTime date) {
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = target.difference(start).inDays;
    if (diff < 0) return 0;
    return (diff ~/ 7) + 1;
  }

  /// 指定教学周的周一
  DateTime mondayOfWeek(int week) =>
      startDate.add(Duration(days: (week - 1) * 7));

  /// 是否节假日
  bool isHoliday(DateTime date) => holidays.any(
    (h) => h.year == date.year && h.month == date.month && h.day == date.day,
  );
}

/// DDL 优先级
enum DdlPriority {
  /// 软 DDL：可协商
  soft,

  /// 硬 DDL：不可延期
  hard;

  String get label => this == DdlPriority.hard ? '重要' : '普通';
}

/// DDL 状态
enum DdlStatus { pending, done, postponed, abandoned }

/// 待办 / DDL
@immutable
class Ddl {
  const Ddl({
    required this.id,
    required this.title,
    this.dueAt,
    required this.courseId,
    required this.priority,
    this.status = DdlStatus.pending,
    this.detail,
    this.source = DdlSource.manual,
    this.sourceRef,
  });

  final String id;
  final String title;

  /// 后端允许只有「下周三」等文字、尚无具体时间的待办，因此可为空。
  final DateTime? dueAt;
  final String? courseId;
  final DdlPriority priority;
  final DdlStatus status;
  final String? detail;
  final DdlSource source;

  /// 来源侧唯一标识（如通知 id、纪要 id + 待办序号），用于幂等写入
  final String? sourceRef;

  /// 距截止还剩多久；没有具体时间时返回 null
  Duration? remainingFrom(DateTime now) => dueAt?.difference(now);

  /// 是否已进入最后一小时（唯一可用红笔的状态）
  bool isFinalHour(DateTime now) {
    final left = remainingFrom(now);
    return left != null && !left.isNegative && left.inMinutes <= 60;
  }

  /// 是否已逾期
  bool isOverdue(DateTime now) {
    final due = dueAt;
    return due != null && status == DdlStatus.pending && due.isBefore(now);
  }

  /// 剩余时间的口语化描述；不制造精确到分钟的压迫感。
  String remainingLabel(DateTime now) {
    final due = dueAt;
    if (due == null) return '时间待定';
    final left = due.difference(now);
    if (left.isNegative) return '已截止';
    if (left.inMinutes < 60) return '只剩 ${left.inMinutes} 分钟';
    if (left.inHours < 24) return '还剩 ${left.inHours} 小时';
    final days = left.inDays;
    return days == 1 ? '明天截止' : '还剩 $days 天';
  }
}

/// DDL 来源
enum DdlSource {
  manual,
  notice,
  minutes,
  material;

  String get label => switch (this) {
    DdlSource.manual => '手动添加',
    DdlSource.notice => '通知',
    DdlSource.minutes => '课堂纪要',
    DdlSource.material => '课件',
  };
}

/// 主动提醒（学委主动开口的那一句）
@immutable
class ProactiveNudge {
  const ProactiveNudge({
    required this.id,
    required this.text,
    required this.kind,
    required this.createdAt,
    this.highlights = const <String>[],
    this.relatedDdlId,
    this.relatedCourseId,
    this.feedback,
  });

  final String id;

  /// 提醒正文
  final String text;

  /// 提醒类型
  final NudgeKind kind;
  final DateTime createdAt;

  /// 正文里需要荧光笔强调的片段
  final List<String> highlights;
  final String? relatedDdlId;
  final String? relatedCourseId;

  /// 用户反馈：有用 / 没用
  final NudgeFeedback? feedback;

  ProactiveNudge copyWith({NudgeFeedback? feedback}) => ProactiveNudge(
    id: id,
    text: text,
    kind: kind,
    createdAt: createdAt,
    highlights: highlights,
    relatedDdlId: relatedDdlId,
    relatedCourseId: relatedCourseId,
    feedback: feedback ?? this.feedback,
  );
}

/// 提醒类型
enum NudgeKind {
  ddlWarn,
  classSoon,
  minutesReady,
  noticePending,
  examSoon,
  conflict;

  String get label => switch (this) {
    NudgeKind.ddlWarn => '截止提醒',
    NudgeKind.classSoon => '即将上课',
    NudgeKind.minutesReady => '纪要已生成',
    NudgeKind.noticePending => '待确认通知',
    NudgeKind.examSoon => '考试临近',
    NudgeKind.conflict => '时间冲突',
  };
}

/// 提醒反馈
enum NudgeFeedback { useful, useless }

/// 课堂纪要
@immutable
class Minutes {
  const Minutes({
    required this.id,
    this.minuteId,
    required this.courseId,
    required this.recordedAt,
    required this.durationSec,
    required this.topic,
    required this.keyPoints,
    required this.emphasis,
    required this.todos,
    required this.keywords,
    this.transcript = const <TranscriptSegment>[],
  });

  /// 录音 ID，详情、转写和待办确认使用。
  final String id;

  /// 纪要自身 ID，AI 复习卡来源校验使用；旧缓存可能为空。
  final String? minuteId;
  final String courseId;
  final DateTime recordedAt;
  final int durationSec;

  /// 本节主题
  final String topic;

  /// 讲了哪些知识点
  final List<String> keyPoints;

  /// 老师强调的重点
  final List<EmphasisPoint> emphasis;

  /// 布置的作业 / 提到的 DDL
  final List<MinutesTodo> todos;
  final List<String> keywords;
  final List<TranscriptSegment> transcript;

  /// 时长的 mm:ss
  String get durationLabel {
    final m = durationSec ~/ 60;
    final s = durationSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  /// 复制纪要并替换部分字段（用于待办确认后的状态更新）
  Minutes copyWith({List<MinutesTodo>? todos}) {
    return Minutes(
      id: id,
      minuteId: minuteId,
      courseId: courseId,
      recordedAt: recordedAt,
      durationSec: durationSec,
      topic: topic,
      keyPoints: keyPoints,
      emphasis: emphasis,
      todos: todos ?? this.todos,
      keywords: keywords,
      transcript: transcript,
    );
  }
}

/// 老师强调的重点（带原文依据）
@immutable
class EmphasisPoint {
  const EmphasisPoint({required this.text, required this.quote});

  /// 归纳出的重点
  final String text;

  /// 原文依据（可回溯）
  final String quote;
}

/// 纪要里识别出的待办
@immutable
class MinutesTodo {
  const MinutesTodo({
    required this.text,
    required this.quote,
    this.dueAt,
    this.confirmed = false,
  });

  final String text;
  final String quote;
  final DateTime? dueAt;
  final bool confirmed;

  /// 复制待办并更新确认状态
  MinutesTodo copyWith({bool? confirmed}) {
    return MinutesTodo(
      text: text,
      quote: quote,
      dueAt: dueAt,
      confirmed: confirmed ?? this.confirmed,
    );
  }
}

/// 转写分段
@immutable
class TranscriptSegment {
  const TranscriptSegment({
    required this.startMs,
    required this.endMs,
    required this.text,
    this.emphasis = const <String>[],
  });

  final int startMs;
  final int endMs;
  final String text;

  /// 需要高亮的片段（老师强调的词）
  final List<String> emphasis;

  /// 起始时间的 mm:ss
  String get timeLabel {
    final total = startMs ~/ 1000;
    final m = total ~/ 60;
    final s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

/// 通知解析结果（固定五节）
@immutable
class Notice {
  const Notice({
    required this.id,
    required this.source,
    required this.rawText,
    required this.parsedAt,
    required this.fields,
    this.confirmedAt,
  });

  final String id;

  /// 来源描述，如「微信群 · 高等数学课程通知」
  final String source;

  /// 原文
  final String rawText;
  final DateTime parsedAt;

  /// 五节字段
  final List<NoticeField> fields;

  /// 用户确认时间；未确认则为 null
  final DateTime? confirmedAt;

  bool get isConfirmed => confirmedAt != null;

  /// 五节的固定顺序
  static const List<NoticeFieldKind> orderedKinds = <NoticeFieldKind>[
    NoticeFieldKind.deadline,
    NoticeFieldKind.action,
    NoticeFieldKind.materials,
    NoticeFieldKind.conflict,
    NoticeFieldKind.evidence,
  ];
}

/// 通知字段类型（固定五节，不多不少）
enum NoticeFieldKind {
  deadline,
  action,
  materials,
  conflict,
  evidence;

  String get label => switch (this) {
    NoticeFieldKind.deadline => '截止时间',
    NoticeFieldKind.action => '待办事项',
    NoticeFieldKind.materials => '携带物品',
    NoticeFieldKind.conflict => '时间冲突',
    NoticeFieldKind.evidence => '通知原文',
  };
}

/// 通知字段
@immutable
class NoticeField {
  const NoticeField({
    required this.kind,
    required this.value,
    required this.selected,
    this.quote,
    this.itemId,
    this.dueAt,
    this.confirmed = false,
  });

  /// 后端候选事项 id；本地 Mock 可为空
  final String? itemId;

  /// 可用于创建 DDL 的精确截止时间
  final DateTime? dueAt;

  /// 该候选是否已经确认
  final bool confirmed;

  final NoticeFieldKind kind;

  /// 字段值。原文没写则为 null，界面显示「未提及」
  final String? value;

  /// 原文依据原句
  final String? quote;

  /// 用户是否勾选写入待办
  final bool selected;

  /// 原文是否提到
  bool get isMissing => value == null || value!.isEmpty;

  NoticeField copyWith({
    String? value,
    String? quote,
    bool? selected,
    DateTime? dueAt,
  }) => NoticeField(
    kind: kind,
    itemId: itemId,
    // 允许手动纠正为新值；quote 不传时保留原原文依据。
    value: value ?? this.value,
    quote: quote ?? this.quote,
    selected: selected ?? this.selected,
    dueAt: dueAt ?? this.dueAt,
    confirmed: confirmed,
  );
}

/// 用户
@immutable
class User {
  const User({
    required this.id,
    required this.email,
    required this.nickname,
    this.major,
    this.grade,
    this.dailyTranscribeLimitMin = 180,
    this.dailyNudgeLimit = 3,
    this.dailyBriefing = true,
    this.nightMute = true,
    this.autoRecord = false,
  });

  final String id;
  final String email;
  final String nickname;
  final String? major;
  final String? grade;

  /// 每日实时转写分钟数上限
  final int dailyTranscribeLimitMin;

  /// 每日主动推送上限
  final int dailyNudgeLimit;

  /// 用户提醒与录音偏好
  final bool dailyBriefing;
  final bool nightMute;
  final bool autoRecord;

  /// 昵称首字（头像占位用）
  String get initial => nickname.isEmpty ? '学' : nickname.substring(0, 1);
}

/// 今日转写用量
@immutable
class TranscribeUsage {
  const TranscribeUsage({required this.usedMin, required this.limitMin});

  final int usedMin;
  final int limitMin;

  double get ratio => limitMin == 0 ? 0 : (usedMin / limitMin).clamp(0, 1);

  /// 是否已耗尽
  bool get isExhausted => usedMin >= limitMin;

  int get remainingMin => (limitMin - usedMin).clamp(0, limitMin);
}
