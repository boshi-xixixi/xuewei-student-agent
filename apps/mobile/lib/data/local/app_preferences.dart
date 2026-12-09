/// 设备本地的界面偏好；与后端账号偏好分开保存。
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/providers.dart';
import '../../domain/experiment.dart';
import '../../domain/models.dart';

/// 按时间自动切换主题的默认时间（分钟数，从当天 00:00 起）。
abstract final class ThemeScheduleDefaults {
  static const int lightStart = 7 * 60;
  static const int darkStart = 19 * 60;
}

/// 根据本地时间判断该用浅色还是深色。
///
/// 支持跨夜区间，例如浅色 07:00 开始、深色 19:00 开始；
/// 若两个时间相同，则全天保持浅色，避免出现不确定的瞬间跳变。
Brightness brightnessForSchedule({
  required DateTime now,
  required int lightStart,
  required int darkStart,
}) {
  if (lightStart == darkStart) return Brightness.light;
  final minute = now.hour * 60 + now.minute;

  // 普通区间：浅色开始 < 深色开始，例如 07:00 - 19:00。
  if (lightStart < darkStart) {
    return minute >= lightStart && minute < darkStart
        ? Brightness.light
        : Brightness.dark;
  }

  // 跨夜区间：例如浅色 22:00、深色 08:00，
  // 表示 22:00 后进入白天，08:00 后进入黑夜。
  return minute >= lightStart || minute < darkStart
      ? Brightness.light
      : Brightness.dark;
}

/// 应用主题选择。定时模式是应用自己的策略，不能直接用 Flutter ThemeMode 表示。
enum AppThemeMode { system, light, dark, scheduled }

/// 首页 A/B 视觉变体；仅控制表现层，不改变业务数据与功能。
enum HomeLayoutVariant {
  /// A：现有纸感首页，保留原有信息顺序。
  paper,

  /// B：Bento 模块化首页，突出下一步和今日概览。
  bento;

  /// 从持久化名称恢复，未知值回退到 A。
  static HomeLayoutVariant fromName(String? name) {
    return HomeLayoutVariant.values.firstWhere(
      (variant) => variant.name == name,
      orElse: () => HomeLayoutVariant.paper,
    );
  }
}

/// 首页视觉实验状态。
class HomeVisualSettings {
  const HomeVisualSettings({
    this.layout = HomeLayoutVariant.paper,
    this.markerEmphasis = false,
    this.mutedKinds = const <String>{},
    this.experimentActive = false,
    this.experimentGroup,
    this.experimentSource = ExperimentSource.unknown,
    this.experimentConfirmed = false,
    this.experimentSessionConfirmed = false,
    this.experimentEnabled = false,
  });

  final HomeLayoutVariant layout;
  final bool markerEmphasis;
  final Set<String> mutedKinds;

  /// 是否采用实验/账号分组；false 时使用本机手动预览。
  final bool experimentActive;
  final String? experimentGroup;

  /// 当前变体来源；本地随机或缓存绝不能标记成服务端 auto。
  final ExperimentSource experimentSource;
  final bool experimentConfirmed;

  /// 本次运行是否已收到服务端配置；持久化 confirmed 只用于文案，不用于曝光。
  final bool experimentSessionConfirmed;
  final bool experimentEnabled;

  /// 上报使用的变体：始终是 a/b/b_marker，而不是带 manual_ 前缀的旧值。
  String get analyticsGroup =>
      experimentGroup ??
      (layout == HomeLayoutVariant.bento
          ? (markerEmphasis ? 'b_marker' : 'b')
          : 'a');

  /// 本次事件实际可声明的来源；未确认的缓存 auto/manual 只能算 default。
  ExperimentSource get effectiveExperimentSource {
    if (!experimentSessionConfirmed &&
        (experimentSource == ExperimentSource.auto ||
            experimentSource == ExperimentSource.manual)) {
      return ExperimentSource.defaultSource;
    }
    return experimentSource == ExperimentSource.unknown
        ? ExperimentSource.defaultSource
        : experimentSource;
  }

