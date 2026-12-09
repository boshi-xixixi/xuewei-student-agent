/// 专注番茄钟状态与计时规则。
///
/// 倒计时以“计划结束时间”为基准，而不是依赖定时器每秒累加；
/// 因此 App 进入后台、锁屏或事件循环短暂阻塞后，恢复时仍能得到正确剩余时间。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/local/app_preferences.dart';
import '../../domain/study_records.dart';

/// 番茄钟阶段：专注或短休息。
enum FocusPhase { focus, rest }

/// 计时器运行状态。
enum FocusTimerStatus { idle, running, paused, finished }

/// 不可变的计时快照。
class FocusTimerState {
  const FocusTimerState({
    this.phase = FocusPhase.focus,
    this.status = FocusTimerStatus.idle,
    this.focusMinutes = 25,
    this.restMinutes = 5,
    this.remainingSec = 25 * 60,
    this.planTotalSec = 25 * 60,
    this.remainingAtPauseSec,
    this.endsAt,
    this.startedAt,
    this.taskTitle,
    this.taskId,
    this.subtaskId,
    this.planItemId,
    this.cloudSessionId,
    this.cloudSyncing = false,
    this.cloudSyncFailed = false,
  });

  final FocusPhase phase;
  final FocusTimerStatus status;
  final int focusMinutes;
  final int restMinutes;

  /// 当前阶段剩余秒数。
  final int remainingSec;

  /// 当前阶段计划总秒数，用于绘制进度。
  final int planTotalSec;

  /// 暂停时保存的剩余秒数。
  final int? remainingAtPauseSec;

  /// 运行中的绝对结束时间。
  final DateTime? endsAt;

  /// 本次专注开始时间，仅用于本机记录。
  final DateTime? startedAt;

  /// 关联的待办标题；为空表示自由专注。
  final String? taskTitle;

  /// 关联的 DDL ID，用于云端专注记录；旧页面未传时为 null。
  final String? taskId;

  /// 关联子任务 ID，专注结束后由后端累计实际用时。
  final String? subtaskId;

  /// 关联计划项 ID，专注结束后由后端累计实际用时。
  final String? planItemId;

  /// 服务端会话 ID；为空表示尚未同步或同步失败。
  final String? cloudSessionId;

  /// 是否有云端事件正在提交。
  final bool cloudSyncing;

  /// 最近一次云端同步是否失败；本地计时和记录仍保留。
  final bool cloudSyncFailed;

  /// 完成比例 0..1。
  double get progress =>
      planTotalSec == 0 ? 0 : 1 - remainingSec / planTotalSec;

  /// 复制并更新状态；[clearSchedule] 只清除绝对结束时间，不丢失本次开始时间。
  FocusTimerState copyWith({
    FocusPhase? phase,
    FocusTimerStatus? status,
    int? focusMinutes,
    int? restMinutes,
    int? remainingSec,
    int? planTotalSec,
    int? remainingAtPauseSec,
    DateTime? endsAt,
    DateTime? startedAt,
    String? taskTitle,
    String? taskId,
    String? subtaskId,
    String? planItemId,
    String? cloudSessionId,
    bool? cloudSyncing,
    bool? cloudSyncFailed,
    bool clearSchedule = false,
    bool clearTask = false,
  }) {
    return FocusTimerState(
      phase: phase ?? this.phase,
      status: status ?? this.status,
      focusMinutes: focusMinutes ?? this.focusMinutes,
      restMinutes: restMinutes ?? this.restMinutes,
      remainingSec: remainingSec ?? this.remainingSec,
      planTotalSec: planTotalSec ?? this.planTotalSec,
      remainingAtPauseSec: remainingAtPauseSec ?? this.remainingAtPauseSec,
      endsAt: clearSchedule ? null : endsAt ?? this.endsAt,
      // 暂停只清除绝对结束时间，必须保留本次开始时间用于结束记录和首页横幅。
      startedAt: startedAt ?? this.startedAt,
      taskTitle: clearTask ? null : taskTitle ?? this.taskTitle,
      taskId: clearTask ? null : taskId ?? this.taskId,
      subtaskId: clearTask ? null : subtaskId ?? this.subtaskId,
      planItemId: clearTask ? null : planItemId ?? this.planItemId,
      cloudSessionId: cloudSessionId ?? this.cloudSessionId,
      cloudSyncing: cloudSyncing ?? this.cloudSyncing,
      cloudSyncFailed: cloudSyncFailed ?? this.cloudSyncFailed,
    );
  }
}

