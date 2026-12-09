/// 学委 · Mock Repository 实现
///
/// 所有实现都带一点人为延迟，模拟真实网络请求，
/// 这样骨架屏、加载态、错误态都能在开发期被真实触发。
library;

import '../../domain/auth.dart';
import '../../domain/legal.dart';
import '../../domain/models.dart';
import '../../domain/repositories.dart';
import '../remote/api_client.dart';
import 'mock_data.dart';

/// 模拟网络延迟
Future<void> _delay([int ms = 260]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

/// 认证
class MockAuthRepository implements AuthRepository {
  MockAuthRepository(this._data);

  final MockData _data;

  /// 演示模式默认已登录，直接进入主界面；退出后可走完整登录流程。
  bool _signedIn = true;

  /// 演示模式内存中的学习记忆，不写入真实账号。
  LearningMemory _learningMemory = LearningMemory.empty;

  @override
  Future<bool> hasSession() async {
    await _delay(120);
    return _signedIn;
  }

  @override
  Future<User> signIn({required String email, required String password}) async {
    await _delay(520);
    if (email.trim().isEmpty || password.length < 6) {
      throw const AuthException('邮箱不能为空，密码至少 6 位');
    }
    _signedIn = true;
    return _data.user;
  }

  @override
  Future<EmailCodeSentResult> sendEmailCode({required String email}) async {
    await _delay(360);
    if (email.trim().isEmpty) {
      throw const AuthException('请输入邮箱');
    }
    // 仅演示模式返回固定调试码，不代表后端真的发送了邮件。
    return const EmailCodeSentResult(
      sent: false,
      expireMinutes: 5,
      resendAfter: 60,
      debugCode: '123456',
    );
  }

  @override
  Future<User> signInWithCode({
    required String email,
    required String code,
    String? deviceName,
  }) async {
    await _delay(420);
    if (email.trim().isEmpty || code.trim() != '123456') {
      throw const AuthException('验证码错误或已过期；演示验证码为 123456');
    }
    _signedIn = true;
    return _data.user;
  }

  @override
  Future<RegistrationStatus> registrationStatus() async {
    await _delay(120);
    return const RegistrationStatus(enabled: true, mode: RegistrationMode.open);
  }

  @override
  Future<User> signUp({
    required String email,
    required String password,
    String? displayName,
    String? deviceName,
  }) async {
    await _delay(520);
    if (email.trim().isEmpty || password.length < 8) {
      throw const AuthException('请填写邮箱，并设置至少 8 位的密码');
    }
    _signedIn = true;
    return _data.user;
  }

  @override
  Future<void> signOut() async {
    await _delay(180);
    _signedIn = false;
  }

  @override
  Future<User?> currentUser() async {
    await _delay(120);
    return _signedIn ? _data.user : null;
  }

  @override
  Future<User> updatePreferences({
    bool? dailyBriefing,
    bool? nightMute,
    bool? autoRecord,
  }) async {
    return _data.user;
  }

  @override
  Future<LearningMemory> getLearningMemory() async => _learningMemory;

  @override
  Future<LearningMemory> saveLearningMemory(LearningMemory memory) async {
    _learningMemory = memory;
    return memory;
  }

  @override
  Future<String> exportAccountData() async {
    throw const ApiException(
      code: 'MOCK_EXPORT_UNAVAILABLE',
      message: '演示模式不提供真实数据导出，请连接后端后再试',
    );
  }

  @override
  Future<void> deletePermanently({
    required String password,
    required String confirmation,
  }) async {
    throw const ApiException(
      code: 'MOCK_DELETE_UNAVAILABLE',
      message: '演示模式不能永久注销真实账号',
    );
  }
}

/// 演示模式的法律仓库：不请求真实后端，协议视为已确认。
class MockLegalRepository implements LegalRepository {
  static const LegalStatus _confirmed = LegalStatus(
    requiredVersions: <String, String>{
      'terms': kCurrentPrivacyVersion,
      'privacy': kCurrentPrivacyVersion,
    },
    accepted: <String, bool>{'terms': true, 'privacy': true},
    needsAcceptance: false,
    latestAgeGroup: 'adult',
  );

  @override
  Future<LegalDocument> document(LegalDocumentType type) async {
    return LegalDocument(
      documentType: type.apiValue,
      title: type.displayName,
      version: kCurrentPrivacyVersion,
      effectiveDate: '2026-12-06',
      sections: <LegalSection>[
        LegalSection(
          heading: '演示模式说明',
          paragraphs: <String>[
            '当前为本地演示数据，不会向服务器上传或保存你的协议确认信息。',
            '连接真实后端后，这里会展示完整、最新的${type.displayName}。',
          ],
        ),
      ],
    );
  }

  @override
  Future<LegalStatus> status() async => _confirmed;

  @override
  Future<LegalStatus> accept({
    required String termsVersion,
    required String privacyVersion,
    required String ageGroup,
    required bool guardianConfirmed,
  }) async => _confirmed;
}

/// 认证异常
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 学期
class MockSemesterRepository implements SemesterRepository {
  MockSemesterRepository(this._data);

  final MockData _data;

  @override
  Future<Semester> current() async {
    await _delay();
    return _data.semester;
  }

  @override
  Future<List<Semester>> all() async {
    await _delay();
    return <Semester>[_data.semester];
  }
}

/// 课表
class MockTimetableRepository implements TimetableRepository {
  MockTimetableRepository(this._data);

  final MockData _data;
  final List<Course> _courses = <Course>[];
  final List<CourseSession> _sessions = <CourseSession>[];
  bool _hydrated = false;

  void _ensureHydrated() {
    if (_hydrated) return;
    _courses
      ..clear()
      ..addAll(_data.courses);
    _sessions
      ..clear()
      ..addAll(_data.sessions);
    _hydrated = true;
  }

  @override
  Future<List<Course>> courses() async {
    await _delay();
    _ensureHydrated();
    return List<Course>.unmodifiable(_courses);
  }

  @override
  Future<List<CourseSession>> todaySessions(DateTime now) async {
    await _delay();
    _ensureHydrated();
    final week = _data.semester.weekOf(now).clamp(1, _data.semester.totalWeeks);
    final result =
        _sessions
            .where((s) => s.weekday == now.weekday && s.activeInWeek(week))
            .toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));
    return List<CourseSession>.unmodifiable(result);
  }

  @override
  Future<List<CourseSession>> sessionsOfWeek(int week) async {
    await _delay();
    _ensureHydrated();
    final result = _sessions.where((s) => s.activeInWeek(week)).toList()
      ..sort((a, b) {
        final byDay = a.weekday.compareTo(b.weekday);
        return byDay != 0 ? byDay : a.periodStart.compareTo(b.periodStart);
      });
    return List<CourseSession>.unmodifiable(result);
  }

  @override
  Future<Course> addCourse(Course course, List<CourseSession> sessions) async {
    await _delay(380);
    _ensureHydrated();
    _courses.add(course);
    _sessions.addAll(sessions);
    return course;
  }

  @override
  Future<TimetableCandidates> recognizeImage(String filePath) async {
    throw const ApiException(
      code: 'MOCK_OCR_UNAVAILABLE',
      message: '演示模式不识别真实课表截图，请连接后端',
    );
  }

  @override
  Future<TimetableCandidates> importSpreadsheet(String filePath) async {
    throw const ApiException(
      code: 'MOCK_EXCEL_UNAVAILABLE',
      message: '演示模式不解析真实 Excel，请连接后端',
    );
  }

  @override
  Future<void> importCandidates(
    String semesterId,
    List<Map<String, dynamic>> courses,
  ) async {}

  @override
  Future<void> createOverride(Map<String, dynamic> body) async {}
}