  /// 转化与曝光共用的实验属性；本地默认/回退明确标记为 default。
  Map<String, Object?> get experimentEventProps => <String, Object?>{
    'experiment_key': kMobileHomeExperimentKey,
    'variant': analyticsGroup,
    'source': effectiveExperimentSource.value,
  };

  /// 复制新的视觉设置。
  HomeVisualSettings copyWith({
    HomeLayoutVariant? layout,
    bool? markerEmphasis,
    Set<String>? mutedKinds,
    bool? experimentActive,
    String? experimentGroup,
    ExperimentSource? experimentSource,
    bool? experimentConfirmed,
    bool? experimentSessionConfirmed,
    bool? experimentEnabled,
    bool clearExperimentGroup = false,
  }) {
    return HomeVisualSettings(
      layout: layout ?? this.layout,
      markerEmphasis: markerEmphasis ?? this.markerEmphasis,
      mutedKinds: mutedKinds ?? this.mutedKinds,
      experimentActive: experimentActive ?? this.experimentActive,
      experimentGroup: clearExperimentGroup
          ? null
          : experimentGroup ?? this.experimentGroup,
      experimentSource: experimentSource ?? this.experimentSource,
      experimentConfirmed: experimentConfirmed ?? this.experimentConfirmed,
      experimentSessionConfirmed:
          experimentSessionConfirmed ?? this.experimentSessionConfirmed,
      experimentEnabled: experimentEnabled ?? this.experimentEnabled,
    );
  }
}

/// 从本地字符串恢复主题选择；旧版本没有该键时跟随系统。
AppThemeMode appThemeModeFromName(String? name) => switch (name) {
  'light' => AppThemeMode.light,
  'dark' => AppThemeMode.dark,
  'schedule' || 'scheduled' => AppThemeMode.scheduled,
  _ => AppThemeMode.system,
};

/// 一次已结束的专注记录；仅保存本机统计所需的最少信息。
class FocusRecord {
  const FocusRecord({
    required this.startedAt,
    required this.durationSec,
    required this.completed,
    this.taskTitle,
  });

  final DateTime startedAt;
  final int durationSec;
  final bool completed;
  final String? taskTitle;

  /// 从本地 JSON 恢复记录；异常时间按当前时间兜底，避免旧数据导致崩溃。
  factory FocusRecord.fromJson(Map<String, dynamic> json) {
    return FocusRecord(
      startedAt:
          DateTime.tryParse(json['started_at']?.toString() ?? '') ??
          DateTime.now(),
      durationSec: (json['duration_sec'] as num?)?.clamp(0, 86400).toInt() ?? 0,
      completed: json['completed'] == true,
      taskTitle: json['task_title']?.toString(),
    );
  }

  /// 序列化为本地 JSON，不包含账号或录音等敏感内容。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'started_at': startedAt.toIso8601String(),
    'duration_sec': durationSec,
    'completed': completed,
    if (taskTitle != null && taskTitle!.trim().isNotEmpty)
      'task_title': taskTitle!.trim(),
  };
}

/// 本地界面设置仓库
class AppPreferences {
  const AppPreferences(this._prefs);

  final SharedPreferences _prefs;

  /// 仅供同文件之外的基础存储适配器使用，例如匿名事件队列。
  SharedPreferences get raw => _prefs;

  static const String _hideNavLabelsKey = 'hide_bottom_nav_labels';
  static const String _themeModeKey = 'theme_mode';
  static const String _themeLightStartKey = 'theme_light_start_minute';
  static const String _themeDarkStartKey = 'theme_dark_start_minute';
  static const String _avatarStyleKey = 'avatar_style_index';
  static const String _gradePointKey = 'manual_grade_point';
  static const String _focusHistoryKey = 'focus_history_v1';
  static const String _homeLayoutKey = 'home_layout_variant';
  static const String _markerEmphasisKey = 'home_marker_emphasis';
  static const String _suggestionMutedKindsKey = 'home_suggestion_muted_kinds';
  static const String _suggestionExposureKey = 'home_suggestion_exposures_v1';
  static const String _experimentActiveKey = 'home_experiment_active_v1';
  static const String _experimentGroupKey = 'home_experiment_group_v1';
  static const String _experimentSourceKey = 'home_experiment_source_v2';
  static const String _experimentConfirmedKey = 'home_experiment_confirmed_v2';
  static const String _experimentEnabledKey = 'home_experiment_enabled_v2';
  static const String _experimentAccountKey = 'home_experiment_account_v2';

