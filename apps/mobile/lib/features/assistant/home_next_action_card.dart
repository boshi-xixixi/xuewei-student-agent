/// 首页“下一步”共用交互卡：执行、反馈、曝光与转化埋点。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../data/local/app_preferences.dart';
import '../../data/remote/api_client.dart';
import '../../domain/study_records.dart';
import 'next_action_controller.dart';
import 'next_actions.dart';
import 'suggestion_analytics.dart';

/// 首页下一步卡片；[compact] 用于 Bento 的蓝色主卡外层。
class HomeNextActionCard extends ConsumerStatefulWidget {
  const HomeNextActionCard({
    super.key,
    required this.action,
    this.emphasis = false,
    this.marker = false,
  });

  /// 本卡对应的真实建议与可执行动作。
  final AssistantNextAction action;

  /// 是否使用 Bento 蓝色主卡样式。
  final bool emphasis;

  /// 是否显示少量马克笔强调。
  final bool marker;

  @override
  ConsumerState<HomeNextActionCard> createState() => _HomeNextActionCardState();
}

class _HomeNextActionCardState extends ConsumerState<HomeNextActionCard> {
  bool _busy = false;
  bool _feedbackDone = false;
  late final SuggestionExposureTracker _exposure;

  @override
  void initState() {
    super.initState();
    _exposure = SuggestionExposureTracker(
      reported: ref.read(appPreferencesProvider).reportedSuggestionExposures,
    );
    Future<void>.microtask(_reportExposure);
  }

  AssistantNextAction get _action => widget.action;