/// 待办
class MockDdlRepository implements DdlRepository {
  MockDdlRepository(this._data);

  final MockData _data;
  final List<Ddl> _items = <Ddl>[];
  bool _hydrated = false;

  void _ensureHydrated() {
    if (_hydrated) return;
    _items
      ..clear()
      ..addAll(_data.ddls);
    _hydrated = true;
  }

  @override
  Future<List<Ddl>> all() async {
    await _delay();
    _ensureHydrated();
    final sorted = List<Ddl>.from(_items)
      ..sort((a, b) {
        final ad = a.dueAt, bd = b.dueAt;
        if (ad == null && bd == null) return 0;
        if (ad == null) return 1;
        if (bd == null) return -1;
        return ad.compareTo(bd);
      });
    return List<Ddl>.unmodifiable(sorted);
  }

  @override
  Future<List<Ddl>> today(DateTime now) async {
    await _delay();
    _ensureHydrated();
    final end = DateTime(now.year, now.month, now.day + 2);
    final result =
        _items
            .where(
              (d) =>
                  d.status == DdlStatus.pending &&
                  (d.dueAt == null || d.dueAt!.isBefore(end)),
            )
            .toList()
          ..sort((a, b) {
            final ad = a.dueAt, bd = b.dueAt;
            if (ad == null && bd == null) return 0;
            if (ad == null) return 1;
            if (bd == null) return -1;
            return ad.compareTo(bd);
          });
    return List<Ddl>.unmodifiable(result);
  }