  /// 内置头像总数：0..11 人物、12..23 动物、24..35 为四种扩展风格。
  /// 新增时只能向后追加，避免改变老用户的编号。
  static const int avatarStyleCount = 36;

  /// 第一款动物头像的编号。
  static const int animalAvatarStart = 12;

  /// 第一款扩展风格头像的编号，依次为线条、像素、贴纸和几何。
  static const int alternativeAvatarStart = 24;

  /// 是否隐藏底部导航文字，默认显示。
  bool get hideNavLabels => _prefs.getBool(_hideNavLabelsKey) ?? false;

  /// 保存底部导航文字显示偏好。
  Future<void> setHideNavLabels(bool value) async {
    await _prefs.setBool(_hideNavLabelsKey, value);
  }

  /// 当前学生头像编号，范围 0..35；异常或已下线编号回退到第一款。
  int get avatarStyleIndex {
    final stored = _prefs.getInt(_avatarStyleKey) ?? 0;
    if (stored < 0 || stored >= avatarStyleCount) return 0;
    return stored;
  }

  /// 保存学生头像编号，重启后仍然保留。
  Future<void> setAvatarStyleIndex(int index) async {
    final next = index < 0 || index >= avatarStyleCount ? 0 : index;
    await _prefs.setInt(_avatarStyleKey, next);
  }

  /// 学生手动填写的 5 分制绩点；未填写时为 null。
  double? get gradePoint {
    final value = _prefs.getDouble(_gradePointKey);
    if (value == null || value < 0 || value > 5) return null;
    return value;
  }

  /// 保存或清除手动绩点；只接受 0..5。
  Future<void> setGradePoint(double? value) async {
    if (value == null) {
      await _prefs.remove(_gradePointKey);
      return;
    }
    await _prefs.setDouble(_gradePointKey, value.clamp(0, 5));
  }

