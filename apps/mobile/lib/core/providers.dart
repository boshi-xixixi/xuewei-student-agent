/// 学委 · 全局 Provider
///
/// 这是数据层与界面层之间唯一的接线板。
/// 后端就绪后，只需把 `MockXxxRepository` 换成 `HttpXxxRepository`，
/// 界面层一行都不用改。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/local/token_store.dart';
import '../data/mock/mock_assistant_repository.dart';
import '../data/mock/mock_data.dart';
import '../data/mock/mock_repositories.dart';
import '../data/remote/api_client.dart';
import '../data/remote/experiment_repository.dart';
import '../data/remote/http_assistant_repository.dart';
import '../data/remote/http_file_tool_repository.dart';
import '../data/remote/http_learning_skill_repository.dart';
import '../data/remote/http_legal_repository.dart';
import '../data/remote/http_material_repository.dart';
import '../data/remote/http_repositories.dart';
import '../data/remote/http_study_repository.dart';
import '../domain/assistant.dart';
import '../domain/auth.dart';
import '../domain/learning_skill.dart';
import '../domain/learning_skill_repository.dart';
import '../domain/legal.dart';
import '../domain/study_records.dart';
import '../domain/material.dart';
import '../domain/models.dart';
import '../domain/repositories.dart';
import '../features/widgets/home_widget_sync.dart';
import 'config.dart';

/// 当前时间。测试时可覆盖。
final clockProvider = Provider<DateTime>((ref) => DateTime.now());

/// Mock 数据源（仅 USE_MOCK=true 时使用）
final mockDataProvider = Provider<MockData>(
  (ref) => MockData(now: ref.watch(clockProvider)),
);

/// 安全令牌存储
final tokenStoreProvider = Provider<TokenStore>(
  (ref) => TokenStore(const FlutterSecureStorage()),
);

/// 后端 API 客户端
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    ref.watch(tokenStoreProvider),
    onSessionExpired: () async {
      await ref.read(tokenStoreProvider).clear();
      ref.read(legalGateProvider.notifier).reset();
      ref.read(authStateProvider.notifier).setSignedIn(false);
    },
  );
});

// ------------------------------------------------------------------ Repository

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AppConfig.useMockData
      ? MockAuthRepository(ref.watch(mockDataProvider))
      : HttpAuthRepository(ref.watch(apiClientProvider)),
);

/// 首页视觉实验；真实模式走账号接口，演示模式只使用明确未确认的本地配置。
final experimentRepositoryProvider = Provider<ExperimentRepository>(
  (ref) => AppConfig.useMockData
      ? const LocalExperimentRepository()
      : HttpExperimentRepository(ref.watch(apiClientProvider)),
);

/// 公开注册状态；失败时由页面提供重试，不把异常值当作开放注册。
final registrationStatusProvider = FutureProvider<RegistrationStatus>(
  (ref) => ref.watch(authRepositoryProvider).registrationStatus(),
);

/// 法律文档与协议状态仓库。
final legalRepositoryProvider = Provider<LegalRepository>(
  (ref) => AppConfig.useMockData
      ? MockLegalRepository()
      : HttpLegalRepository(ref.watch(apiClientProvider)),
);

/// 当前登录用户的协议确认状态；门禁和我的页共用同一缓存。
final legalStatusProvider = FutureProvider<LegalStatus>(
  (ref) => ref.watch(legalRepositoryProvider).status(),
);

/// 路由门禁持有的协议检查状态；null 表示本次登录尚未检查。
final legalGateProvider =
    NotifierProvider<LegalGateNotifier, AsyncValue<LegalStatus>?>(
      LegalGateNotifier.new,
    );

/// 协议门禁控制器，区分未检查、加载中、失败和已完成。
class LegalGateNotifier extends Notifier<AsyncValue<LegalStatus>?> {
  @override
  AsyncValue<LegalStatus>? build() => null;

  /// 查询当前版本状态；进行中的重复调用直接复用，避免路由抖动产生并发请求。
  Future<void> check() async {
    if (state?.isLoading ?? false) return;
    state = const AsyncLoading<LegalStatus>();
    try {
      final status = await ref.read(legalRepositoryProvider).status();
      state = AsyncData<LegalStatus>(status);
    } on Object catch (error, stackTrace) {
      state = AsyncError<LegalStatus>(error, stackTrace);
    }
  }

  /// 协议提交成功后直接更新门禁，无需再次请求。
  void complete(LegalStatus status) {
    state = AsyncData<LegalStatus>(status);
  }

  /// 退出登录后清空，下一账号重新检查。
  void reset() => state = null;
}