  @override
  Future<Ddl> getById(String id) async {
    await _delay(80);
    _ensureHydrated();
    final item = _items.where((ddl) => ddl.id == id).firstOrNull;
    if (item == null) throw StateError('待办不存在');
    return item;
  }

  @override
  Future<Ddl> toggleDone(String id, {bool? currentlyDone}) async {
    await _delay(140);
    _ensureHydrated();
    final index = _items.indexWhere((d) => d.id == id);
    if (index < 0) throw StateError('待办不存在：$id');
    final old = _items[index];
    final next = Ddl(
      id: old.id,
      title: old.title,
      dueAt: old.dueAt,
      courseId: old.courseId,
      priority: old.priority,
      status: old.status == DdlStatus.done ? DdlStatus.pending : DdlStatus.done,
      detail: old.detail,
      source: old.source,
      sourceRef: old.sourceRef,
    );
    _items[index] = next;
    return next;
  }

  @override
  Future<Ddl> add(Ddl ddl) async {
    await _delay(320);
    _ensureHydrated();

    // 同一来源重复确认时更新原待办，不制造重复卡片，也不重置完成状态。
    if (ddl.sourceRef != null) {
      final index = _items.indexWhere((d) => d.sourceRef == ddl.sourceRef);
      if (index >= 0) {
        final old = _items[index];
        final next = Ddl(
          id: old.id,
          title: ddl.title,
          dueAt: ddl.dueAt,
          courseId: ddl.courseId,
          priority: ddl.priority,
          status: old.status,
          detail: ddl.detail,
          source: ddl.source,
          sourceRef: ddl.sourceRef,
        );
        _items[index] = next;
        return next;
      }
    }

    _items.add(ddl);
    return ddl;
  }

  @override
  Future<Ddl> update(
    String id, {
    String? title,
    DateTime? dueAt,
    String? courseId,
    DdlPriority? priority,
  }) async {
    await _delay(180);
    _ensureHydrated();
    final index = _items.indexWhere((item) => item.id == id);
    if (index < 0) throw StateError('待办不存在：$id');
    final old = _items[index];
    final next = Ddl(
      id: old.id,
      title: title ?? old.title,
      dueAt: dueAt ?? old.dueAt,
      courseId: courseId ?? old.courseId,
      priority: priority ?? old.priority,
      status: old.status,
      detail: old.detail,
      source: old.source,
      sourceRef: old.sourceRef,
    );
    _items[index] = next;
    return next;
  }