  /// 读取本机专注记录，按开始时间倒序，最多保留最近 120 条。
  List<FocusRecord> get focusHistory {
    final raw = _prefs.getString(_focusHistoryKey);
    if (raw == null || raw.isEmpty) return const <FocusRecord>[];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const <FocusRecord>[];
      return list
          .whereType<Map>()
          .map((item) => FocusRecord.fromJson(Map<String, dynamic>.from(item)))
          .toList()
        ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    } on FormatException {
      return const <FocusRecord>[];
    }
  }

  /// 追加一条专注记录；写入失败时不影响当前计时页展示。
  Future<void> addFocusRecord(FocusRecord record) async {
    final records = <FocusRecord>[record, ...focusHistory];
    final bounded = records.take(120).map((item) => item.toJson()).toList();
    await _prefs.setString(_focusHistoryKey, jsonEncode(bounded));
  }

  /// 首页视觉变体；无法识别的旧值回退到 A 版纸感首页。
  HomeLayoutVariant get homeLayout =>
      HomeLayoutVariant.fromName(_prefs.getString(_homeLayoutKey));

  /// 保存首页视觉变体。
  Future<void> setHomeLayout(HomeLayoutVariant variant) async {
    await _prefs.setString(_homeLayoutKey, variant.name);
  }

  /// B 版是否启用少量马克笔强调。
  bool get markerEmphasis => _prefs.getBool(_markerEmphasisKey) ?? false;

  /// 保存马克笔强调开关。
  Future<void> setMarkerEmphasis(bool enabled) async {
    await _prefs.setBool(_markerEmphasisKey, enabled);
  }

  /// 已选择“减少此类”的建议类型。
  Set<String> get mutedSuggestionKinds =>
      _prefs.getStringList(_suggestionMutedKindsKey)?.toSet() ?? <String>{};

  /// 保存建议类型屏蔽集合；只影响首页下一步，不删除真实待办或通知。
  Future<void> setMutedSuggestionKinds(Set<String> kinds) async {
    await _prefs.setStringList(
      _suggestionMutedKindsKey,
      kinds.toList()..sort(),
    );
  }

  /// 最近已上报的首页曝光键；只含日期、分组和匿名目标摘要。
  Set<String> get reportedSuggestionExposures =>
      _prefs.getStringList(_suggestionExposureKey)?.toSet() ?? <String>{};

  /// 记录曝光键，仅保留最近 14 天且最多 500 条，避免无限增长。
  Future<void> markSuggestionExposure(String exposureKey) async {
    final now = DateTime.now();
    final cutoff = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 14));
    final cutoffText =
        '${cutoff.year.toString().padLeft(4, '0')}-'
        '${cutoff.month.toString().padLeft(2, '0')}-'
        '${cutoff.day.toString().padLeft(2, '0')}';
    final next =
        <String>{...reportedSuggestionExposures, exposureKey}
            .where(
              (key) =>
                  key.length >= 10 &&
                  key.substring(0, 10).compareTo(cutoffText) >= 0,
            )
            .toList()
          ..sort();
    if (next.length > 500) next.removeRange(0, next.length - 500);
    await _prefs.setStringList(_suggestionExposureKey, next);
  }

  /// 是否加入稳定随机的首页实验；默认关闭，避免突然改变现有用户首页。
  bool get homeExperimentActive =>
      _prefs.getBool(_experimentActiveKey) ?? false;

  /// 实验分组：a / b / b_marker；未入组时为空。
  String? get homeExperimentGroup => _prefs.getString(_experimentGroupKey);

  /// 最近一次实验来源；旧版本地随机值会被识别为 manual_local。
  String? get homeExperimentSource => _prefs.getString(_experimentSourceKey);

  /// 缓存分组是否获得过服务端确认。
  bool get homeExperimentConfirmed =>
      _prefs.getBool(_experimentConfirmedKey) ?? false;

  /// 最近一次服务端返回的实验启停状态。
  bool get homeExperimentEnabled =>
      _prefs.getBool(_experimentEnabledKey) ?? false;

  /// 缓存所属账号；为空表示旧版本地数据，不能直接套用到其他账号。
  String? get homeExperimentAccountId =>
      _prefs.getString(_experimentAccountKey);

  /// 保存实验开关和固定分组。
  Future<void> saveHomeExperiment({
    required bool active,
    required String? group,
    ExperimentSource source = ExperimentSource.manualLocal,
    bool confirmed = false,
    bool enabled = false,
    String? accountId,
  }) async {
    await _prefs.setBool(_experimentActiveKey, active);
    if (group == null) {
      await _prefs.remove(_experimentGroupKey);
    } else {
      await _prefs.setString(_experimentGroupKey, group);
    }
    await _prefs.setString(_experimentSourceKey, source.value);
    await _prefs.setBool(_experimentConfirmedKey, confirmed);
    await _prefs.setBool(_experimentEnabledKey, enabled);
    if (accountId == null) {
      await _prefs.remove(_experimentAccountKey);
    } else {
      await _prefs.setString(_experimentAccountKey, accountId);
    }
  }

  /// 主题模式：system / light / dark / scheduled。
  AppThemeMode get themeMode =>
      appThemeModeFromName(_prefs.getString(_themeModeKey));

  /// 保存主题选择，重启后仍然生效。
  Future<void> setThemeMode(AppThemeMode mode) async {
    final name = mode == AppThemeMode.scheduled ? 'schedule' : mode.name;
    await _prefs.setString(_themeModeKey, name);
  }

  /// 定时模式下，每天几点开始浅色（分钟数）。
  int get themeLightStart =>
      _prefs.getInt(_themeLightStartKey) ?? ThemeScheduleDefaults.lightStart;

  /// 定时模式下，每天几点开始深色（分钟数）。
  int get themeDarkStart =>
      _prefs.getInt(_themeDarkStartKey) ?? ThemeScheduleDefaults.darkStart;

  /// 保存浅色/深色开始时间；只接受 0..1439。
  Future<void> setThemeSchedule({int? lightStart, int? darkStart}) async {
    if (lightStart != null) {
      await _prefs.setInt(
        _themeLightStartKey,
        lightStart.clamp(0, Duration.minutesPerDay - 1),
      );
    }
    if (darkStart != null) {
      await _prefs.setInt(
        _themeDarkStartKey,
        darkStart.clamp(0, Duration.minutesPerDay - 1),
      );
    }
  }
}

