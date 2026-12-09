/// 后端 DTO → Flutter 领域模型转换。
///
/// 后端使用 snake_case 和 UUID；界面继续使用原有模型，避免改动视觉层。
library;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../domain/models.dart';

/// 读取可空字符串
String? _string(Object? value) => value?.toString();

/// 读取整数，兼容 num / 字符串
int _int(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

/// 读取时间并转为本地时区；空值返回 null
DateTime? _dateTime(Object? value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString())?.toLocal();
}

/// HH:MM:SS → HH:MM
String _clock(Object? value) {
  final raw = _string(value);
  if (raw == null || raw.isEmpty) return '';
  return raw.length >= 5 ? raw.substring(0, 5) : raw;
}

/// 课程相关转换
extension CourseDtoX on Map<String, dynamic> {
  /// 课程 JSON 转领域对象
  Course toCourse() {
    final name = _string(this['name']) ?? '未命名课程';
    return Course(
      id: _string(this['id']) ?? '',
      name: name,
      shortName: _shortCourseName(name),
      teacher: _string(this['teacher']) ?? '',
      room: _string(this['room']) ?? '',
      colorIndex: _colorIndex(_string(this['color'])),
    );
  }
}

/// 课次 / 单日课程 occurrence 转换
extension SessionDtoX on Map<String, dynamic> {
  /// 课表 JSON 转课次。
  ///
  /// 周课次接口使用 session_id；单日/整周接口使用 occurrence_key，
  /// 临时加课可能没有 session_id，因此保留 occurrence_key 作为界面 id。
  CourseSession toCourseSession({int? fallbackWeek}) {
    return CourseSession(
      id:
          _string(this['session_id']) ??
          _string(this['id']) ??
          _string(this['occurrence_key']) ??
          '',
      courseId: _string(this['course_id']) ?? '',
      weekday: _int(this['weekday'], fallbackWeek ?? 1),
      periodStart: _int(this['period_start'], 1),
      periodEnd: _int(this['period_end'], _int(this['period_start'], 1)),
      startTime: _clock(this['start_time']),
      endTime: _clock(this['end_time']),
      weekType: _weekType(_string(this['week_type'])),
      validFromWeek: _int(this['valid_from_week'], 1),
      validToWeek: _int(this['valid_to_week'], 40),
      occurrenceStatus: _string(this['status']) ?? 'scheduled',
      changed: this['changed'] as bool? ?? false,
      changeNote: _string(this['change_note']),
    );
  }
}

/// 学期转换
extension SemesterDtoX on Map<String, dynamic> {
  /// 学期 JSON 转领域对象
  Semester toSemester() {
    return Semester(
      id: _string(this['id']) ?? '',
      name: _string(this['name']) ?? '当前学期',
      startDate: _dateTime(this['start_date']) ?? DateTime.now(),
      totalWeeks: _int(this['total_weeks'], 20),
    );
  }
}

/// DDL 转换
extension DdlDtoX on Map<String, dynamic> {
  /// 后端待办转领域模型
  Ddl toDdl() {
    final hardness = _string(this['hardness']);
    final status = switch (_string(this['status'])) {
      'completed' => DdlStatus.done,
      'postponed' => DdlStatus.postponed,
      'dismissed' => DdlStatus.abandoned,
      _ => DdlStatus.pending,
    };
    final source = switch (_string(this['source'])) {
      'notice' => DdlSource.notice,
      'minutes' => DdlSource.minutes,
      'material' => DdlSource.material,
      _ => DdlSource.manual,
    };
    return Ddl(
      id: _string(this['id']) ?? '',
      title: _string(this['title']) ?? '未命名待办',
      dueAt: _dateTime(this['due_at']),
      courseId: _string(this['course_id']),
      priority: hardness == 'hard' ? DdlPriority.hard : DdlPriority.soft,
      status: status,
      detail: _string(this['description']) ?? _string(this['evidence']),
      source: source,
      sourceRef: _string(this['source_id']),
    );
  }
}

/// 用户转换
extension UserDtoX on Map<String, dynamic> {
  /// 用户 JSON 转领域模型；学习画像由另一个接口补充
  User toUser({Map<String, dynamic>? profile}) {
    final displayName = _string(this['display_name']);
    final email = _string(this['email']) ?? '';
    return User(
      id: _string(this['id']) ?? '',
      email: email,
      nickname: displayName == null || displayName.isEmpty
          ? email.split('@').first
          : displayName,
      major: _string(profile?['major']),
      grade: _string(profile?['grade']),
      dailyTranscribeLimitMin: _int(this['daily_recording_minutes'], 180),
      dailyNudgeLimit: _int(this['daily_push_limit'], 3),
      dailyBriefing: this['preferences'] is Map
          ? (this['preferences'] as Map)['daily_briefing'] != false
          : true,
      nightMute: this['preferences'] is Map
          ? (this['preferences'] as Map)['quiet_enabled'] != false &&
                this['quiet_start'] != null &&
                this['quiet_end'] != null
          : this['quiet_start'] != null && this['quiet_end'] != null,
      autoRecord:
          this['preferences'] is Map &&
          (this['preferences'] as Map)['auto_record'] == true,
    );
  }
}