final semesterRepositoryProvider = Provider<SemesterRepository>(
  (ref) => AppConfig.useMockData
      ? MockSemesterRepository(ref.watch(mockDataProvider))
      : HttpSemesterRepository(ref.watch(apiClientProvider)),
);

final timetableRepositoryProvider = Provider<TimetableRepository>(
  (ref) => AppConfig.useMockData
      ? MockTimetableRepository(ref.watch(mockDataProvider))
      : HttpTimetableRepository(ref.watch(apiClientProvider)),
);

final ddlRepositoryProvider = Provider<DdlRepository>(
  (ref) => AppConfig.useMockData
      ? MockDdlRepository(ref.watch(mockDataProvider))
      : HttpDdlRepository(ref.watch(apiClientProvider)),
);

final nudgeRepositoryProvider = Provider<NudgeRepository>(
  (ref) => AppConfig.useMockData
      ? MockNudgeRepository(ref.watch(mockDataProvider))
      : HttpNudgeRepository(ref.watch(apiClientProvider)),
);

final recordingRepositoryProvider = Provider<RecordingRepository>(
  (ref) => AppConfig.useMockData
      ? MockRecordingRepository(
          ref.watch(mockDataProvider),
          ddlRepository: ref.watch(ddlRepositoryProvider),
        )
      : HttpRecordingRepository(ref.watch(apiClientProvider)),
);

final noticeRepositoryProvider = Provider<NoticeRepository>(
  (ref) => AppConfig.useMockData
      ? MockNoticeRepository(
          ref.watch(mockDataProvider),
          ddlRepository: ref.watch(ddlRepositoryProvider),
        )
      : HttpNoticeRepository(ref.watch(apiClientProvider)),
);

/// 学委 AI 问答仓库
final assistantRepositoryProvider = Provider<AssistantRepository>(
  (ref) => AppConfig.useMockData
      ? const MockAssistantRepository()
      : HttpAssistantRepository(ref.watch(apiClientProvider)),
);

/// 课件学习技能独立仓库；不复用、也不改变普通问答的 Mock 行为。
final learningSkillRepositoryProvider = Provider<LearningSkillRepository>(
  (ref) => HttpLearningSkillRepository(ref.watch(apiClientProvider)),
);

/// 服务端技能目录；页面在目录加载失败时使用同契约的内置说明，不阻塞练习。
final learningSkillsProvider = FutureProvider<List<LearningSkill>>((ref) async {
  final skills = await ref.watch(learningSkillRepositoryProvider).skills();
  return skills.isEmpty ? LearningSkill.builtIn : skills;
});

/// 课程资料仓库；Mock 模式暂不提供文件上传，避免产生虚假文件。
final materialRepositoryProvider = Provider<MaterialRepository>((ref) {
  if (AppConfig.useMockData) {
    throw UnimplementedError('演示模式不支持真实课程文件，请连接后端');
  }
  return HttpMaterialRepository(ref.watch(apiClientProvider));
});

/// 文件工具仓库；Mock 模式不伪造真实 PDF/OCR 处理。
final fileToolRepositoryProvider = Provider<FileToolRepository>((ref) {
  return HttpFileToolRepository(ref.watch(apiClientProvider));
});

/// 考试、成绩与专注记录仓库。
final studyRecordRepositoryProvider = Provider<StudyRecordRepository>((ref) {
  return HttpStudyRecordRepository(ref.watch(apiClientProvider));
});

/// 全部考试；课程详情通过 family 复用并按课程过滤。
final examsProvider = FutureProvider<List<ExamRecord>>((ref) {
  return ref.watch(studyRecordRepositoryProvider).exams();
});

/// 指定课程考试。
final examsOfCourseProvider = FutureProvider.family<List<ExamRecord>, String>((
  ref,
  courseId,
) async {
  final items = await ref.watch(examsProvider.future);
  return items.where((exam) => exam.courseId == courseId).toList();
});

/// 全部成绩。
final gradesProvider = FutureProvider<List<GradeRecord>>((ref) {
  return ref.watch(studyRecordRepositoryProvider).grades();
});

/// 后端成绩汇总；接口不可用时由页面展示手动绩点，不伪造汇总。
final gradeSummaryProvider = FutureProvider<GradeSummary>((ref) {
  return ref.watch(studyRecordRepositoryProvider).gradeSummary();
});

/// 今日云端专注统计。
final cloudFocusStatsProvider = FutureProvider<FocusStats>((ref) {
  return ref.watch(studyRecordRepositoryProvider).todayFocusStats();
});

/// 指定日期的学习计划；日期为空时由后端返回最近计划。
final studyPlansProvider = FutureProvider.family<List<StudyPlan>, String?>((
  ref,
  planDate,
) {
  return ref.watch(studyRecordRepositoryProvider).plans(planDate: planDate);
});