  @override
  void didUpdateWidget(covariant HomeNextActionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.action.id != widget.action.id ||
        oldWidget.action.targetId != widget.action.targetId) {
      _feedbackDone = false;
      Future<void>.microtask(_reportExposure);
    }
  }

  /// 同一建议在当天、同一实验组只记一次曝光，并持久化去重键。
  Future<void> _reportExposure() async {
    if (!mounted) return;
    final now = DateTime.now();
    final day =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final variant = ref.read(homeVisualProvider).analyticsGroup;
    final key = analyticsTargetKey(_action.kind, _action.targetId);
    final exposureKey = SuggestionExposureTracker.keyFor(
      key,
      variant,
      day: day,
    );
    if (!_exposure.shouldReport(key, variant, day: day)) return;
    final preferences = ref.read(appPreferencesProvider);
    try {
      await NextActionAnalytics(ref).exposure(_action);
      await preferences.markSuggestionExposure(exposureKey);
    } on Object {
      // 曝光统计失败不影响建议内容和后续学习操作。
    }
  }

  /// 记录操作，但不让埋点异常阻断页面跳转。
  Future<void> _track(String operation, {String result = 'click'}) async {
    try {
      await NextActionAnalytics(ref)
          .interact(_action, operation, result: result);
    } on Object {
      // 本地队列通常不会失败；即使失败也不影响学习任务。
    }
  }

  /// 带着预设问题进入问答页。
  void _ask() {
    _track('ask');
    context.push('/assistant/chat?q=${Uri.encodeComponent(_action.question)}');
  }

  /// 查看原始记录，并保留完成转化的匿名关联。
  void _openOriginal() {
    _track('open_original');
    rememberHomeCompletionTarget(ref, _action);
    final route = _action.route;
    if (route != null) context.push(route);
  }

  /// 进入子任务拆解；AI 候选仍需用户确认。
  void _breakdown() {
    final todo = _action.todo;
    if (todo == null) return;
    _track('breakdown');
    context.push('/todos/subtasks', extra: todo);
  }

  /// 携带 DDL 进入专注页，不自动开始计时或创建云端会话。
  void _focus() {
    final todo = _action.todo;
    if (todo == null) return;
    _track('focus');
    context.push(
      Uri(
        path: '/focus',
        queryParameters: <String, String>{'task': todo.title, 'ddl': todo.id},
      ).toString(),
    );
  }

  /// 为当前 DDL 创建今晚计划草稿；用户之后仍需确认计划。
  Future<void> _createDraftPlan() async {
    final todo = _action.todo;
    if (todo == null || _busy) return;
    setState(() => _busy = true);
    try {
      final now = DateTime.now();
      final date =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final plan = await ref
          .read(studyRecordRepositoryProvider)
          .createPlan(
            planDate: date,
            availableMinutes: 120,
            items: <PlanItemDraft>[planDraftFromDdl(todo)],
          );
      await _track('plan', result: 'draft_created');
      ref.invalidate(studyPlansProvider(date));
      if (!mounted) return;
      await context.push('/study/plans/${plan.id}');
    } on Object catch (error) {
      await _track('plan', result: 'failed');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 二次确认后完成 DDL；这是明确的状态修改，不做静默自动完成。
  Future<void> _complete() async {
    final todo = _action.todo;
    if (todo == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('确认这项任务已经完成？'),
        content: Text(todo.title),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('确认完成'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      await _track('complete', result: 'cancelled');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(ddlRepositoryProvider).toggleDone(todo.id);
      ref
        ..invalidate(ddlListProvider)
        ..invalidate(todayDdlsProvider);
      await NextActionAnalytics(ref)
          .completed(_action, operation: 'quick_complete');
      await _track('complete', result: 'success');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已完成，首页建议已更新')));
      }
    } on Object catch (error) {
      await _track('complete', result: 'failed');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 反馈有用；只记录结果，不收集文字。
  Future<void> _useful() async {
    if (_feedbackDone) return;
    setState(() => _feedbackDone = true);
    await _track('feedback_useful', result: 'useful');
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已记录，后续会优先提供这类建议')));
    }
  }

  /// 减少同类建议；真实待办和通知不会被删除或标记完成。
  Future<void> _muteKind() async {
    await ref.read(homeVisualProvider.notifier).muteKind(_action.kind);
    await _track('feedback_less', result: 'less_requested');
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已减少这类首页建议，可在视觉实验页恢复')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.emphasis) return _buildBento(context);
    return _buildPaper(context);
  }

  /// A 版纸感卡片。
  Widget _buildPaper(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      color: c.blueWash.withValues(alpha: 0.5),
      borderColor: c.blue.withValues(alpha: 0.18),
      padding: const EdgeInsets.all(Gap.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              LineIcon(AppIcons.sparkle, size: 18, color: c.blue),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Text(
                  '下一步',
                  style: AppText.label.copyWith(color: c.blue, height: 1.2),
                ),
              ),
              _FeedbackButtons(
                done: _feedbackDone,
                onUseful: _useful,
                onLess: _muteKind,
                light: false,
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          Text(
            _action.label,
            style: AppText.bodySm.copyWith(
              color: c.inkSoft,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
          const SizedBox(height: Gap.md),
          Wrap(
            spacing: Gap.sm,
            runSpacing: Gap.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              SecondaryButton(
                label: '问问学委',
                icon: AppIcons.sparkle,
                onTap: _ask,
              ),
              if (_action.route != null)
                GhostButton(label: '查看原记录', onTap: _openOriginal),
            ],
          ),
          if (_action.quickActions.isNotEmpty) ...<Widget>[
            const SizedBox(height: Gap.sm),
            Wrap(
              spacing: Gap.xs,
              runSpacing: Gap.xs,
              children: <Widget>[
                _ActionText(label: '拆步骤', onTap: _breakdown),
                _ActionText(label: '开始专注', onTap: _focus),
                _ActionText(
                  label: '加入今晚计划',
                  onTap: _busy ? null : _createDraftPlan,
                ),
                _ActionText(label: '完成', onTap: _busy ? null : _complete),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Bento 蓝色主卡。
  Widget _buildBento(BuildContext context) {
    final c = XueweiColors.of(context);
    return Container(
      padding: const EdgeInsets.all(Gap.xl),
      decoration: BoxDecoration(
        color: c.blue,
        borderRadius: BorderRadius.circular(Radii.sheet),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '下一步',
                  style: AppText.label.copyWith(
                    color: c.onBlue,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              _FeedbackButtons(
                done: _feedbackDone,
                onUseful: _useful,
                onLess: _muteKind,
                light: true,
              ),
            ],
          ),
          const SizedBox(height: Gap.md),
          Text(
            _action.label,
            style: AppText.headline.copyWith(
              color: c.onBlue,
              height: 1.4,
              fontSize: 22,
            ),
          ),
          if (_action.quickActions.isNotEmpty) ...<Widget>[
            const SizedBox(height: Gap.md),
            Wrap(
              spacing: Gap.sm,
              runSpacing: Gap.sm,
              children: <Widget>[
                _HeroAction(label: '拆步骤', onTap: _breakdown),
                _HeroAction(label: '专注', onTap: _focus),
                _HeroAction(label: '今晚计划', onTap: _createDraftPlan),
                _HeroAction(label: '完成', onTap: _complete),
              ],
            ),
          ],
          const SizedBox(height: Gap.lg),
          Row(
            children: <Widget>[
              Expanded(
                child: _HeroMainButton(
                  label: '问问学委',
                  icon: AppIcons.sparkle,
                  filled: true,
                  onTap: _ask,
                ),
              ),
              if (_action.route != null) ...<Widget>[
                const SizedBox(width: Gap.sm),
                Expanded(
                  child: _HeroMainButton(
                    label: '查看',
                    icon: AppIcons.arrowRight,
                    filled: false,
                    onTap: _openOriginal,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 有用／减少此类的轻量反馈按钮。
class _FeedbackButtons extends StatelessWidget {
  const _FeedbackButtons({
    required this.done,
    required this.onUseful,
    required this.onLess,
    required this.light,
  });

  final bool done;
  final VoidCallback onUseful;
  final VoidCallback onLess;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final color = light ? c.onBlue.withValues(alpha: 0.8) : c.pencil;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          tooltip: '这条建议有用',
          visualDensity: VisualDensity.compact,
          onPressed: done ? null : onUseful,
          icon: LineIcon(
            AppIcons.check,
            size: 16,
            color: done ? c.green : color,
          ),
        ),
        IconButton(
          tooltip: '减少此类建议',
          visualDensity: VisualDensity.compact,
          onPressed: onLess,
          icon: LineIcon(AppIcons.x, size: 16, color: color),
        ),
      ],
    );
  }
}

/// A 版快捷文字操作。
class _ActionText extends StatelessWidget {
  const _ActionText({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 40),
        padding: const EdgeInsets.symmetric(horizontal: Gap.sm),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label),
    );
  }
}

/// Bento 蓝色主卡中的小操作。
class _HeroAction extends StatelessWidget {
  const _HeroAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Pressable(
      onTap: onTap,
      borderRadius: Radii.pillBr,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.md,
          vertical: Gap.sm,
        ),
        decoration: BoxDecoration(
          color: c.onBlue.withValues(alpha: 0.12),
          borderRadius: Radii.pillBr,
          border: Border.all(color: c.onBlue.withValues(alpha: 0.22)),
        ),
        child: Text(
          label,
          style: AppText.caption.copyWith(
            color: c.onBlue,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Bento 底部主按钮。
class _HeroMainButton extends StatelessWidget {
  const _HeroMainButton({
    required this.label,
    required this.icon,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Pressable(
      onTap: onTap,
      borderRadius: Radii.buttonBr,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: Gap.md),
        decoration: BoxDecoration(
          color: filled ? c.paperElevated : Colors.transparent,
          borderRadius: Radii.buttonBr,
          border: Border.all(
            color: filled ? c.paperElevated : c.onBlue.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            LineIcon(icon, size: 16, color: filled ? c.blue : c.onBlue),
            const SizedBox(width: Gap.xs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodySm.copyWith(
                  color: filled ? c.blue : c.onBlue,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
