/// 基于真实后端的 Repository 实现。
///
/// 页面仍依赖 domain/repositories.dart；本文件只负责 HTTP 与 DTO 转换。
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/auth.dart';
import '../../domain/legal.dart';
import '../../domain/models.dart';
import '../../domain/repositories.dart';
import 'api_client.dart';
import 'dto_mappers.dart';

/// 认证仓库
class HttpAuthRepository implements AuthRepository {
  HttpAuthRepository(this._api);

  final ApiClient _api;

  @override
  Future<bool> hasSession() async {
    return await _api.tokens.readAccess() != null ||
        await _api.tokens.readRefresh() != null;
  }

  @override
  Future<User> signIn({required String email, required String password}) async {
    final json = await _api.authPost(
      '/auth/login',
      data: <String, dynamic>{
        'email': email.trim(),
        'password': password,
        'platform': 'flutter',
      },
    );
    await _saveTokenPair(json);
    return (json['user'] as Map<String, dynamic>).toUser();
  }

  @override
  Future<EmailCodeSentResult> sendEmailCode({required String email}) async {
    final json = await _api.authPost(
      '/auth/email-code',
      data: <String, dynamic>{'email': email.trim(), 'platform': 'flutter'},
    );
    return EmailCodeSentResult.fromJson(json);
  }

  @override
  Future<User> signInWithCode({
    required String email,
    required String code,
    String? deviceName,
  }) async {
    final trimmedDeviceName = deviceName?.trim();
    final json = await _api.authPost(
      '/auth/login-with-code',
      data: <String, dynamic>{
        'email': email.trim(),
        'code': code.trim(),
        'platform': 'flutter',
        if (trimmedDeviceName != null && trimmedDeviceName.isNotEmpty)
          'device_name': trimmedDeviceName,
      },
    );
    await _saveTokenPair(json);
    return (json['user'] as Map<String, dynamic>).toUser();
  }

  @override
  Future<RegistrationStatus> registrationStatus() async {
    final json = await _api.authGet('/auth/registration-status');
    return RegistrationStatus.fromJson(json);
  }

  @override
  Future<User> signUp({
    required String email,
    required String password,
    String? displayName,
    String? deviceName,
  }) async {
    final trimmedName = displayName?.trim();
    final json = await _api.authPost(
      '/auth/register',
      data: <String, dynamic>{
        'email': email.trim(),
        'password': password,
        if (trimmedName != null && trimmedName.isNotEmpty)
          'display_name': trimmedName,
        'platform': 'flutter',
        if (deviceName != null && deviceName.trim().isNotEmpty)
          'device_name': deviceName.trim(),
      },
    );
    await _saveTokenPair(json);
    return (json['user'] as Map<String, dynamic>).toUser();
  }

  @override
  Future<void> signOut() async {
    final refresh = await _api.tokens.readRefresh();
    try {
      await _api.post<void>(
        '/auth/logout',
        data: <String, dynamic>{'refresh_token': refresh},
      );
    } on Object {
      // 即使网络失败也要清除本机登录态，避免退出后仍进入账号。
    } finally {
      await _api.tokens.clear();
    }
  }

  @override
  Future<User?> currentUser() async {
    if (!await hasSession()) return null;

    /// 画像接口允许缺失；单独捕获错误，避免影响账号主信息展示。
    Future<Map<String, dynamic>?> loadProfile() async {
      try {
        return await _api.get<Map<String, dynamic>>('/users/me/profile');
      } on Object {
        return null;
      }
    }

    // 账号主信息与画像互不依赖，并行请求减少首页等待。
    final meFuture = _api.get<Map<String, dynamic>>('/users/me');
    final profileFuture = loadProfile();
    final me = await meFuture;
    return me.toUser(profile: await profileFuture);
  }

  @override
  Future<String> exportAccountData() async {
    final response = await _api.dio.post<List<int>>(
      '/account/export',
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(minutes: 3),
      ),
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) {
      throw const ApiException(code: 'EMPTY_EXPORT', message: '导出文件为空，请稍后重试');
    }

