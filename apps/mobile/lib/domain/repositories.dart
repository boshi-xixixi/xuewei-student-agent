/// 学委 · Repository 抽象
///
/// 界面层只依赖这些接口，不关心数据来自 Mock 还是 HTTP。
/// 后端接口就绪后，新增 `HttpXxxRepository` 并在 providers.dart 里替换绑定即可，
/// 界面层零改动。
library;

import 'auth.dart';
import 'experiment.dart';
import 'legal.dart';
import 'models.dart';

/// 法律文档与协议状态
abstract interface class LegalRepository {
  /// 公开读取指定类型的最新法律文档，不需要登录。
  Future<LegalDocument> document(LegalDocumentType type);

  /// 读取当前登录用户需要确认的版本状态。
  Future<LegalStatus> status();

  /// 主动同意当前协议版本并提交年龄段与监护人确认。
  Future<LegalStatus> accept({
    required String termsVersion,
    required String privacyVersion,
    required String ageGroup,
    required bool guardianConfirmed,
  });
}

/// 认证
abstract interface class AuthRepository {
  /// 当前是否已登录
  Future<bool> hasSession();

  /// 邮箱 + 密码登录
  Future<User> signIn({required String email, required String password});

  /// 发送登录验证码；是否实际发信以返回结果的 sent 为准。
  Future<EmailCodeSentResult> sendEmailCode({required String email});

  /// 使用六位邮箱验证码登录；成功后由实现保存后端返回的令牌对。
  Future<User> signInWithCode({
    required String email,
    required String code,
    String? deviceName,
  });

  /// 公开查询自助注册是否开放，不应依赖已登录令牌。
  Future<RegistrationStatus> registrationStatus();

  /// 邮箱自助注册；成功后由实现保存后端返回的令牌对。
  Future<User> signUp({
    required String email,
    required String password,
    String? displayName,
    String? deviceName,
  });

  /// 退出登录
  Future<void> signOut();

  /// 当前用户
  Future<User?> currentUser();

  /// 更新提醒/录音偏好；仅传递需要修改的键
  Future<User> updatePreferences({
    bool? dailyBriefing,
    bool? nightMute,
    bool? autoRecord,
  });

  /// 读取用户明确保存的学习偏好记忆。
  Future<LearningMemory> getLearningMemory();

  /// 整份保存学习偏好的开关和条目。
  Future<LearningMemory> saveLearningMemory(LearningMemory memory);

  /// 导出当前账号数据；返回实际下载文件路径。
  Future<String> exportAccountData();

  /// 永久注销账号；与可恢复的停用账号接口严格区分。
  Future<void> deletePermanently({
    required String password,
    required String confirmation,
  });
}

/// 首页视觉实验的账号级分流与手动选择。
abstract interface class ExperimentRepository {
  /// 获取当前账号的移动端实验配置。
  Future<ExperimentConfig> mobileHome();

  /// 保存 a/b/b_marker 手动选择；[variant] 为 null 时恢复自动分组。
  Future<ExperimentConfig> chooseMobileHome(String? variant);
}

/// 学期与校历
abstract interface class SemesterRepository {
  /// 当前学期
  Future<Semester> current();

  /// 全部学期
  Future<List<Semester>> all();
}

/// 课表
abstract interface class TimetableRepository {
  /// 全部课程
  Future<List<Course>> courses();

  /// 今日实际课次（已合并调课、取消和节假日）。
  Future<List<CourseSession>> todaySessions(DateTime now);

  /// 指定教学周的课表（已按周次规则过滤）
  Future<List<CourseSession>> sessionsOfWeek(int week);

  /// 新增课程（手动添加）
  Future<Course> addCourse(Course course, List<CourseSession> sessions);

  /// 识别课表截图，只返回待用户确认的候选课程
  Future<TimetableCandidates> recognizeImage(String filePath);

  /// 解析 Excel/CSV 课表，只返回待用户确认的候选课程
  Future<TimetableCandidates> importSpreadsheet(String filePath);

  /// 确认后批量导入候选课程
  Future<void> importCandidates(
    String semesterId,
    List<Map<String, dynamic>> courses,
  );

  /// 单次调课、停课或加课
  Future<void> createOverride(Map<String, dynamic> body);
}

/// 课表 OCR/Excel 识别结果
class TimetableCandidates {
  const TimetableCandidates({
    required this.semesterId,
    required this.courses,
    this.warnings = const <String>[],
  });

  final String semesterId;

  /// 后端 BulkCourseInput 原始 JSON，确认后原样回传导入接口
  final List<Map<String, dynamic>> courses;
  final List<String> warnings;
}

/// 待办 / DDL
abstract interface class DdlRepository {
  /// 全部待办（按截止时间升序）
  Future<List<Ddl>> all();