/// 启动时由 main 覆写为已读取的本地偏好。
final appPreferencesProvider = Provider<AppPreferences>((ref) {
  throw UnimplementedError('appPreferencesProvider 必须在 ProviderScope 中覆写');
});

/// 底部导航文字状态；修改后立即重建导航并持久化。
class NavLabelsNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(appPreferencesProvider).hideNavLabels;

  /// 切换隐藏/显示底部文字。
  Future<void> setHidden(bool hidden) async {
    state = hidden;
    await ref.read(appPreferencesProvider).setHideNavLabels(hidden);
  }
}

/// true 表示只显示图标。
final hideNavLabelsProvider = NotifierProvider<NavLabelsNotifier, bool>(
  NavLabelsNotifier.new,
);

/// 当前头像选择；修改后立即重建所有个人头像并保存到本机。
class AvatarStyleNotifier extends Notifier<int> {
  @override
  int build() => ref.watch(appPreferencesProvider).avatarStyleIndex;

  /// 选择一款本地绘制的学生头像；无效编号统一回退到默认款。
  Future<void> select(int index) async {
    final next = index < 0 || index >= AppPreferences.avatarStyleCount
        ? 0
        : index;
    state = next;
    await ref.read(appPreferencesProvider).setAvatarStyleIndex(next);
  }
}

final avatarStyleProvider = NotifierProvider<AvatarStyleNotifier, int>(
  AvatarStyleNotifier.new,
);

/// 手动绩点状态；修改后立即更新“我的”页摘要并持久化。
class GradePointNotifier extends Notifier<double?> {
  @override
  double? build() => ref.watch(appPreferencesProvider).gradePoint;

  /// 保存或清除绩点。
  Future<void> set(double? value) async {
    final next = value?.clamp(0.0, 5.0);
    state = next;
    await ref.read(appPreferencesProvider).setGradePoint(next);
  }
}

final gradePointProvider = NotifierProvider<GradePointNotifier, double?>(
  GradePointNotifier.new,
);