    // 优先沿用服务端文件名；只保留 basename，避免响应头造成路径穿越。
    var filename = 'xuewei-account-export.zip';
    final disposition = response.headers.value('content-disposition');
    final match = disposition == null
        ? null
        : RegExp(
            r'filename\*?=(?:UTF-8\x27\x27)?["\x27]?([^";\x27]+)',
            caseSensitive: false,
          ).firstMatch(disposition);
    final rawName = match?.group(1);
    if (rawName != null && rawName.trim().isNotEmpty) {
      filename = Uri.decodeComponent(rawName.trim());
      filename = filename.split(RegExp(r'[\\/]')).last;
    }

    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  Future<void> deletePermanently({
    required String password,
    required String confirmation,
  }) async {
    await _api.post<void>(
      '/account/delete-permanently',
      data: <String, dynamic>{
        'password': password,
        'confirmation': confirmation,
      },
    );
    // 永久注销成功后本机令牌已无用途，立即清除。
    await _api.tokens.clear();
  }

  @override
  Future<User> updatePreferences({
    bool? dailyBriefing,
    bool? nightMute,
    bool? autoRecord,
  }) async {
    // 只提交本接口负责的提醒键；后端会与学习记忆、周目标等其他偏好合并。
    final preferences = <String, dynamic>{
      'daily_briefing': ?dailyBriefing,
      'quiet_enabled': ?nightMute,
      'auto_record': ?autoRecord,
    };

    final body = <String, dynamic>{'preferences': preferences};
    if (nightMute != null) {
      body['quiet_start'] = nightMute ? '22:30' : null;
      body['quiet_end'] = nightMute ? '07:30' : null;
    }
    final updated = await _api.patch<Map<String, dynamic>>(
      '/users/me',
      data: body,
    );
    return updated.toUser();
  }

  @override
  Future<LearningMemory> getLearningMemory() async {
    final json = await _api.get<Map<String, dynamic>>(
      '/users/me/learning-memory',
    );
    return LearningMemory.fromJson(json);
  }

  @override
  Future<LearningMemory> saveLearningMemory(LearningMemory memory) async {
    final json = await _api.put<Map<String, dynamic>>(
      '/users/me/learning-memory',
      data: memory.toJson(),
    );
    return LearningMemory.fromJson(json);
  }

  /// 保存登录/刷新响应
  Future<void> _saveTokenPair(Map<String, dynamic> json) async {
    await _api.tokens.save(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
      accessExpiresAt: DateTime.tryParse(
        json['access_expires_at'] as String? ?? '',
      ),
    );
  }
}

/// 学期仓库
class HttpSemesterRepository implements SemesterRepository {
  HttpSemesterRepository(this._api);

  final ApiClient _api;

  @override
  Future<Semester> current() async {
    final json = await _api.get<Map<String, dynamic>?>('/semesters/current');
    if (json == null) {
      throw const ApiException(
        code: 'SEMESTER_NOT_FOUND',
        message: '还没有当前学期，请先创建学期并导入课表',
        statusCode: 404,
      );
    }
    return json.toSemester();
  }

  @override
  Future<List<Semester>> all() async {
    final list = await _api.get<List<dynamic>>('/semesters');
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e).toSemester())
        .toList();
  }
}