  @override
  Future<Ddl> postpone(String id, DateTime dueAt, {String? reason}) {
    return update(id, dueAt: dueAt);
  }

  @override
  Future<void> delete(String id) async {
    await _delay(120);
    _ensureHydrated();
    _items.removeWhere((item) => item.id == id);
  }
}

/// 主动提醒
class MockNudgeRepository implements NudgeRepository {
  MockNudgeRepository(this._data);

  final MockData _data;
  final List<ProactiveNudge> _items = <ProactiveNudge>[];
  bool _hydrated = false;

  void _ensureHydrated() {
    if (_hydrated) return;
    _items
      ..clear()
      ..addAll(_data.nudges);
    _hydrated = true;
  }

  @override
  Future<List<ProactiveNudge>> today(DateTime now) async {
    await _delay();
    _ensureHydrated();
    return List<ProactiveNudge>.unmodifiable(_items);
  }

  @override
  Future<void> feedback(String id, NudgeFeedback feedback) async {
    await _delay(160);
    _ensureHydrated();
    final index = _items.indexWhere((n) => n.id == id);
    if (index < 0) return;
    _items[index] = _items[index].copyWith(feedback: feedback);
  }

  @override
  Future<({int sent, int limit})> todayQuota(DateTime now) async {
    await _delay(120);
    _ensureHydrated();
    return (sent: _items.length, limit: _data.user.dailyNudgeLimit);
  }
}

/// 录音与纪要
class MockRecordingRepository implements RecordingRepository {
  MockRecordingRepository(this._data, {this.ddlRepository});

  final MockData _data;
  final DdlRepository? ddlRepository;
  final Map<String, Minutes> _confirmedTodos = <String, Minutes>{};

  /// 演示模式下已删除的录音 id，仅保存在本次进程内，避免删除后列表仍显示。
  final Set<String> _deletedRecordingIds = <String>{};

  @override
  Future<String> startRecording({
    required String clientRecordingId,
    String? courseId,
    String? sessionId,
    required DateTime startedAt,
    String asrMode = 'audio_only',
    String purpose = 'class',
    bool participantsConfirmed = false,
    bool uploadConfirmed = false,
    bool aiProcessingConfirmed = false,
    String? privacyVersion,
    String? consentScopeVersion,
  }) async => 'mock_$clientRecordingId';

  @override
  Future<void> confirmAiProcessing(String recordingId) async {}

  @override
  Future<void> stopRecording(String recordingId, int durationSec) async {}

  @override
  Future<void> uploadAudio(String recordingId, String filePath) async {}

  @override
  Future<String> transcribe(String recordingId, {bool force = false}) async {
    return 'completed';
  }

  @override
  Future<Minutes> generateMinute(String recordingId) async {
    return minutesById(recordingId);
  }

  @override
  Future<String> downloadAudio(String recordingId) async {
    throw const ApiException(
      code: 'MOCK_AUDIO_UNAVAILABLE',
      message: '演示模式没有真实录音文件',
    );
  }

  @override
  Future<String> downloadAudioAs(String recordingId, String fileName) =>
      downloadAudio(recordingId);

  @override
  Future<void> deleteRecording(String recordingId) async {
    await _delay(120);
    _deletedRecordingIds.add(recordingId);
    _confirmedTodos.remove(recordingId);
  }

  @override
  Future<void> saveTranscript(
    String recordingId,
    List<TranscriptSegment> segments,
  ) async {}

  @override
  Future<List<Minutes>> minutesList() async {
    await _delay();
    final sorted =
        _data.minutesList
            .where((minutes) => !_deletedRecordingIds.contains(minutes.id))
            .toList()
          ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    return List<Minutes>.unmodifiable(
      sorted.map((m) => _confirmedTodos[m.id] ?? m),
    );
  }