/// 首页 A/B 视觉设置；修改后立即重建首页并持久化。
class HomeVisualNotifier extends Notifier<HomeVisualSettings> {
  @override
  HomeVisualSettings build() {
    // 不修改登录页：通过全局登录状态在登录成功/已有会话后刷新账号实验。
    ref.listen<bool>(authStateProvider, (previous, next) {
      if (next) {
        _loading = false;
        Future<void>.microtask(() => refreshFromServer(force: true));
      } else {
        _loading = false;
        _clearAccountSession();
      }
    });
    if (ref.read(authStateProvider)) {
      Future<void>.microtask(refreshFromServer);
    }

    final signedIn = ref.read(authStateProvider);
    final prefs = ref.watch(appPreferencesProvider);
    ref.listen<AsyncValue<User?>>(currentUserProvider, (previous, next) {
      final accountId = next.value?.id;
      final cachedAccountId = prefs.homeExperimentAccountId;
      if (accountId != null &&
          cachedAccountId != null &&
          cachedAccountId != accountId) {
        // 不让上一账号的自动分组沿用到新账号；远端配置到达前只显示本机布局。
        Future<void>.microtask(_clearAccountSession);
      }
    });
    final active = prefs.homeExperimentActive;
    final storedGroup = prefs.homeExperimentGroup;
    final group = _validVariant(storedGroup) ? storedGroup : null;
    final fromGroup = _layoutForGroup(group);
    final source = ExperimentSourceX.fromApi(prefs.homeExperimentSource);
    // 本机手动选择（active=false）始终可用；账号 auto/manual 仅在登录后采用。
    final useGroup =
        group != null &&
        (active || !signedIn || source == ExperimentSource.manualLocal);
    return HomeVisualSettings(
      layout: useGroup ? fromGroup.$1 : prefs.homeLayout,
      markerEmphasis: useGroup ? fromGroup.$2 : prefs.markerEmphasis,
      mutedKinds: prefs.mutedSuggestionKinds,
      experimentActive: signedIn && active && group != null,
      experimentGroup: useGroup ? group : null,
      // 旧版本地随机缓存没有 source/confirmed 字段，必须降级为 manual_local。
      experimentSource: signedIn
          ? (source == ExperimentSource.unknown
                ? ExperimentSource.manualLocal
                : source)
          : ExperimentSource.manualLocal,
      experimentConfirmed: signedIn && prefs.homeExperimentConfirmed,
      // 新进程必须先确认账号配置；未登录的明确本机选择可直接上报 manual_local。
      experimentSessionConfirmed: !signedIn && group != null,
      experimentEnabled: signedIn && prefs.homeExperimentEnabled,
    );
  }

  bool _validVariant(String? group) =>
      const {'a', 'b', 'b_marker'}.contains(group);

  /// 将稳定实验分组映射到实际首页变体。
  (HomeLayoutVariant, bool) _layoutForGroup(String? group) => switch (group) {
    'b' => (HomeLayoutVariant.bento, false),
    'b_marker' => (HomeLayoutVariant.bento, true),
    _ => (HomeLayoutVariant.paper, false),
  };

  String _variantForLayout(HomeLayoutVariant layout, bool marker) =>
      layout == HomeLayoutVariant.bento ? (marker ? 'b_marker' : 'b') : 'a';

  /// 手动选择 A/B，并把明确选择保存到账号；请求失败时保留为本地手动回退。
  Future<void> setLayout(HomeLayoutVariant variant) async {
    final nextMarker = variant == HomeLayoutVariant.paper
        ? false
        : state.markerEmphasis;
    await chooseVariant(_variantForLayout(variant, nextMarker));
  }

  /// 马克笔是 b_marker 与 b 的明确选择，不再额外编造一个随机组。
  Future<void> setMarkerEmphasis(bool enabled) async {
    if (state.layout != HomeLayoutVariant.bento) return;
    await chooseVariant(enabled ? 'b_marker' : 'b');
  }

  /// 页面直接选择 A/B/B+马克笔；服务端确认后以账号配置为准。
  Future<void> chooseVariant(String variant) async {
    if (!const {'a', 'b', 'b_marker'}.contains(variant)) return;
    if (!ref.read(authStateProvider)) {
      await _applyLocalChoiceOnly(variant);
      return;
    }
    final mapped = _layoutForGroup(variant);
    final previous = state;
    _applyConfig(
      ExperimentConfig(
        key: kMobileHomeExperimentKey,
        enabled: previous.experimentEnabled,
        variant: variant,
        source: ExperimentSource.manualLocal,
        manualOverride: true,
        confirmed: true,
      ),
      accountId: ref.read(currentUserProvider).value?.id,
    );
    try {
      final remote = await ref
          .read(experimentRepositoryProvider)
          .chooseMobileHome(variant);
      if (!ref.mounted) return;
      _applyConfig(remote, accountId: ref.read(currentUserProvider).value?.id);
    } on Object {
      if (!ref.mounted) return;
      // 本地选择仍然可用，但来源必须保持 manual_local，不能冒充账号 manual。
      state = state.copyWith(
        experimentActive: false,
        experimentSource: ExperimentSource.manualLocal,
        experimentConfirmed: false,
      );
      await _persist(
        variant,
        source: ExperimentSource.manualLocal,
        confirmed: false,
        enabled: previous.experimentEnabled,
        active: false,
        accountId: ref.read(currentUserProvider).value?.id,
      );
    }
    await ref.read(appPreferencesProvider).setHomeLayout(mapped.$1);
    await ref.read(appPreferencesProvider).setMarkerEmphasis(mapped.$2);
  }