/// 课表仓库
class HttpTimetableRepository implements TimetableRepository {
  HttpTimetableRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<Course>> courses() async {
    final list = await _api.get<List<dynamic>>('/courses');
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e).toCourse())
        .toList();
  }

  @override
  Future<List<CourseSession>> todaySessions(DateTime now) async {
    final json = await _api.get<Map<String, dynamic>>('/today');
    final courses = json['courses'] as List? ?? const [];
    final result = <CourseSession>[];
    for (final raw in courses.whereType<Map>()) {
      final item = Map<String, dynamic>.from(raw);
      final status = item['status']?.toString();
      // 取消和已迁走的原课次不计入今日课程；调课后的实际课次仍保留。
      if (status == 'cancelled' || status == 'moved') continue;
      result.add(item.toCourseSession(fallbackWeek: now.weekday));
    }
    result.sort((a, b) => a.startTime.compareTo(b.startTime));
    return result;
  }

  @override
  Future<List<CourseSession>> sessionsOfWeek(int week) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/schedule/week',
      query: <String, dynamic>{'week': week},
    );
    final days = json['days'] as List? ?? const [];
    final result = <CourseSession>[];
    for (final dayRaw in days) {
      if (dayRaw is! Map) continue;
      final day = Map<String, dynamic>.from(dayRaw);
      final weekday = (day['weekday'] as num?)?.toInt();
      final courses = day['courses'] as List? ?? const [];
      for (final courseRaw in courses) {
        if (courseRaw is! Map) continue;
        final course = Map<String, dynamic>.from(courseRaw);
        // 保留已取消/迁出的原课次用于显示变更痕迹；新日期的课次由后端合并返回。
        result.add(course.toCourseSession(fallbackWeek: weekday));
      }
    }
    return result;
  }

  @override
  Future<Course> addCourse(Course course, List<CourseSession> sessions) async {
    final semester = await _api.get<Map<String, dynamic>>('/semesters/current');
    final semesterId = semester['id'] as String;
    final color = course.color(isDark: false).toARGB32();
    final colorHex = '#${color.toRadixString(16).padLeft(8, '0').substring(2)}';
    await _api.post<Map<String, dynamic>>(
      '/timetable/import',
      data: <String, dynamic>{
        'semester_id': semesterId,
        'courses': <Map<String, dynamic>>[
          <String, dynamic>{
            'semester_id': semesterId,
            'name': course.name,
            'teacher': course.teacher,
            'room': course.room,
            'color': colorHex,
            'recording_enabled': false,
            'sessions': sessions.map((s) {
              String time(String value) =>
                  value.length == 5 ? '$value:00' : value;
              return <String, dynamic>{
                'weekday': s.weekday,
                'period_start': s.periodStart,
                'period_end': s.periodEnd,
                'start_time': time(s.startTime),
                'end_time': time(s.endTime),
                'week_type': s.weekType.name,
                'valid_from_week': s.validFromWeek,
                'valid_to_week': s.validToWeek,
              };
            }).toList(),
          },
        ],
      },
    );
    return course;
  }

  @override
  Future<TimetableCandidates> recognizeImage(String filePath) async {
    final semester = await _api.get<Map<String, dynamic>>('/semesters/current');
    final id = semester['id'] as String;
    final form = FormData();
    form.fields.add(MapEntry('semester_id', id));
    form.files.add(MapEntry('file', await MultipartFile.fromFile(filePath)));
    final json = await _api.post<Map<String, dynamic>>(
      '/timetable/recognize',
      data: form,
      options: Options(receiveTimeout: const Duration(minutes: 2)),
    );
    return _candidates(json);
  }

  @override
  Future<TimetableCandidates> importSpreadsheet(String filePath) async {
    final semester = await _api.get<Map<String, dynamic>>('/semesters/current');
    final id = semester['id'] as String;
    final form = FormData();
    form.fields.add(MapEntry('semester_id', id));
    form.files.add(MapEntry('file', await MultipartFile.fromFile(filePath)));
    final json = await _api.post<Map<String, dynamic>>(
      '/timetable/import-excel',
      data: form,
      options: Options(receiveTimeout: const Duration(minutes: 1)),
    );
    return _candidates(json);
  }

  @override
  Future<void> importCandidates(
    String semesterId,
    List<Map<String, dynamic>> courses,
  ) async {
    await _api.post<Map<String, dynamic>>(
      '/timetable/import',
      data: <String, dynamic>{'semester_id': semesterId, 'courses': courses},
    );
  }

  @override
  Future<void> createOverride(Map<String, dynamic> body) async {
    await _api.post<Map<String, dynamic>>('/overrides', data: body);
  }

  /// 转换 OCR/Excel 的候选列表，保留后端字段供用户校正后原样导入
  TimetableCandidates _candidates(Map<String, dynamic> json) {
    final raw = json['candidates'] as List? ?? const [];
    return TimetableCandidates(
      semesterId: json['semester_id']?.toString() ?? '',
      courses: raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(),
      warnings: (json['warnings'] as List? ?? const [])
          .map((item) => item.toString())
          .toList(),
    );
  }
}