/// 全局专注控制器；离开页面后计时仍保留。
class FocusController extends Notifier<FocusTimerState> {
  Timer? _timer;

  /// 云端事件串行链，避免开始请求未返回时先发送暂停或结束。
  Future<void> _cloudQueue = Future<void>.value();

  /// 本轮专注的幂等创建键，重置后才清空。
  String? _clientSessionId;

  /// 首次创建使用的开始时间，失败补建时仍保留原始时间。
  DateTime? _cloudStartedAt;

  /// 是否正在结束并重置，防止连续点击造成重复本机记录。
  bool _finishing = false;

  @override
  FocusTimerState build() {
    ref.onDispose(() => _timer?.cancel());
    return const FocusTimerState();
  }

  /// 关联待办；仅在尚未开始时允许更换，避免计时记录串任务。
  void attachTask(
    String? title, {
    String? taskId,
    String? subtaskId,
    String? planItemId,
  }) {
    if (state.status != FocusTimerStatus.idle) return;
    state = state.copyWith(
      taskTitle: title,
      taskId: taskId,
      subtaskId: subtaskId,
      planItemId: planItemId,
      clearTask:
          title == null &&
          taskId == null &&
          subtaskId == null &&
          planItemId == null,
    );
  }

  /// 开始或继续当前阶段。
  void start() {
    if (_finishing || state.status == FocusTimerStatus.running) return;
    final now = DateTime.now();
    final remaining = state.status == FocusTimerStatus.paused
        ? (state.remainingAtPauseSec ?? state.remainingSec)
        : state.remainingSec;
    state = state.copyWith(
      status: FocusTimerStatus.running,
      remainingSec: remaining,
      endsAt: now.add(Duration(seconds: remaining)),
      startedAt: state.startedAt ?? now,
      clearSchedule: false,
    );
    _scheduleTick();
    if (state.phase == FocusPhase.focus) {
      if (_clientSessionId == null) {
        _cloudStartedAt = now;
        _clientSessionId =
            'mobile-${now.microsecondsSinceEpoch}-${state.taskId ?? 'free'}';
        _enqueueCloud('create', now, abandoned: false);
      } else {
        _enqueueCloud('resume', now, abandoned: false);
      }
    }
  }

  /// 按本地操作顺序提交云端事件；单个事件失败不会阻断后续事件。
  Future<void> _enqueueCloud(
    String action,
    DateTime at, {
    required bool abandoned,
  }) {
    _cloudQueue = _cloudQueue.then(
      (_) => _runCloudAction(action, at, abandoned: abandoned),
    );
    return _cloudQueue;
  }

  /// 执行创建、暂停、恢复或结束；尚未创建成功时先幂等补建。
  Future<void> _runCloudAction(
    String action,
    DateTime at, {
    required bool abandoned,
  }) async {
    final repository = ref.read(studyRecordRepositoryProvider);
    var sessionId = state.cloudSessionId;
    if (sessionId == null) {
      final startedAt = _cloudStartedAt ?? at;
      final created = await _syncCloud(
        () => repository.startFocus(
          clientSessionId: _clientSessionId!,
          plannedMinutes: state.focusMinutes,
          startedAt: startedAt,
          ddlId: state.taskId,
          subtaskId: state.subtaskId,
          planItemId: state.planItemId,
        ),
      );
      if (created == null) return;
      sessionId = created.id;
    }
    if (!ref.mounted) return;
    if (action == 'create') {
      state = state.copyWith(cloudSessionId: sessionId);
      return;
    }

    final record = await _syncCloud(() {
      return switch (action) {
        'pause' => repository.pauseFocus(sessionId!, at),
        'resume' => repository.resumeFocus(sessionId!, at),
        'end' => repository.endFocus(sessionId!, at, abandoned: abandoned),
        _ => repository.resumeFocus(sessionId!, at),
      };
    });
    if (record != null) {
      state = state.copyWith(cloudSessionId: record.id);
    }
  }