  /// 未登录或测试环境只保存明确的本机选择，不请求账号接口。
  Future<void> _applyLocalChoiceOnly(String variant) async {
    final mapped = _layoutForGroup(variant);
    state = state.copyWith(
      layout: mapped.$1,
      markerEmphasis: mapped.$2,
      experimentActive: false,
      experimentGroup: variant,
      experimentSource: ExperimentSource.manualLocal,
      experimentConfirmed: false,
      experimentSessionConfirmed: true,
    );
    final prefs = ref.read(appPreferencesProvider);
    await prefs.setHomeLayout(mapped.$1);
    await prefs.setMarkerEmphasis(mapped.$2);
    await _persist(
      variant,
      source: ExperimentSource.manualLocal,
      confirmed: false,
      enabled: false,
      active: false,
    );
  }

  /// 退出账号后清除内存中的账号来源；本机布局偏好仍保留。
  void _clearAccountSession() {
    final prefs = ref.read(appPreferencesProvider);
    state = HomeVisualSettings(
      layout: prefs.homeLayout,
      markerEmphasis: prefs.markerEmphasis,
      mutedKinds: prefs.mutedSuggestionKinds,
    );
  }

  /// 兼容旧“加入随机实验”按钮：未确认时请求账号 auto；失败仅复用本地缓存。
  Future<String> enrollExperiment() async {
    await refreshFromServer(force: true);
    return state.analyticsGroup;
  }

  /// 清除账号手动覆盖并恢复自动；离线时只清除本地覆盖，不伪造 auto。
  Future<void> leaveExperiment() async {
    if (!ref.read(authStateProvider)) {
      _clearAccountSession();
      return;
    }
    try {
      final remote = await ref
          .read(experimentRepositoryProvider)
          .chooseMobileHome(null);
      if (!ref.mounted) return;
      _applyConfig(remote, accountId: ref.read(currentUserProvider).value?.id);
    } on Object {
      if (!ref.mounted) return;
      final previousEnabled = state.experimentEnabled;
      final fallback = state.experimentGroup ?? 'a';
      await _persist(
        fallback,
        source: ExperimentSource.manualLocal,
        confirmed: false,
        enabled: previousEnabled,
        active: false,
        accountId: ref.read(currentUserProvider).value?.id,
      );
      state = state.copyWith(
        experimentActive: false,
        experimentSource: ExperimentSource.manualLocal,
        experimentConfirmed: false,
        experimentSessionConfirmed: true,
        clearExperimentGroup: true,
      );
    }
  }

  /// 登录后或首页挂载时获取账号配置；失败不阻塞业务数据，也不上报 auto。
  Future<void> refreshFromServer({bool force = false}) async {
    if (!ref.read(authStateProvider)) return;
    final cachedAccountId = ref
        .read(appPreferencesProvider)
        .homeExperimentAccountId;
    final accountId = ref.read(currentUserProvider).value?.id;
    if (accountId != null &&
        cachedAccountId != null &&
        accountId != cachedAccountId) {
      _clearAccountSession();
    }
    if (_loading && !force) return;
    if (!force &&
        state.experimentSessionConfirmed &&
        state.experimentSource != ExperimentSource.manualLocal) {
      return;
    }
    _loading = true;
    try {
      final remote = await ref.read(experimentRepositoryProvider).mobileHome();
      if (!ref.mounted) return;
      _applyConfig(remote, accountId: ref.read(currentUserProvider).value?.id);
    } on Object {
      // 缓存只用于视觉回退；本次未确认前不能沿用上次的 auto/manual 上报来源。
      if (state.experimentSource != ExperimentSource.manualLocal) {
        state = state.copyWith(
          experimentSource: ExperimentSource.unknown,
          experimentSessionConfirmed: false,
        );
      }
    } finally {
      _loading = false;
    }
  }