/// 待办仓库
class HttpDdlRepository implements DdlRepository {
  HttpDdlRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<Ddl>> all() async {
    final list = await _api.get<List<dynamic>>(
      '/ddls',
      query: <String, dynamic>{'status': 'all', 'limit': 200},
    );
    return _mapList(list);
  }

  @override
  Future<List<Ddl>> today(DateTime now) async {
    final json = await _api.get<Map<String, dynamic>>('/today');
    return _mapList(json['todos'] as List? ?? const []);
  }

  @override
  Future<Ddl> getById(String id) async {
    final json = await _api.get<Map<String, dynamic>>('/ddls/$id');
    return json.toDdl();
  }

  @override
  Future<Ddl> toggleDone(String id, {bool? currentlyDone}) async {
    var isDone = currentlyDone;
    if (isDone == null) {
      final all = await _api.get<List<dynamic>>(
        '/ddls',
        query: <String, dynamic>{'status': 'all', 'limit': 200},
      );
      final current = all
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((e) => e['id'] == id)
          .firstOrNull;
      isDone = current?['status'] == 'completed';
    }

    final json = isDone
        ? await _api.patch<Map<String, dynamic>>(
            '/ddls/$id',
            data: <String, dynamic>{'status': 'pending'},
          )
        : await _api.post<Map<String, dynamic>>('/ddls/$id/complete');
    return json.toDdl();
  }

  @override
  Future<Ddl> add(Ddl ddl) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/ddls',
      data: <String, dynamic>{
        'title': ddl.title,
        'description': ddl.detail,
        'due_at': ddl.dueAt?.toUtc().toIso8601String(),
        'course_id': ddl.courseId,
        'kind': 'other',
        'hardness': ddl.priority == DdlPriority.hard ? 'hard' : 'soft',
        'source': switch (ddl.source) {
          DdlSource.manual => 'manual',
          DdlSource.notice => 'notice',
          DdlSource.minutes => 'minutes',
          DdlSource.material => 'material',
        },
        'evidence': ddl.detail,
      },
    );
    return json.toDdl();
  }

  @override
  Future<void> delete(String id) async {
    await _api.delete<void>('/ddls/$id');
  }

  @override
  Future<Ddl> update(
    String id, {
    String? title,
    DateTime? dueAt,
    String? courseId,
    DdlPriority? priority,
  }) async {
    final json = await _api.patch<Map<String, dynamic>>(
      '/ddls/$id',
      data: <String, dynamic>{
        'title': ?title,
        'due_at': ?dueAt?.toUtc().toIso8601String(),
        'course_id': ?courseId,
        if (priority != null)
          'hardness': priority == DdlPriority.hard ? 'hard' : 'soft',
      },
    );
    return json.toDdl();
  }

  @override
  Future<Ddl> postpone(String id, DateTime dueAt, {String? reason}) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/ddls/$id/postpone',
      data: <String, dynamic>{
        'due_at': dueAt.toUtc().toIso8601String(),
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return json.toDdl();
  }

  List<Ddl> _mapList(List<dynamic> list) {
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e).toDdl())
        .toList();
  }
}