/// 指定 DDL 的子任务列表。
final subtasksProvider = FutureProvider.family<List<SubtaskRecord>, String>((
  ref,
  ddlId,
) {
  return ref.watch(studyRecordRepositoryProvider).subtasks(ddlId);
});

/// 单条学习计划详情。
final studyPlanProvider = FutureProvider.family<StudyPlan, String>((ref, id) {
  return ref.watch(studyRecordRepositoryProvider).getPlan(id);
});

/// 今日到期复习队列；课程页只过滤当前课程，不把其他课程卡片计入本课。
final reviewQueueProvider = FutureProvider.family<ReviewQueue, String?>((
  ref,
  courseId,
) {
  return ref
      .watch(studyRecordRepositoryProvider)
      .reviewQueue(courseId: courseId);
});

/// 指定课程的资料列表
final materialsProvider = FutureProvider.family<List<CourseMaterial>, String>(
  (ref, courseId) => ref.watch(materialRepositoryProvider).list(courseId),
);

/// 指定课程的纪要列表。
///
/// 课程列表的每个卡片都会 watch 这个 Provider；统一从全量纪要缓存筛选，
/// 避免每门课都单独请求一次 `/minutes`。
final minutesOfCourseProvider = FutureProvider.family<List<Minutes>, String>((
  ref,
  courseId,
) async {
  final all = await ref.watch(minutesListProvider.future);
  return all.where((minutes) => minutes.courseId == courseId).toList();
});

// ------------------------------------------------------------------ 派生数据

/// 当前学期
final semesterProvider = FutureProvider<Semester>(
  (ref) => ref.watch(semesterRepositoryProvider).current(),
);

/// 全部课程
final coursesProvider = FutureProvider<List<Course>>(
  (ref) => ref.watch(timetableRepositoryProvider).courses(),
);

/// 课程 id → 课程
final courseMapProvider = FutureProvider<Map<String, Course>>((ref) async {
  final list = await ref.watch(coursesProvider.future);
  return <String, Course>{for (final c in list) c.id: c};
});

/// 当前教学周（1 起）
final currentWeekProvider = FutureProvider<int>((ref) async {
  final semester = await ref.watch(semesterProvider.future);
  final now = ref.watch(clockProvider);
  return semester.weekOf(now).clamp(1, semester.totalWeeks);
});

/// 课表页正在查看的教学周。null 表示跟随当前周。
final viewingWeekProvider = NotifierProvider<ViewingWeekNotifier, int?>(
  ViewingWeekNotifier.new,
);

/// 课表页教学周状态
class ViewingWeekNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  /// 跳到指定周；传 null 表示回到本周
  void set(int? week) => state = week;
}

/// 实际展示的教学周
final activeWeekProvider = FutureProvider<int>((ref) async {
  final manual = ref.watch(viewingWeekProvider);
  if (manual != null) return manual;
  return ref.watch(currentWeekProvider.future);
});

/// 指定教学周的课次
final weekSessionsProvider = FutureProvider<List<CourseSession>>((ref) async {
  final week = await ref.watch(activeWeekProvider.future);
  return ref.watch(timetableRepositoryProvider).sessionsOfWeek(week);
});

/// 当前教学周的全部课次，供桌面小组件计算真正的下一节课。
final currentWeekSessionsProvider = FutureProvider<List<CourseSession>>((
  ref,
) async {
  final week = await ref.watch(currentWeekProvider.future);
  return ref.watch(timetableRepositoryProvider).sessionsOfWeek(week);
});

/// 今日课程（按上课时间排序）。
/// 始终使用当前教学周，不受课表页正在翻看的其他周影响。
final todaySessionsProvider = FutureProvider<List<CourseSession>>((ref) async {
  // 直接使用今日聚合接口中的实际课次，避免为首页先查学期再拉整周课表。
  final now = ref.watch(clockProvider);
  return ref.watch(timetableRepositoryProvider).todaySessions(now);
});

/// 录音页手动选中的课次。null 表示按今日课表自动选择。
/// 直接保存课次对象，支持从其他教学周的课表带课次进入录音。
final selectedRecordSessionProvider =
    NotifierProvider<SelectedRecordSessionNotifier, CourseSession?>(
      SelectedRecordSessionNotifier.new,
    );

/// 录音课次选择状态
class SelectedRecordSessionNotifier extends Notifier<CourseSession?> {
  @override
  CourseSession? build() => null;

  /// 选择某一节课；传 null 恢复自动选择
  void select(CourseSession? session) => state = session;
}