  bool _loading = false;

  void _applyConfig(ExperimentConfig config, {String? accountId}) {
    final variant = _validVariant(config.variant) ? config.variant : 'a';
    final mapped = _layoutForGroup(variant);
    final active =
        config.source == ExperimentSource.auto ||
        config.source == ExperimentSource.manual ||
        config.source == ExperimentSource.manualLocal;
    state = state.copyWith(
      layout: mapped.$1,
      markerEmphasis: mapped.$2,
      experimentActive: active,
      experimentGroup: variant,
      experimentSource: config.source,
      experimentConfirmed: config.confirmed,
      experimentSessionConfirmed: true,
      experimentEnabled: config.enabled,
    );
    _persist(
      variant,
      source: config.source,
      confirmed: config.confirmed,
      enabled: config.enabled,
      active: active,
      accountId: accountId,
    );
  }

  Future<void> _persist(
    String variant, {
    required ExperimentSource source,
    required bool confirmed,
    required bool enabled,
    bool active = true,
    String? accountId,
  }) async {
    await ref
        .read(appPreferencesProvider)
        .saveHomeExperiment(
          active: active,
          group: variant,
          source: source,
          confirmed: confirmed,
          enabled: enabled,
          accountId: accountId,
        );
  }

  /// 屏蔽一类首页建议；可通过 [restoreSuggestions] 恢复。
  Future<void> muteKind(String kind) async {
    if (kind.isEmpty) return;
    final next = <String>{...state.mutedKinds, kind};
    state = state.copyWith(mutedKinds: next);
    await ref.read(appPreferencesProvider).setMutedSuggestionKinds(next);
  }

  /// 恢复所有被减少的建议类型。
  Future<void> restoreSuggestions() async {
    state = state.copyWith(mutedKinds: <String>{});
    await ref.read(appPreferencesProvider).setMutedSuggestionKinds(<String>{});
  }
}

/// 首页视觉实验 Provider。
final homeVisualProvider =
    NotifierProvider<HomeVisualNotifier, HomeVisualSettings>(
      HomeVisualNotifier.new,
    );

/// 当前主题选择；修改后立即重建 App 并保存到本机。
class ThemeModeNotifier extends Notifier<AppThemeMode> {
  @override
  AppThemeMode build() => ref.watch(appPreferencesProvider).themeMode;

  /// 切换跟随系统、浅色、深色或按时间自动切换。
  Future<void> setMode(AppThemeMode mode) async {
    state = mode;
    await ref.read(appPreferencesProvider).setThemeMode(mode);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, AppThemeMode>(
  ThemeModeNotifier.new,
);

/// 定时主题的浅色/深色开始时间。
class ThemeSchedule {
  const ThemeSchedule({required this.lightStart, required this.darkStart});

  final int lightStart;
  final int darkStart;

  /// 当前时刻应使用的亮度。
  Brightness brightnessAt(DateTime now) => brightnessForSchedule(
    now: now,
    lightStart: lightStart,
    darkStart: darkStart,
  );
}

class ThemeScheduleNotifier extends Notifier<ThemeSchedule> {
  @override
  ThemeSchedule build() {
    final prefs = ref.watch(appPreferencesProvider);
    return ThemeSchedule(
      lightStart: prefs.themeLightStart,
      darkStart: prefs.themeDarkStart,
    );
  }

  /// 更新任意一个时间并持久化；未传的一侧保持不变。
  Future<void> setTimes({int? lightStart, int? darkStart}) async {
    final next = ThemeSchedule(
      lightStart: lightStart ?? state.lightStart,
      darkStart: darkStart ?? state.darkStart,
    );
    state = next;
    await ref
        .read(appPreferencesProvider)
        .setThemeSchedule(lightStart: lightStart, darkStart: darkStart);
  }
}

final themeScheduleProvider =
    NotifierProvider<ThemeScheduleNotifier, ThemeSchedule>(
      ThemeScheduleNotifier.new,
    );