/// 通知转换
extension NoticeDtoX on Map<String, dynamic> {
  /// 后端通知转五节模型。
  ///
  /// 后端可能有多个 task item；每个 item 映射为一条 action 字段，
  /// UI 可逐项勾选。截止时间、材料、冲突和证据来自 parsed_result。
  Notice toNotice({String? courseName}) {
    final parsed = this['parsed_result'];
    final result = parsed is Map<String, dynamic>
        ? parsed
        : parsed is Map
        ? Map<String, dynamic>.from(parsed)
        : <String, dynamic>{};
    final itemsRaw = this['items'];
    final items = itemsRaw is List
        ? itemsRaw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : <Map<String, dynamic>>[];

    final deadline = _asMap(result['deadline']);
    final materials = _asMap(result['materials']);
    final conflicts = _asMap(result['conflicts']);
    final evidence = _asMap(result['evidence']);
    final taskSection = _asMap(result['task']);

    final fields = <NoticeField>[];
    final firstItem = items.firstOrNull;
    final deadlineText =
        _string(deadline['text']) ??
        _string(firstItem?['due_text']) ??
        _formatDueAt(_string(firstItem?['due_at']));
    fields.add(
      NoticeField(
        kind: NoticeFieldKind.deadline,
        value: deadlineText,
        quote: _string(deadline['evidence']) ?? _string(firstItem?['evidence']),
        selected: items.any((i) => i['selected'] == true),
        itemId: firstItem == null ? null : _string(firstItem['id']),
        dueAt: _dateTime(deadline['due_at']) ?? _dateTime(firstItem?['due_at']),
        confirmed:
            items.isNotEmpty && items.every((i) => i['confirmed'] == true),
      ),
    );

    if (items.isNotEmpty) {
      for (final item in items) {
        fields.add(
          NoticeField(
            kind: NoticeFieldKind.action,
            itemId: _string(item['id']),
            value: _string(item['title']),
            quote: _string(item['evidence']),
            selected: item['selected'] == true && item['confirmed'] != true,
            dueAt: _dateTime(item['due_at']),
            confirmed: item['confirmed'] == true,
          ),
        );
      }
    } else {
      final taskItems = _asList(taskSection['items']);
      final taskText = taskItems
          .map((e) => _asMap(e)['title'])
          .whereType<String>()
          .join('\n');
      fields.add(
        NoticeField(
          kind: NoticeFieldKind.action,
          value: taskText.isEmpty ? null : taskText,
          quote: _string(taskSection['evidence']),
          selected: false,
        ),
      );
    }

    fields
      ..add(
        NoticeField(
          kind: NoticeFieldKind.materials,
          value: _string(materials['text']),
          quote: _string(materials['evidence']),
          selected: false,
        ),
      )
      ..add(
        NoticeField(
          kind: NoticeFieldKind.conflict,
          value: _string(conflicts['reported_text']),
          quote: _string(conflicts['evidence']),
          selected: false,
        ),
      );

    final quotes = _asList(evidence['quotes']);
    fields.add(
      NoticeField(
        kind: NoticeFieldKind.evidence,
        value: quotes.whereType<String>().join('\n'),
        selected: true,
      ),
    );

    final rawSourceLabel = _string(this['source_label'])?.trim();
    final sourceLabel = _friendlyNoticeSource(rawSourceLabel);
    final sourceType = switch (_string(this['source_type'])) {
      'wechat' => '班群通知',
      'screenshot' => '截图识别的通知',
      'manual' => '手动补充',
      'paste' => '粘贴通知',
      _ => '新通知',
    };

    return Notice(
      id: _string(this['id']) ?? '',
      source:
          sourceLabel ??
          (courseName == null ? sourceType : '$sourceType · $courseName'),
      rawText: _string(this['raw_text']) ?? '',
      parsedAt: _dateTime(this['created_at']) ?? DateTime.now(),
      confirmedAt: _dateTime(this['confirmed_at']),
      fields: fields,
    );
  }
}