/// 主动提醒仓库
class HttpNudgeRepository implements NudgeRepository {
  HttpNudgeRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<ProactiveNudge>> today(DateTime now) async {
    final list = await _api.get<List<dynamic>>(
      '/notifications',
      query: <String, dynamic>{'limit': 50},
    );
    final notifications = list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where(
          (e) =>
              e['dismissed_at'] == null && (e['priority'] as num? ?? 0) >= 60,
        )
        .take(3)
        .map(nudgeFromNotification)
        .toList();
    return notifications;
  }

  @override
  Future<void> feedback(String id, NudgeFeedback feedback) async {
    await _api.post<Map<String, dynamic>>(
      '/notifications/$id/feedback',
      data: <String, dynamic>{
        'feedback': feedback == NudgeFeedback.useful ? 'useful' : 'useless',
      },
    );
  }

  @override
  Future<({int sent, int limit})> todayQuota(DateTime now) async {
    final me = await _api.get<Map<String, dynamic>>('/users/me');
    final list = await _api.get<List<dynamic>>(
      '/notifications',
      query: <String, dynamic>{'limit': 100},
    );
    var sent = 0;
    for (final raw in list.whereType<Map>()) {
      final createdAt = DateTime.tryParse(raw['created_at']?.toString() ?? '');
      if (createdAt == null) continue;
      final local = createdAt.toLocal();
      if (local.year == now.year &&
          local.month == now.month &&
          local.day == now.day) {
        sent++;
      }
    }
    return (sent: sent, limit: (me['daily_push_limit'] as num?)?.toInt() ?? 3);
  }
}

/// 录音与纪要仓库
class HttpRecordingRepository implements RecordingRepository {
  HttpRecordingRepository(this._api);