/// 录音页实际展示的课次。
///
/// 优先使用用户手动选择；否则选择今天尚未结束的第一节课，
/// 如果今天课程都已结束，则退回今日第一节课，便于演示和补录。
final recordSessionProvider = Provider<AsyncValue<CourseSession?>>((ref) {
  final selected = ref.watch(selectedRecordSessionProvider);
  if (selected != null) return AsyncData(selected);

  final today = ref.watch(todaySessionsProvider);
  final now = ref.watch(clockProvider);

  return today.whenData((sessions) {
    if (sessions.isEmpty) return null;

    DateTime endOf(CourseSession s) {
      final parts = s.endTime.split(':');
      return DateTime(
        now.year,
        now.month,
        now.day,
        int.parse(parts[0]),
        int.parse(parts[1]),
      );
    }

    for (final s in sessions) {
      if (now.isBefore(endOf(s))) return s;
    }
    return sessions.first;
  });
});

/// 全部待办
final ddlListProvider = FutureProvider<List<Ddl>>(
  (ref) => ref.watch(ddlRepositoryProvider).all(),
);

/// 今日相关待办
final todayDdlsProvider = FutureProvider<List<Ddl>>(
  (ref) => ref.watch(ddlRepositoryProvider).today(ref.watch(clockProvider)),
);

/// 监听首页所需数据，并把最近摘要同步到 Android 桌面小组件。
///
/// 这是副作用 Provider，不向 UI 返回数据；桌面更新失败时静默忽略，
/// 不能影响 App 内正常加载。
final homeWidgetSyncProvider = Provider<void>((ref) {
  final sessions = ref.watch(currentWeekSessionsProvider).value;
  final courses = ref.watch(courseMapProvider).value;
  final todos = ref.watch(ddlListProvider).value;
  if (sessions == null || courses == null || todos == null) return;

  final now = ref.watch(clockProvider);
  Future<void>.microtask(() async {
    try {
      await syncHomeWidgetSummary(
        weekSessions: sessions,
        courses: courses,
        todos: todos,
        now: now,
      );
    } on Object {
      // 桌面组件不可用或系统限制后台广播时，App 内功能仍保持正常。
    }
  });
});

/// 今日提醒
final nudgesProvider = FutureProvider<List<ProactiveNudge>>(
  (ref) => ref.watch(nudgeRepositoryProvider).today(ref.watch(clockProvider)),
);

/// 今日推送配额
final nudgeQuotaProvider = FutureProvider<({int sent, int limit})>(
  (ref) =>
      ref.watch(nudgeRepositoryProvider).todayQuota(ref.watch(clockProvider)),
);

/// 全部纪要
final minutesListProvider = FutureProvider<List<Minutes>>(
  (ref) => ref.watch(recordingRepositoryProvider).minutesList(),
);

/// 全部课堂录音及处理状态，供纪要页补转写、补生成
final recordingsProvider = FutureProvider<List<RecordingSummary>>(
  (ref) => ref.watch(recordingRepositoryProvider).recordings(),
);

/// 单份纪要
final minutesDetailProvider = FutureProvider.family<Minutes, String>(
  (ref, id) => ref.watch(recordingRepositoryProvider).minutesById(id),
);

/// 今日转写用量
final usageProvider = FutureProvider<TranscribeUsage>(
  (ref) => ref.watch(recordingRepositoryProvider).usageToday(),
);

/// 全部通知
final noticesProvider = FutureProvider<List<Notice>>(
  (ref) => ref.watch(noticeRepositoryProvider).all(),
);

/// 待确认通知（通知核对页使用）
final pendingNoticesProvider = FutureProvider<List<Notice>>(
  (ref) => ref.watch(noticeRepositoryProvider).pending(),
);

/// 待确认通知数量；与首页待办、课程共用进行中的 `/today` 请求。
final pendingNoticeCountProvider = FutureProvider<int>(
  (ref) => ref.watch(noticeRepositoryProvider).pendingCount(),
);

/// 启动时从安全存储读取的登录态，由 main() 覆盖
final initialLoggedInProvider = Provider<bool>((ref) => false);

/// 同步登录状态，供 GoRouter 守卫使用
final authStateProvider = NotifierProvider<AuthStateNotifier, bool>(
  AuthStateNotifier.new,
);

/// 登录状态控制器
class AuthStateNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(initialLoggedInProvider);

  /// 登录或退出后更新路由守卫状态
  void setSignedIn(bool value) => state = value;
}

/// 登录状态（异步兼容旧页面）
final sessionProvider = FutureProvider<bool>(
  (ref) async => ref.watch(authStateProvider),
);

/// 当前用户
final currentUserProvider = FutureProvider<User?>(
  (ref) => ref.watch(authRepositoryProvider).currentUser(),
);
