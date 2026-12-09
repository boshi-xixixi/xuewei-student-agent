/// 首页建议的执行、反馈与转化埋点。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/app_preferences.dart';
import '../../data/remote/analytics_repository.dart';
import '../../domain/models.dart';
import '../../domain/study_records.dart';
import 'next_actions.dart';
import 'suggestion_analytics.dart';

/// 统一记录首页建议事件，A/B 两版共用同一属性结构。
class NextActionAnalytics {
  NextActionAnalytics(this._ref);

  final WidgetRef _ref;

  HomeVisualSettings get _visual => _ref.read(homeVisualProvider);

  String get _variant => _visual.analyticsGroup;

  /// 所有首页事件都带明确来源；未确认缓存不会伪装成 auto/manual。
  Map<String, Object?> get _experimentProps => _visual.experimentEventProps;

  /// 上报建议曝光；[targetKey] 只包含匿名摘要。
  Future<void> exposure(AssistantNextAction action) async {
    await _trackSafely(
      'briefing_view',
      props: <String, Object?>{
        'surface': 'home_next',
        'suggestion_id': action.id,
        'suggestion_type': action.kind,
        'target_key': analyticsTargetKey(action.kind, action.targetId),
        'variant': _variant,
        ..._experimentProps,
      },
    );
  }

  /// 上报点击、直接执行或反馈。
  Future<void> interact(
    AssistantNextAction action,
    String operation, {
    String result = 'click',
  }) async {
    await _trackSafely(
      'briefing_action',
      props: <String, Object?>{
        'surface': 'home_next',
        'suggestion_id': action.id,
        'suggestion_type': action.kind,
        'target_key': analyticsTargetKey(action.kind, action.targetId),
        'variant': _variant,
        ..._experimentProps,
        'operation': operation,
        'result': result,
      },
    );
  }

  /// 上报真实业务完成，供建议采纳后的漏斗使用。
  Future<void> completed(
    AssistantNextAction action, {
    required String operation,
  }) async {
    await _trackSafely(
      'ddl_complete',
      props: <String, Object?>{
        ..._experimentProps,
        'surface': 'home_next',
        'entry_source': 'home_next',
        'suggestion_id': action.id,
        'suggestion_type': action.kind,
        'target_key': analyticsTargetKey(action.kind, action.targetId),
        'variant': _variant,
        'operation': operation,
      },
    );
  }

  /// 埋点失败只静默降级，不影响拆分、专注、计划或完成等待办操作。
  Future<void> _trackSafely(
    String name, {
    required Map<String, Object?> props,
  }) async {
    try {
      await _ref.read(analyticsRepositoryProvider).track(name, props: props);
    } on Object {
      // 本地队列写入失败时不打断学习主流程。
    }
  }
}

/// 待办完成事件的全局来源关联；只保存匿名键，不保存标题。
///
/// 从首页建议进入待办页后写入，完成操作时由待办页读取并清除。
final pendingHomeCompletionProvider =
    NotifierProvider<PendingHomeCompletionNotifier, String?>(
      PendingHomeCompletionNotifier.new,
    );

/// 保存当前待办页对应的匿名建议目标；不保存业务 ID 或标题。
class PendingHomeCompletionNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// 更新关联目标，传 null 表示清除。
  void setTarget(String? value) => state = value;
}

/// 记录待办完成时的首页来源；返回是否存在关联。
Future<bool> reportDdlCompletionFromHome(
  WidgetRef ref, {
  required String ddlId,
  required bool wasDone,
}) async {
  if (wasDone) return false;
  final pending = ref.read(pendingHomeCompletionProvider);
  final expected = analyticsTargetKey('ddl', ddlId);
  if (pending != expected) return false;
  ref.read(pendingHomeCompletionProvider.notifier).setTarget(null);
  try {
    final visual = ref.read(homeVisualProvider);
    await ref
        .read(analyticsRepositoryProvider)
        .track(
          'ddl_complete',
          props: <String, Object?>{
            ...visual.experimentEventProps,
            'surface': 'home_next',
            'entry_source': 'home_next',
            'target_key': expected,
            'variant': visual.analyticsGroup,
            'operation': 'open_original',
          },
        );
  } on Object {
    // 归因失败不能让已经成功的待办完成操作显示为失败。
  }
  return true;
}

/// 判断一个待办是否为当前首页建议目标，用于路由跳转前建立关联。
void rememberHomeCompletionTarget(WidgetRef ref, AssistantNextAction action) {
  if (action.kind != 'ddl' || action.targetId == null) return;
  ref
      .read(pendingHomeCompletionProvider.notifier)
      .setTarget(analyticsTargetKey('ddl', action.targetId));
}

/// 只构造“加入今晚计划”的草稿，不自动确认，也不修改 DDL 状态。
PlanItemDraft planDraftFromDdl(Ddl todo) =>
    PlanItemDraft(ddlId: todo.id, title: todo.title, estimatedMinutes: 25);