  final ApiClient _api;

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
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/recordings',
      data: <String, dynamic>{
        'client_recording_id': clientRecordingId,
        'course_id': courseId,
        'session_id': sessionId,
        'started_at': startedAt.toUtc().toIso8601String(),
        // realtime 用于已接入 PCM/WebSocket 的实时转写；否则仅创建音频会话。
        'asr_mode': asrMode,
        'purpose': purpose,
        'consent_confirmed': true,
        'participants_confirmed': participantsConfirmed,
        'upload_confirmed': uploadConfirmed,
        'ai_processing_confirmed': aiProcessingConfirmed,
        'privacy_version': ?privacyVersion,
        'consent_scope_version': ?consentScopeVersion,
      },
    );
    return json['id'] as String;
  }

  @override
  Future<void> confirmAiProcessing(String recordingId) async {
    await _api.post<void>(
      '/recordings/$recordingId/ai-consent',
      data: <String, dynamic>{
        'confirmed': true,
        'privacy_version': kCurrentPrivacyVersion,
      },
    );
  }

  @override
  Future<void> stopRecording(String recordingId, int durationSec) async {
    await _api.post<Map<String, dynamic>>(
      '/recordings/$recordingId/stop',
      data: <String, dynamic>{'duration_sec': durationSec},
    );
  }

  @override
  Future<void> uploadAudio(String recordingId, String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const ApiException(code: 'AUDIO_MISSING', message: '本地录音文件不存在');
    }
    final form = FormData();
    form.files.add(
      MapEntry(
        'file',
        await MultipartFile.fromFile(
          filePath,
          filename: 'recording.wav',
          contentType: DioMediaType('audio', 'wav'),
        ),
      ),
    );
    await _api.post<Map<String, dynamic>>(
      '/recordings/$recordingId/audio',
      data: form,
      options: Options(
        contentType: 'multipart/form-data',
        receiveTimeout: const Duration(minutes: 3),
      ),
    );
  }

  @override
  Future<String> transcribe(String recordingId, {bool force = false}) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/recordings/$recordingId/transcribe',
      query: <String, dynamic>{'force': force},
      options: Options(receiveTimeout: const Duration(minutes: 5)),
    );
    return json['status']?.toString() ?? 'queued';
  }

  @override
  Future<Minutes> generateMinute(String recordingId) async {
    final response = await _api.post<Map<String, dynamic>>(
      '/recordings/$recordingId/minute/generate',
      // 异步队列可能返回 202 + status=queued；不能把受理回执当成纪要正文。
      query: <String, dynamic>{'sync': true},
      options: Options(receiveTimeout: const Duration(minutes: 3)),
    );
    if (response['status'] == 'not_queued') {
      // 队列不可用不等于已受理，不能进入“生成中”的轮询等待。
      final message = response['message'];
      throw ApiException(
        code: 'MINUTE_GENERATION_UNAVAILABLE',
        message: message is String && message.trim().isNotEmpty
            ? message
            : '后台队列暂不可用，纪要尚未开始生成，请稍后重试',
        statusCode: 503,
      );
    }
    if (response['status'] == 'queued' ||
        (response['job_id'] != null && !response.containsKey('topic'))) {
      throw const ApiException(
        code: 'MINUTE_GENERATION_PENDING',
        message: '纪要正在生成，完成后会自动出现在列表中',
        statusCode: 202,
      );
    }
    final minute = response;
    final recording = await _api.get<Map<String, dynamic>>(
      '/recordings/$recordingId',
    );
    final transcript = await _api.get<List<dynamic>>(
      '/recordings/$recordingId/transcript',
    );
    return minutesFromRecording(
      recording: recording,
      minute: minute,
      transcript: transcript
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(),
    );
  }

  @override
  Future<String> downloadAudio(String recordingId) async {
    final directory = await getTemporaryDirectory();
    final path = '${directory.path}/xuewei-$recordingId.wav';
    await _api.dio.download(
      '/recordings/$recordingId/audio',
      path,
      options: Options(receiveTimeout: const Duration(minutes: 3)),
    );
    return path;
  }

  /// 下载录音并保存为适合系统分享的文件名。
  @override
  Future<String> downloadAudioAs(String recordingId, String fileName) async {
    final directory = await getTemporaryDirectory();
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final path = p.join(directory.path, 'xuewei_recordings', safeName);
    await File(path).parent.create(recursive: true);
    await _api.dio.download(
      '/recordings/$recordingId/audio',
      path,
      options: Options(receiveTimeout: const Duration(minutes: 3)),
    );
    return path;
  }

  @override
  Future<void> deleteRecording(String recordingId) async {
    await _api.delete<void>('/recordings/$recordingId');
  }

  @override
  Future<void> saveTranscript(
    String recordingId,
    List<TranscriptSegment> segments,
  ) async {
    if (segments.isEmpty) return;
    await _api.put<List<dynamic>>(
      '/recordings/$recordingId/transcript',
      data: <String, dynamic>{
        'replace_all': true,
        'segments': <Map<String, dynamic>>[
          for (var i = 0; i < segments.length; i++)
            <String, dynamic>{
              'segment_no': i,
              'start_ms': segments[i].startMs,
              'end_ms': segments[i].endMs,
              'text': segments[i].text,
              'is_final': true,
            },
        ],
      },
    );
  }

  @override
  Future<List<Minutes>> minutesList() async {
    final list = await _api.get<List<dynamic>>('/minutes');
    return list.whereType<Map>().map((raw) {
      final item = Map<String, dynamic>.from(raw);
      final recording = <String, dynamic>{
        'id': item['recording_id'],
        'course_id': item['course_id'],
        'started_at': item['recording_started_at'],
        'duration_sec': item['duration_sec'],
      };
      final minute = <String, dynamic>{
        'id': item['id'],
        'topic': item['topic'],
        'summary': item['summary'],
        'todos': const <dynamic>[],
        'emphasis': const <dynamic>[],
        'key_points': const <dynamic>[],
        'keywords': const <dynamic>[],
      };
      return minutesFromRecording(recording: recording, minute: minute);
    }).toList();
  }

  @override
  Future<List<Minutes>> minutesOfCourse(String courseId) async {
    return (await minutesList())
        .where((minutes) => minutes.courseId == courseId)
        .toList();
  }

  @override
  Future<Minutes> minutesById(String id) async {
    final recording = await _api.get<Map<String, dynamic>>('/recordings/$id');
    final minute = await _api.get<Map<String, dynamic>?>(
      '/recordings/$id/minute',
    );
    if (minute == null || minute['status'] != 'ready') {
      throw const ApiException(
        code: 'MINUTE_NOT_READY',
        message: '纪要还在整理中，请稍后再试',
        statusCode: 409,
      );
    }
    final transcript = await _api.get<List<dynamic>>(
      '/recordings/$id/transcript',
    );
    final confirmed = await _confirmedIndexesByMinute();
    return minutesFromRecording(
      recording: recording,
      minute: minute,
      transcript: transcript
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      confirmedTodoIndexes: confirmed[minute['id']] ?? const <int>{},
    );
  }

  @override
  Future<Minutes> confirmTodo(String minutesId, int todoIndex) async {
    await _api.post<Map<String, dynamic>>(
      '/recordings/$minutesId/minute/confirm-todos',
      data: <String, dynamic>{
        'indexes': <int>[todoIndex],
      },
    );
    return minutesById(minutesId);
  }

  @override
  Future<List<RecordingSummary>> recordings() async {
    final list = await _api.get<List<dynamic>>(
      '/recordings',
      query: <String, dynamic>{'limit': 100},
    );
    return list.whereType<Map>().map((raw) {
      final json = Map<String, dynamic>.from(raw);
      return RecordingSummary(
        id: json['id'].toString(),
        courseId: json['course_id']?.toString(),
        startedAt:
            DateTime.tryParse(json['started_at']?.toString() ?? '') ??
            DateTime.now(),
        durationSec: (json['duration_sec'] as num?)?.toInt() ?? 0,
        asrStatus: json['asr_status']?.toString() ?? 'pending',
        hasAudio: json['audio_object_key'] != null,
        failureReason: json['failure_reason']?.toString(),
      );
    }).toList();
  }

  @override
  Future<TranscribeUsage> usageToday() async {
    final json = await _api.get<Map<String, dynamic>>('/recordings/quota');
    final limit = (json['daily_limit_minutes'] as num?)?.toInt() ?? 180;
    final remaining =
        (json['realtime_remaining_minutes'] as num?)?.toInt() ?? 0;
    return TranscribeUsage(
      usedMin: (limit - remaining).clamp(0, limit),
      limitMin: limit,
    );
  }

  /// 从已生成 DDL 还原“哪个纪要的第几个待办已确认”。
  Future<Map<String, Set<int>>> _confirmedIndexesByMinute() async {
    final result = <String, Set<int>>{};
    final list = await _api.get<List<dynamic>>(
      '/ddls',
      query: <String, dynamic>{'status': 'all', 'limit': 200},
    );
    for (final raw in list.whereType<Map>()) {
      final ddl = Map<String, dynamic>.from(raw);
      if (ddl['source'] != 'minutes') continue;
      final extra = ddl['extra'];
      if (extra is! Map) continue;
      final index = (extra['todo_index'] as num?)?.toInt();
      final minuteId = ddl['source_id']?.toString();
      if (index == null || minuteId == null) continue;
      result.putIfAbsent(minuteId, () => <int>{}).add(index);
    }
    return result;
  }
}

