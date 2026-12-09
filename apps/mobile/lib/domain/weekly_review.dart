/// 周报真实统计与可确认的周目标领域模型。
library;

/// 一周学习数据汇总；数字均来自后端真实记录。
class WeeklyReport {
  const WeeklyReport({
    required this.weekStart,
    required this.weekEnd,
    required this.completedDdls,
    required this.postponedDdls,
    required this.overdueDdls,
    required this.focusMinutes,
    required this.focusSessions,
    required this.reviewCount,
    required this.reviewAccuracy,
    required this.wrongAdded,
    required this.goodAdded,
    required this.summary,
  });

  final String weekStart;
  final String weekEnd;
  final int completedDdls;
  final int postponedDdls;
  final int overdueDdls;
  final int focusMinutes;
  final int focusSessions;
  final int reviewCount;
  final double? reviewAccuracy;
  final int wrongAdded;
  final int goodAdded;
  final String summary;

  /// 解析后端周报；缺失字段按零处理，避免旧接口导致整页不可用。
  factory WeeklyReport.fromJson(Map<String, dynamic> json) {
    final ddl = _map(json['ddl']);
    final focus = _map(json['focus']);
    final review = _map(json['review']);
    final questions = _map(json['questions']);
    return WeeklyReport(
      weekStart: json['week_start']?.toString() ?? '',
      weekEnd: json['week_end']?.toString() ?? '',
      completedDdls: _int(ddl['completed']),
      postponedDdls: _int(ddl['postponed']),
      overdueDdls: _int(ddl['overdue']),
      focusMinutes: _int(focus['focus_seconds']) ~/ 60,
      focusSessions: _int(focus['sessions']),
      reviewCount: _int(review['reviews']),
      reviewAccuracy: (review['accuracy'] as num?)?.toDouble(),
      wrongAdded: _int(questions['wrong_added']),
      goodAdded: _int(questions['good_added']),
      summary: json['summary']?.toString() ?? '',
    );
  }
}

/// 一项目标；量化目标只读进度，自定义目标可通过 [done] 手动更新。
class WeeklyGoal {
  const WeeklyGoal({
    required this.id,
    required this.type,
    required this.title,
    required this.target,
    required this.done,
    required this.current,
    required this.completed,
    required this.progress,
  });

  final String id;

  /// ddl_completed / focus_minutes / review_count / custom。
  final String type;
  final String title;
  final int target;
  final bool done;
  final int current;
  final bool completed;
  final double progress;

  /// 是否只能由用户手动勾选。
  bool get isCustom => type == 'custom';

  /// 新建自定义目标。
  factory WeeklyGoal.custom({required String id, required String title}) {
    return WeeklyGoal(
      id: id,
      type: 'custom',
      title: title,
      target: 1,
      done: false,
      current: 0,
      completed: false,
      progress: 0,
    );
  }

  /// 解析目标及真实进度。
  factory WeeklyGoal.fromJson(Map<String, dynamic> json) {
    return WeeklyGoal(
      id: json['id']?.toString() ?? '',
      type: json['type']?.toString() ?? 'custom',
      title: json['title']?.toString() ?? '',
      target: _int(json['target'], fallback: 1),
      done: json['done'] == true,
      current: _int(json['current']),
      completed: json['completed'] == true,
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
    );
  }

  /// 复制自定义勾选状态，不允许客户端伪造量化目标的真实进度。
  WeeklyGoal copyWith({bool? done, String? title}) {
    final nextDone = done ?? this.done;
    return WeeklyGoal(
      id: id,
      type: type,
      title: title ?? this.title,
      target: target,
      done: nextDone,
      current: isCustom ? (nextDone ? 1 : 0) : current,
      completed: isCustom ? nextDone : completed,
      progress: isCustom ? (nextDone ? 1 : 0) : progress,
    );
  }

  /// 保存目标定义；进度由后端重新计算。
  Map<String, dynamic> toSaveJson() => <String, dynamic>{
    'id': id,
    'type': type,
    'title': title,
    'target': target,
    'done': done,
  };
}

/// 某周目标、确认状态与复盘。
class WeeklyGoals {
  const WeeklyGoals({
    required this.weekStart,
    required this.weekEnd,
    required this.confirmedAt,
    required this.reflection,
    required this.goals,
    required this.completedCount,
    required this.totalCount,
  });

  final String weekStart;
  final String weekEnd;
  final String? confirmedAt;
  final String reflection;
  final List<WeeklyGoal> goals;
  final int completedCount;
  final int totalCount;

  bool get confirmed => confirmedAt != null && confirmedAt!.isNotEmpty;

  /// 解析周目标响应。
  factory WeeklyGoals.fromJson(Map<String, dynamic> json) {
    final raw = json['goals'];
    return WeeklyGoals(
      weekStart: json['week_start']?.toString() ?? '',
      weekEnd: json['week_end']?.toString() ?? '',
      confirmedAt: json['confirmed_at']?.toString(),
      reflection: json['reflection']?.toString() ?? '',
      goals: raw is List
          ? raw
                .whereType<Map>()
                .map((item) => WeeklyGoal.fromJson(Map<String, dynamic>.from(item)))
                .toList()
          : const <WeeklyGoal>[],
      completedCount: _int(json['completed_count']),
      totalCount: _int(json['total_count']),
    );
  }
}

/// 安全转换嵌套 JSON 对象。
Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

/// 安全读取整数，兼容后端数字和字符串形式。
int _int(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}