  /// 统一处理云端事件状态；网络失败只标记，不改变本地计时。
  Future<FocusSessionRecord?> _syncCloud(
    Future<FocusSessionRecord> Function() action,
  ) async {
    if (!ref.mounted) return null;
    state = state.copyWith(cloudSyncing: true, cloudSyncFailed: false);
    try {
      final session = await action();
      if (!ref.mounted) return null;
      state = state.copyWith(
        cloudSessionId: session.id,
        cloudSyncing: false,
        cloudSyncFailed: false,
      );
      ref.invalidate(cloudFocusStatsProvider);
      return session;
    } on Object {
      if (!ref.mounted) return null;
      // 创建失败后，队列中的下一个动作会使用同一幂等键补建；
      // 已结束本地流程时不再用旧动作覆盖最新的失败状态。
      state = state.copyWith(cloudSyncing: false, cloudSyncFailed: true);
      return null;
    }
  }

  /// 暂停并保存剩余秒数。
  void pause() {
    if (_finishing || state.status != FocusTimerStatus.running) return;
    final now = DateTime.now();
    final remaining = _currentRemaining();
    _timer?.cancel();
    state = state.copyWith(
      status: FocusTimerStatus.paused,
      remainingSec: remaining,
      remainingAtPauseSec: remaining,
      clearSchedule: true,
    );
    if (_clientSessionId != null) {
      unawaited(_enqueueCloud('pause', now, abandoned: false));
    }
  }