/// 通知解析与确认仓库
class HttpNoticeRepository implements NoticeRepository {
  HttpNoticeRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<Notice>> all() => _list('all');

  @override
  Future<List<Notice>> pending() async {
    final all = await _list('all');
    return all.where((n) => !n.isConfirmed).toList();
  }

  @override
  Future<int> pendingCount() async {
    // 与通知列表使用相同的 confirmed_at 判定，避免后端通知状态口径不同
    // 导致角标和列表数量不一致；只读取原始字段，不解析候选事项和课程名。
    final list = await _api.get<List<dynamic>>(
      '/notices',
      query: <String, dynamic>{'status': 'all', 'limit': 100},
    );
    return list
        .whereType<Map>()
        .where((item) => item['confirmed_at'] == null)
        .length;
  }

  @override
  Future<Notice> parseRawText(String rawText, {String source = '手动粘贴'}) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/notices',
      data: <String, dynamic>{
        'raw_text': rawText,
        'source_type': 'paste',
        'source_label': source,
      },
    );
    return json.toNotice();
  }

  @override
  Future<Notice> createManual({
    required String rawText,
    required String title,
    required String evidence,
    DateTime? dueAt,
    String? dueText,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/notices/manual',
      data: <String, dynamic>{
        'raw_text': rawText,
        'source_label': '手动填写',
        'tasks': <Map<String, dynamic>>[
          <String, dynamic>{
            'title': title,
            'due_text': dueText,
            'due_at': dueAt?.toUtc().toIso8601String(),
            'evidence': evidence,
          },
        ],
      },
    );
    return json.toNotice();
  }

  @override
  Future<String> recognizeImage(String filePath) async {
    final form = FormData();
    form.files.add(MapEntry('file', await MultipartFile.fromFile(filePath)));
    final json = await _api.post<Map<String, dynamic>>(
      '/notices/ocr',
      data: form,
      options: Options(receiveTimeout: const Duration(minutes: 2)),
    );
    return json['raw_text']?.toString() ?? '';
  }

  @override
  Future<Notice> confirm(String id, List<NoticeField> fields) async {
    final actions = fields
        .where((f) => f.kind == NoticeFieldKind.action && f.itemId != null)
        .toList();
    final deadline = fields
        .where((f) => f.kind == NoticeFieldKind.deadline)
        .firstOrNull;

    // 先把用户在核对页的选择/纠正同步到候选事项。
    for (final item in actions) {
      final selected = item.selected;
      final data = <String, dynamic>{'selected': selected};
      if (item.value != null && item.value!.trim().isNotEmpty) {
        data['title'] = item.value!.trim();
      }
      if (item.itemId == deadline?.itemId) {
        if (deadline?.value != null) data['due_text'] = deadline!.value;
        if (deadline?.dueAt != null) {
          data['due_at'] = deadline!.dueAt!.toUtc().toIso8601String();
        }
      }
      await _api.patch<Map<String, dynamic>>(
        '/notices/$id/items/${item.itemId}',
        data: data,
      );
    }

    final selectedIds = actions
        .where((f) => f.selected && !f.confirmed)
        .map((f) => f.itemId!)
        .toList();
    if (selectedIds.isEmpty) {
      throw const ApiException(
        code: 'NO_ITEM_SELECTED',
        message: '请至少选择一条要写入待办的事项',
        statusCode: 400,
      );
    }

    await _api.post<Map<String, dynamic>>(
      '/notices/$id/confirm',
      data: <String, dynamic>{'item_ids': selectedIds},
    );
    final updated = await _api.get<Map<String, dynamic>>('/notices/$id');
    return updated.toNotice();
  }

  /// 拉取通知列表；课程名通过课程接口补齐来源展示。
  ///
  /// 通知和课程互不依赖，并行请求可减少一个网络往返。
  Future<List<Notice>> _list(String status) async {
    final results = await Future.wait<Object?>(<Future<Object?>>[
      _api.get<List<dynamic>>(
        '/notices',
        query: <String, dynamic>{'status': status, 'limit': 100},
      ),
      _api.get<List<dynamic>>('/courses'),
    ]);
    final list = results[0]! as List<dynamic>;
    final courses = results[1]! as List<dynamic>;
    final courseNames = <String, String>{
      for (final raw in courses.whereType<Map>())
        raw['id'].toString(): raw['name'].toString(),
    };
    return list.whereType<Map>().map((raw) {
      final json = Map<String, dynamic>.from(raw);
      return json.toNotice(
        courseName: courseNames[json['course_id']?.toString()],
      );
    }).toList();
  }
}
