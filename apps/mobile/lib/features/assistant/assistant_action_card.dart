/// 助手回答后的真实待办工具卡。
///
/// 只接受后端已校验的 DDL 来源 ID，并重新读取最新记录；
/// 所有状态修改都需要用户确认，计划只创建草稿，不自动确认。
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
import '../../data/remote/api_client.dart';
import '../../domain/models.dart';
import '../../domain/study_records.dart';

/// 从回答来源中提取待办工具；没有真实 DDL 来源时不显示。
class AssistantActionCards extends ConsumerWidget {
  const AssistantActionCards({super.key, required this.ddlSourceIds});

  /// 后端校验过的去重待办 ID。
  final List<String> ddlSourceIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ddlSourceIds.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: Gap.md),
        Padding(
          padding: const EdgeInsets.only(left: Gap.xs),
          child: Text(
            '可以接着做',
            style: AppText.label.copyWith(color: XueweiColors.of(context).pencil),
          ),
        ),
        for (final id in ddlSourceIds.take(2))
          Padding(
            padding: const EdgeInsets.only(top: Gap.xs),
            child: _DdlToolCard(ddlId: id),
          ),
      ],
    );
  }
}

/// 单个待办的工具卡；加载失败时只显示不可用原因，不阻塞阅读回答。
class _DdlToolCard extends ConsumerStatefulWidget {
  const _DdlToolCard({required this.ddlId});

  final String ddlId;

  @override
  ConsumerState<_DdlToolCard> createState() => _DdlToolCardState();
}

class _DdlToolCardState extends ConsumerState<_DdlToolCard> {
  Ddl? _todo;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  /// 按来源 ID 重新读取本人待办，避免使用模型生成的标题或状态。
  Future<void> _load() async {
    try {
      final todo = await ref.read(ddlRepositoryProvider).getById(widget.ddlId);
      if (!mounted) return;
      setState(() {
        _todo = todo;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        // 来源已失效、无权限或离线时不显示不可执行的工具卡；原文来源仍可查看。
        _loading = false;
      });
    }
  }

  /// 携带真实待办进入子任务拆解页；AI 子任务仍需用户确认。
  void _breakdown(Ddl todo) {
    context.push('/todos/subtasks', extra: todo);
  }

  /// 携带 DDL 进入专注页，不自动开始计时或创建云端会话。
  void _focus(Ddl todo) {
    context.push(
      Uri(
        path: '/focus',
        queryParameters: <String, String>{'task': todo.title, 'ddl': todo.id},
      ).toString(),
    );
  }

  /// 展示计划草稿确认卡；确认后才创建，创建后仍需在计划页正式确认。
  Future<void> _plan(Ddl todo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('加入今晚计划草稿？'),
        content: Text(
          '将添加“${todo.title}”，预计 25 分钟。\n'
          '只会创建草稿，不会自动确认或标记完成。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('创建草稿'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final now = DateTime.now();
      final date =
          '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final plan = await ref
          .read(studyRecordRepositoryProvider)
          .createPlan(
            planDate: date,
            availableMinutes: 120,
            items: <PlanItemDraft>[
              PlanItemDraft(
                ddlId: todo.id,
                title: todo.title,
                estimatedMinutes: 25,
              ),
            ],
          );
      ref.invalidate(studyPlansProvider(date));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('计划草稿已创建，请在计划页确认')),
      );
      await context.push('/study/plans/${plan.id}');
    } on Object catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 完成是正式状态修改，必须二次确认；成功后才更新卡片。
  Future<void> _complete(Ddl todo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('确认完成这项待办？'),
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
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await ref
          .read(ddlRepositoryProvider)
          .toggleDone(todo.id, currentlyDone: false);
      ref
        ..invalidate(ddlListProvider)
        ..invalidate(todayDdlsProvider);
      if (!mounted) return;
      setState(() => _todo = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已完成，周报会按真实完成时间统计')),
      );
    } on Object catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 展示真实后端错误，不把失败描述成已完成。
  void _showError(Object error) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    if (_loading) {
      return const AppCard(
        child: Row(
          children: <Widget>[
            LineIcon(AppIcons.target, size: 17),
            SizedBox(width: Gap.md),
            Expanded(child: Text('正在核对可执行的待办…')),
          ],
        ),
      );
    }
    final todo = _todo;
    if (todo == null) return const SizedBox.shrink();
    final done = todo.status == DdlStatus.done;
    return AppCard(
      borderColor: c.blue.withValues(alpha: 0.2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              LineIcon(AppIcons.target, size: 17, color: c.blue),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: Text(
                  todo.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.xs),
          Text(
            done ? '这项待办已经完成，可查看原文或继续拆解。' : '只在你确认后创建计划或修改状态。',
            style: AppText.caption.copyWith(color: c.pencil),
          ),
          const SizedBox(height: Gap.sm),
          Wrap(
            spacing: Gap.sm,
            runSpacing: Gap.xs,
            children: <Widget>[
              SecondaryButton(
                label: '拆步骤',
                icon: AppIcons.layers,
                expand: false,
                onTap: _busy ? null : () => _breakdown(todo),
              ),
              GhostButton(
                label: '开始专注',
                icon: AppIcons.timer,
                onTap: _busy ? null : () => _focus(todo),
              ),
              if (!done) ...<Widget>[
                GhostButton(
                  label: '加入计划',
                  icon: AppIcons.timetable,
                  onTap: _busy ? null : () => _plan(todo),
                ),
                GhostButton(
                  label: '确认完成',
                  icon: AppIcons.check,
                  color: c.green,
                  onTap: _busy ? null : () => _complete(todo),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