  /// 结束当前阶段；专注阶段记录实际专注秒数，休息阶段不写记录。
  Future<void> stopAndRecord() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await _endCloudSession(abandoned: false);
      await _saveFocusRecord(
        completed: state.status == FocusTimerStatus.finished,
      );
      _reset();
    } finally {
      _finishing = false;
    }
  }

  /// 放弃本次计时并回到初始状态；若已创建云端会话则标记为中断。
  Future<void> discard() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await _endCloudSession(abandoned: true);
      _reset();
    } finally {
      _finishing = false;
    }
  }

  /// 结束云端会话；失败只保留同步失败标记，不删除本机记录。
  Future<void> _endCloudSession({required bool abandoned}) async {
    if (_clientSessionId == null) return;
    await _enqueueCloud('end', DateTime.now(), abandoned: abandoned);
  }

  /// 切换专注/休息；仅允许在未运行时切换。
  Future<void> switchPhase(FocusPhase phase) async {
    if (_finishing ||
        state.status == FocusTimerStatus.running ||
        state.phase == phase) {
      return;
    }
    final shouldSave =
        state.phase == FocusPhase.focus &&
        state.status == FocusTimerStatus.finished;
    if (shouldSave) _finishing = true;
    try {
      if (shouldSave) {
        await _endCloudSession(abandoned: false);
        await _saveFocusRecord(completed: true);
        // 每一轮专注都是新的云端会话；任务关联可以继续保留。
        _clientSessionId = null;
        _cloudStartedAt = null;
      }
      _timer?.cancel();
      final minutes = phase == FocusPhase.focus
          ? state.focusMinutes
          : state.restMinutes;
      state = FocusTimerState(
        phase: phase,
        focusMinutes: state.focusMinutes,
        restMinutes: state.restMinutes,
        remainingSec: minutes * 60,
        planTotalSec: minutes * 60,
        taskTitle: state.taskTitle,
        taskId: state.taskId,
        subtaskId: state.subtaskId,
        planItemId: state.planItemId,
      );
    } finally {
      _finishing = false;
    }
  }

  /// 修改专注或休息时长，单位为分钟；会重置当前阶段。
  void setDurations({int? focusMinutes, int? restMinutes}) {
    if (_finishing) return;
    final focus = (focusMinutes ?? state.focusMinutes).clamp(5, 120);
    final rest = (restMinutes ?? state.restMinutes).clamp(1, 30);
    final minutes = state.phase == FocusPhase.focus ? focus : rest;
    _timer?.cancel();
    state = FocusTimerState(
      phase: state.phase,
      focusMinutes: focus,
      restMinutes: rest,
      remainingSec: minutes * 60,
      planTotalSec: minutes * 60,
      taskTitle: state.taskTitle,
      taskId: state.taskId,
      subtaskId: state.subtaskId,
      planItemId: state.planItemId,
    );
  }

  /// App 从后台恢复时立即按系统时间校准。
  void syncFromClock() {
    if (state.status != FocusTimerStatus.running) return;
    final remaining = _currentRemaining();
    if (remaining <= 0) {
      _completePhase();
    } else {
      state = state.copyWith(remainingSec: remaining);
    }
  }

  /// 启动每秒刷新的轻量定时器；页面不可见时由系统自动节流。
  void _scheduleTick() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final remaining = _currentRemaining();
      if (remaining <= 0) {
        _completePhase();
      } else {
        state = state.copyWith(remainingSec: remaining);
      }
    });
  }

  /// 根据绝对结束时间计算剩余秒数，按毫秒向上取整，避免多停一秒。
  int _currentRemaining() {
    final endsAt = state.endsAt;
    if (endsAt == null) return state.remainingSec;
    final milliseconds = endsAt.difference(DateTime.now()).inMilliseconds;
    return (milliseconds / 1000).ceil();
  }

  /// 本次已经专注的秒数；暂停期间不计入。
  int _elapsedFocusSec() {
    final total = state.planTotalSec;
    final remaining = state.status == FocusTimerStatus.running
        ? _currentRemaining()
        : state.remainingSec;
    return (total - remaining).clamp(0, total);
  }

  /// 阶段完成后停止计时；不自动开始下一阶段，避免突然打扰。
  void _completePhase() {
    _timer?.cancel();
    state = state.copyWith(
      status: FocusTimerStatus.finished,
      remainingSec: 0,
      remainingAtPauseSec: 0,
      clearSchedule: true,
    );
  }

  /// 保存一次有效专注；不足 30 秒的误触不形成统计记录。
  Future<void> _saveFocusRecord({required bool completed}) async {
    if (state.phase != FocusPhase.focus || state.startedAt == null) return;
    final elapsed = _elapsedFocusSec();
    if (elapsed < 30) return;
    await ref
        .read(appPreferencesProvider)
        .addFocusRecord(
          FocusRecord(
            startedAt: state.startedAt!,
            durationSec: elapsed,
            completed: completed,
            taskTitle: state.taskTitle,
          ),
        );
    ref.invalidate(focusHistoryProvider);
  }

  /// 恢复为初始专注状态，保留用户设置的时长。
  void _reset() {
    _timer?.cancel();
    _clientSessionId = null;
    _cloudStartedAt = null;
    state = FocusTimerState(
      focusMinutes: state.focusMinutes,
      restMinutes: state.restMinutes,
      remainingSec: state.focusMinutes * 60,
      planTotalSec: state.focusMinutes * 60,
    );
  }
}

final focusControllerProvider =
    NotifierProvider<FocusController, FocusTimerState>(FocusController.new);

/// 本机专注历史；结束记录后失效并重新读取。
final focusHistoryProvider = Provider<List<FocusRecord>>((ref) {
  return ref.watch(appPreferencesProvider).focusHistory;
});

/// 今日累计专注秒数，按记录开始时间归属本地自然日。
final todayFocusSecondsProvider = Provider<int>((ref) {
  final now = DateTime.now();
  return ref
      .watch(focusHistoryProvider)
      .where(
        (record) =>
            record.startedAt.year == now.year &&
            record.startedAt.month == now.month &&
            record.startedAt.day == now.day,
      )
      .fold<int>(0, (sum, record) => sum + record.durationSec);
});