/// 录音 + 纪要 JSON 转课堂纪要
Minutes minutesFromRecording({
  required Map<String, dynamic> recording,
  required Map<String, dynamic> minute,
  List<Map<String, dynamic>> transcript = const [],
  Set<int> confirmedTodoIndexes = const <int>{},
}) {
  final recordingId = _string(recording['id']) ?? '';
  final todosRaw = _asList(minute['todos']);
  final todos = <MinutesTodo>[];
  for (var i = 0; i < todosRaw.length; i++) {
    final item = _asMap(todosRaw[i]);
    todos.add(
      MinutesTodo(
        text: _string(item['title']) ?? '未命名待办',
        quote: _string(item['evidence']) ?? '',
        dueAt: _dateTime(item['due_at']),
        confirmed:
            confirmedTodoIndexes.contains(i) || item['confirmed'] == true,
      ),
    );
  }

  final emphasisRaw = _asList(minute['emphasis']);
  final emphasis = emphasisRaw
      .map((item) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          return EmphasisPoint(
            text: _string(map['text']) ?? '',
            quote: _string(map['evidence']) ?? _string(map['quote']) ?? '',
          );
        }
        return EmphasisPoint(text: item.toString(), quote: '');
      })
      .where((e) => e.text.isNotEmpty)
      .toList();

  final segments = transcript.map((item) {
    return TranscriptSegment(
      startMs: _int(item['start_ms']),
      endMs: _int(item['end_ms']),
      text: _string(item['text']) ?? '',
    );
  }).toList();

  return Minutes(
    // 详情、确认接口都以 recording_id 为主键，因此这里使用录音 id。
    id: recordingId,
    minuteId: _string(minute['id']),
    courseId: _string(recording['course_id']) ?? '',
    recordedAt: _dateTime(recording['started_at']) ?? DateTime.now(),
    durationSec: _int(recording['duration_sec']),
    topic: _string(minute['topic']) ?? _string(minute['summary']) ?? '课堂纪要',
    keyPoints: _stringList(minute['key_points']),
    emphasis: emphasis,
    todos: todos,
    keywords: _stringList(minute['keywords']),
    transcript: segments,
  );
}

/// 通知 JSON 转主动提醒
ProactiveNudge nudgeFromNotification(Map<String, dynamic> json) {
  final payload = _asMap(json['payload']);
  final type = _string(json['type']) ?? '';
  final kind = switch (type) {
    'minutes_ready' || 'minute_ready' => NudgeKind.minutesReady,
    'notice_pending' || 'notice' => NudgeKind.noticePending,
    'class_soon' || 'class_start' => NudgeKind.classSoon,
    'exam_soon' => NudgeKind.examSoon,
    'schedule_conflict' => NudgeKind.conflict,
    _ => NudgeKind.ddlWarn,
  };
  final feedback = switch (_string(json['feedback'])) {
    'useful' => NudgeFeedback.useful,
    'not_useful' || 'useless' => NudgeFeedback.useless,
    _ => null,
  };
  return ProactiveNudge(
    id: _string(json['id']) ?? '',
    text: _string(json['body']) ?? _string(json['title']) ?? '',
    kind: kind,
    createdAt: _dateTime(json['created_at']) ?? DateTime.now(),
    highlights: _stringList(payload['highlights']),
    relatedDdlId:
        _string(payload['ddl_id']) ?? _string(payload['related_ddl_id']),
    relatedCourseId: _string(payload['course_id']),
    feedback: feedback,
  );
}

/// 后端颜色 → 现有课程色板索引（取 RGB 距离最近者）
int _colorIndex(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return 0;
  final value = int.parse(hex.substring(1), radix: 16);
  final color = Color(value | 0xFF000000);
  var best = 0;
  var bestDistance = double.infinity;
  for (var i = 0; i < CoursePalette.light.length; i++) {
    final candidate = CoursePalette.light[i];
    final dr = (color.r - candidate.r).abs();
    final dg = (color.g - candidate.g).abs();
    final db = (color.b - candidate.b).abs();
    final distance = dr * dr + dg * dg + db * db;
    if (distance < bestDistance) {
      bestDistance = distance;
      best = i;
    }
  }
  return best;
}

/// 把联调或默认来源名换成学生能看懂的说法；真实群名保持不变。
String? _friendlyNoticeSource(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  const replacements = <String, String>{
    'AI联调测试': '班群通知',
    'AI 联调测试': '班群通知',
    '手动填写': '手动补充',
    '手动粘贴': '粘贴通知',
    'manual': '手动补充',
    'paste': '粘贴通知',
  };
  return replacements[raw] ?? raw;
}

/// 课程短名：优先去掉常见后缀，保证格子里不出现长名称
String _shortCourseName(String name) {
  final clean = name.split(RegExp(r'[（(]')).first.trim();
  const replacements = <String, String>{
    '高等数学': '高数',
    '大学英语': '英语',
    '数据结构与算法': '数据结构',
    '创新创业导论': '双创',
    '线性代数': '线代',
    '大学物理': '物理',
  };
  for (final entry in replacements.entries) {
    if (clean.contains(entry.key)) return entry.value;
  }
  return clean.length <= 4 ? clean : clean.substring(0, 4);
}

/// 周次枚举
WeekType _weekType(String? raw) => switch (raw) {
  'odd' => WeekType.odd,
  'even' => WeekType.even,
  _ => WeekType.all,
};

/// 格式化 ISO 截止时间为 MM 月 DD 日 HH:mm
String? _formatDueAt(String? raw) {
  final date = _dateTime(raw);
  if (date == null) return null;
  return '${date.month} 月 ${date.day} 日 '
      '${date.hour.toString().padLeft(2, '0')}:'
      '${date.minute.toString().padLeft(2, '0')}';
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<dynamic> _asList(Object? value) => value is List ? value : const [];

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return value
      .map((item) {
        if (item is String) return item;
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          return _string(map['text']) ?? _string(map['title']);
        }
        return null;
      })
      .whereType<String>()
      .where((item) => item.trim().isNotEmpty)
      .toList();
}