  @override
  Future<List<Minutes>> minutesOfCourse(String courseId) async {
    await _delay();
    final result =
        _data.minutesList
            .where(
              (m) =>
                  m.courseId == courseId &&
                  !_deletedRecordingIds.contains(m.id),
            )
            .toList()
          ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    return List<Minutes>.unmodifiable(result);
  }

  @override
  Future<Minutes> minutesById(String id) async {
    await _delay(200);
    if (_deletedRecordingIds.contains(id)) {
      throw StateError('纪要已删除：$id');
    }
    final minutes = _data.minutesList.firstWhere(
      (m) => m.id == id,
      orElse: () => throw StateError('纪要不存在：$id'),
    );
    return _confirmedTodos[id] ?? minutes;
  }

  @override
  Future<Minutes> confirmTodo(String minutesId, int todoIndex) async {
    await _delay(260);
    final original = _data.minutesList.firstWhere((m) => m.id == minutesId);
    final current = _confirmedTodos[minutesId] ?? original;
    if (todoIndex < 0 || todoIndex >= current.todos.length) {
      throw RangeError.index(todoIndex, current.todos);
    }
    final todo = current.todos[todoIndex];
    if (todo.dueAt == null) {
      throw StateError('这条待办还没有明确截止时间，请先补充后再写入。');
    }

    // 同一项只写入一次，避免重复点击产生重复 DDL。
    if (!todo.confirmed) {
      final ddlRepo = ddlRepository;
      if (ddlRepo != null) {
        await ddlRepo.add(
          Ddl(
            id: 'ddl_min_${minutesId}_$todoIndex',
            title: todo.text,
            dueAt: todo.dueAt!,
            courseId: original.courseId,
            priority: DdlPriority.soft,
            detail: todo.quote,
            source: DdlSource.minutes,
            sourceRef: 'minutes:${minutesId}_$todoIndex',
          ),
        );
      }
    }

    final nextTodos = List<MinutesTodo>.from(current.todos);
    nextTodos[todoIndex] = todo.copyWith(confirmed: true);
    final next = current.copyWith(todos: nextTodos);
    _confirmedTodos[minutesId] = next;
    return next;
  }

  @override
  Future<List<RecordingSummary>> recordings() async => const [];

  @override
  Future<TranscribeUsage> usageToday() async {
    await _delay(160);
    return _data.usage;
  }
}

/// 通知
class MockNoticeRepository implements NoticeRepository {
  MockNoticeRepository(this._data, {this.ddlRepository});

  final MockData _data;
  final DdlRepository? ddlRepository;
  final List<Notice> _items = <Notice>[];
  bool _hydrated = false;

  void _ensureHydrated() {
    if (_hydrated) return;
    _items
      ..clear()
      ..addAll(_data.notices);
    _hydrated = true;
  }

  @override
  Future<List<Notice>> all() async {
    await _delay();
    _ensureHydrated();
    final sorted = List<Notice>.from(_items)
      ..sort((a, b) => b.parsedAt.compareTo(a.parsedAt));
    return List<Notice>.unmodifiable(sorted);
  }

  @override
  Future<List<Notice>> pending() async {
    await _delay();
    _ensureHydrated();
    final result = _items.where((n) => !n.isConfirmed).toList()
      ..sort((a, b) => b.parsedAt.compareTo(a.parsedAt));
    return List<Notice>.unmodifiable(result);
  }

  @override
  Future<int> pendingCount() async {
    final items = await pending();
    return items.length;
  }