  /// 今日相关待办
  Future<List<Ddl>> today(DateTime now);

  /// 按 ID 读取本人最新待办；不存在或无权访问时抛出异常。
  Future<Ddl> getById(String id);

  /// 切换完成状态。
  ///
  /// [currentlyDone] 是页面已有的状态；传入后 HTTP 实现无需先拉全量列表。
  /// 不传时由仓库自行查询，兼容只有 id 的调用方。
  Future<Ddl> toggleDone(String id, {bool? currentlyDone});

  /// 新增待办
  Future<Ddl> add(Ddl ddl);

  /// 修改标题、截止时间、课程和紧急程度
  Future<Ddl> update(
    String id, {
    String? title,
    DateTime? dueAt,
    String? courseId,
    DdlPriority? priority,
  });

  /// 延期到新的截止时间
  Future<Ddl> postpone(String id, DateTime dueAt, {String? reason});

  /// 删除待办（删除前应由界面二次确认）
  Future<void> delete(String id);
}

/// 主动提醒
abstract interface class NudgeRepository {
  /// 今日提醒
  Future<List<ProactiveNudge>> today(DateTime now);

  /// 反馈「有用 / 没用」
  Future<void> feedback(String id, NudgeFeedback feedback);

  /// 今日已推送条数 / 上限
  Future<({int sent, int limit})> todayQuota(DateTime now);
}

/// 课堂录音与纪要
abstract interface class RecordingRepository {
  /// 在后端创建录音会话，返回 recording id。
  /// 同一 clientRecordingId 重试必须幂等。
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
  });

  /// 用户事后明确允许对已有录音进行语音识别和 AI 处理。
  Future<void> confirmAiProcessing(String recordingId);

  /// 结束录音并结算时长
  Future<void> stopRecording(String recordingId, int durationSec);

  /// 上传完整本地音频，返回最新录音状态
  Future<void> uploadAudio(String recordingId, String filePath);

  /// 触发课后转写；返回后端任务状态，不代表已经识别完成
  Future<String> transcribe(String recordingId, {bool force = false});

  /// 为已有转写生成 AI 纪要
  Future<Minutes> generateMinute(String recordingId);

  /// 下载本人录音原音到临时文件，返回可播放的本地路径
  Future<String> downloadAudio(String recordingId);

  /// 下载录音并使用指定文件名，便于分享时保留课程/主题信息。
  Future<String> downloadAudioAs(String recordingId, String fileName);

  /// 删除录音及其转写、纪要
  Future<void> deleteRecording(String recordingId);

  /// 保存最终转写分段（当前用于课后文本/演示字幕，不伪造 ASR 完成状态）
  Future<void> saveTranscript(
    String recordingId,
    List<TranscriptSegment> segments,
  );

  /// 全部纪要（按时间倒序）
  Future<List<Minutes>> minutesList();

  /// 指定课程的纪要
  Future<List<Minutes>> minutesOfCourse(String courseId);

  /// 单份纪要
  Future<Minutes> minutesById(String id);

  /// 确认将纪要中的第 [todoIndex] 项待办写入时间轴
  Future<Minutes> confirmTodo(String minutesId, int todoIndex);

  /// 今日转写用量
  Future<TranscribeUsage> usageToday();

  /// 课堂录音列表（含尚未生成纪要的录音），按开始时间倒序
  Future<List<RecordingSummary>> recordings();
}

/// 录音处理状态，用于纪要页展示“待转写/转写中/待生成”。
class RecordingSummary {
  const RecordingSummary({
    required this.id,
    required this.courseId,
    required this.startedAt,
    required this.durationSec,
    required this.asrStatus,
    required this.hasAudio,
    this.failureReason,
  });

  final String id;
  final String? courseId;
  final DateTime startedAt;
  final int durationSec;
  final String asrStatus;
  final bool hasAudio;
  final String? failureReason;
}

/// 通知解析
abstract interface class NoticeRepository {
  /// 全部通知（按解析时间倒序）
  Future<List<Notice>> all();

  /// 待确认的通知
  Future<List<Notice>> pending();

  /// 待确认通知数量；首页角标使用，避免为此拉取完整通知列表。
  Future<int> pendingCount();

  /// 解析一段粘贴的通知原文，返回待用户核对的五节结果
  Future<Notice> parseRawText(String rawText, {String source});

  /// AI 未提取到候选时，手动建立一条可确认的通知事项。
  /// 可能返回新的通知 id（后端 manual 接口会新建记录）。
  Future<Notice> createManual({
    required String rawText,
    required String title,
    required String evidence,
    DateTime? dueAt,
    String? dueText,
  });

  /// 识别通知截图中的原文，不直接创建通知或待办
  Future<String> recognizeImage(String filePath);

  /// 确认并写入待办
  Future<Notice> confirm(String id, List<NoticeField> fields);
}