  @override
  Future<Notice> parseRawText(String rawText, {String source = '手动粘贴'}) async {
    await _delay(650);
    _ensureHydrated();
    final text = rawText.trim();
    if (text.isEmpty) throw ArgumentError('通知原文不能为空');

    // 这里是可离线演示的规则提取；接入后端后由真实解析服务替换，
    // 界面仍然只认固定五节，原文没提取到就保持 null。
    final deadline = _extractDeadlineText(text);
    final action = _sentenceContaining(text, <String>[
      '提交',
      '完成',
      '交给',
      '参加',
      '考试',
      '调到',
      '改到',
      '停课',
      '上课',
    ]);
    final materials = _sentenceContaining(text, <String>[
      '纸质',
      '打印',
      '复印件',
      '身份证',
      '学生证',
      '教材',
      '答题卡',
      '草稿纸',
      '照片',
    ]);
    final hasScheduleChange = text.contains(RegExp(r'调课|改到|调到|停课|考试'));
    final inferredSource = _inferNoticeSource(text, source);

    final notice = Notice(
      id: 'nt_manual_${DateTime.now().microsecondsSinceEpoch}',
      source: inferredSource,
      rawText: text,
      parsedAt: DateTime.now(),
      fields: <NoticeField>[
        NoticeField(
          kind: NoticeFieldKind.deadline,
          value: deadline,
          quote: deadline == null
              ? null
              : _sentenceContaining(text, [deadline]),
          selected: deadline != null,
        ),
        NoticeField(
          kind: NoticeFieldKind.action,
          value: action,
          quote: action,
          selected: action != null,
        ),
        NoticeField(
          kind: NoticeFieldKind.materials,
          value: materials,
          quote: materials,
          selected: false,
        ),
        NoticeField(
          kind: NoticeFieldKind.conflict,
          value: hasScheduleChange ? '需结合本周课表确认' : null,
          selected: false,
        ),
        NoticeField(
          kind: NoticeFieldKind.evidence,
          value: text,
          selected: true,
        ),
      ],
    );
    _items.insert(0, notice);
    return notice;
  }

  /// 提取通知中的第一个明确时间表达；没有时间就返回 null
  String? _extractDeadlineText(String text) {
    final pattern = RegExp(
      r'(?:(?:今天|今晚|明天|明晚|后天)\s*)?'
      r'(?:\d{1,2}\s*月\s*\d{1,2}\s*日\s*)?'
      r'\d{1,2}\s*[:：]\s*\d{2}'
      r'(?:\s*(?:之前|以前|前|截止))?',
    );
    final match = pattern.firstMatch(text);
    return match?.group(0)?.trim().replaceAll('：', ':');
  }

  /// 找到包含任一关键词的句子，作为可回溯的原文依据
  String? _sentenceContaining(String text, List<String> keywords) {
    final sentences = text.split(RegExp(r'(?<=[。！？；\n])'));
    for (final sentence in sentences) {
      final trimmed = sentence.trim();
      if (trimmed.isEmpty) continue;
      if (keywords.any(trimmed.contains)) return trimmed;
    }
    return null;
  }

  /// 根据课程名或简称猜测通知来源，仅用于列表展示
  String _inferNoticeSource(String text, String fallback) {
    for (final course in _data.courses) {
      if (text.contains(course.name) || text.contains(course.shortName)) {
        return '$fallback · ${course.name}';
      }
    }
    return fallback;
  }

  @override
  Future<Notice> createManual({
    required String rawText,
    required String title,
    required String evidence,
    DateTime? dueAt,
    String? dueText,
  }) async {
    final now = DateTime.now();
    final notice = Notice(
      id: 'nt_manual_${now.microsecondsSinceEpoch}',
      source: '手动填写',
      rawText: rawText,
      parsedAt: now,
      fields: <NoticeField>[
        NoticeField(
          kind: NoticeFieldKind.deadline,
          value: dueText ?? _formatManualDue(dueAt),
          quote: evidence,
          selected: dueAt != null,
          dueAt: dueAt,
        ),
        NoticeField(
          kind: NoticeFieldKind.action,
          value: title,
          quote: evidence,
          selected: true,
          dueAt: dueAt,
        ),
        const NoticeField(
          kind: NoticeFieldKind.materials,
          value: null,
          selected: false,
        ),
        const NoticeField(
          kind: NoticeFieldKind.conflict,
          value: null,
          selected: false,
        ),
        NoticeField(
          kind: NoticeFieldKind.evidence,
          value: evidence,
          selected: true,
        ),
      ],
    );
    _items.insert(0, notice);
    return notice;
  }

  /// Mock 手动截止时间展示
  String? _formatManualDue(DateTime? dueAt) {
    if (dueAt == null) return null;
    return '${dueAt.month} 月 ${dueAt.day} 日 '
        '${dueAt.hour.toString().padLeft(2, '0')}:'
        '${dueAt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Future<String> recognizeImage(String filePath) async {
    throw const ApiException(
      code: 'MOCK_OCR_UNAVAILABLE',
      message: '演示模式不识别真实通知截图，请连接后端',
    );
  }

  @override
  Future<Notice> confirm(String id, List<NoticeField> fields) async {
    await _delay(420);
    _ensureHydrated();
    final index = _items.indexWhere((n) => n.id == id);
    if (index < 0) throw StateError('通知不存在：$id');
    final old = _items[index];
    // 已确认的通知不重复写入待办。
    if (old.isConfirmed) return old;

    final selected = fields.where((f) => f.selected).toList();
    final actionField = selected
        .where((f) => f.kind == NoticeFieldKind.action && !f.isMissing)
        .firstOrNull;
    final deadlineField = selected
        .where((f) => f.kind == NoticeFieldKind.deadline && !f.isMissing)
        .firstOrNull;
    final dueAt = _parseDeadline(deadlineField?.value);

    if (actionField != null && dueAt != null) {
      await ddlRepository?.add(
        Ddl(
          id: 'ddl_notice_$id',
          title: actionField.value!,
          dueAt: dueAt,
          courseId: _guessCourseId(old.source),
          priority: DdlPriority.hard,
          detail: actionField.quote ?? old.rawText,
          source: DdlSource.notice,
          sourceRef: 'notice:$id',
        ),
      );
    }

    final next = Notice(
      id: old.id,
      source: old.source,
      rawText: old.rawText,
      parsedAt: old.parsedAt,
      fields: fields,
      confirmedAt: DateTime.now(),
    );
    _items[index] = next;
    return next;
  }

  /// 把「今天 23:59 / 明天 08:00 / 12 月 10 日 23:59」转成具体时间。
  /// 解析不了时返回 null，绝不凭空编造截止日期。
  DateTime? _parseDeadline(String? raw) {
    if (raw == null) return null;
    final clock = DateTime.now();
    final timeMatch = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(raw);
    if (timeMatch == null) return null;
    final hour = int.parse(timeMatch.group(1)!);
    final minute = int.parse(timeMatch.group(2)!);

    final dateMatch = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*日').firstMatch(raw);
    if (dateMatch != null) {
      final month = int.parse(dateMatch.group(1)!);
      final day = int.parse(dateMatch.group(2)!);
      var year = clock.year;
      // 日期已经过去时，通常指明年的截止时间。
      if (DateTime(
        year,
        month,
        day,
      ).isBefore(DateTime(clock.year, clock.month, clock.day))) {
        year++;
      }
      return DateTime(year, month, day, hour, minute);
    }

    var base = DateTime(clock.year, clock.month, clock.day);
    if (raw.contains('后天')) {
      base = base.add(const Duration(days: 2));
    } else if (raw.contains('明天')) {
      base = base.add(const Duration(days: 1));
    }
    return DateTime(base.year, base.month, base.day, hour, minute);
  }

  /// 根据通知来源粗略匹配课程；匹配不到时返回 null。
  String? _guessCourseId(String source) {
    for (final course in _data.courses) {
      if (source.contains(course.name)) return course.id;
    }
    if (source.contains('高等数学')) return 'c_math';
    if (source.contains('数据结构')) return 'c_ds';
    if (source.contains('大学英语')) return 'c_eng';
    if (source.contains('大学物理')) return 'c_phy';
    return null;
  }
}
