/// 今晚任务排序、计划创建与计划项执行。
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
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../domain/study_records.dart';

/// 今晚计划页；建议由后端确定性规则计算，不会自动创建或完成任务。
class TonightPlanPage extends ConsumerStatefulWidget {
  const TonightPlanPage({super.key});

  @override
  ConsumerState<TonightPlanPage> createState() => _TonightPlanPageState();
}

class _TonightPlanPageState extends ConsumerState<TonightPlanPage> {
  int _availableMinutes = 120;
  TonightSuggestion? _suggestion;
  bool _loading = true;
  bool _creating = false;
  Object? _error;
  final Set<int> _selected = <int>{};

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_generate);
  }

  /// 重新生成今晚建议；默认全选本次返回的任务，学生可以取消勾选。
  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(studyRecordRepositoryProvider)
          .tonight(availableMinutes: _availableMinutes);
      if (!mounted) return;
      setState(() {
        _suggestion = result;
        _selected
          ..clear()
          ..addAll(Iterable<int>.generate(result.items.length));
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 使用勾选项创建草稿计划；创建后进入详情，由用户明确确认。
  Future<void> _createPlan() async {
    final suggestion = _suggestion;
    if (suggestion == null || _selected.isEmpty || _creating) return;
    setState(() => _creating = true);
    try {
      final items = <PlanItemDraft>[
        for (var i = 0; i < suggestion.items.length; i++)
          if (_selected.contains(i)) suggestion.items[i].toDraft(),
      ];
      final plan = await ref
          .read(studyRecordRepositoryProvider)
          .createPlan(
            planDate: suggestion.date,
            availableMinutes: _availableMinutes,
            items: items,
          );
      ref.invalidate(studyPlansProvider(suggestion.date));
      if (!mounted) return;
      await context.push('/study/plans/${plan.id}');
      if (mounted) ref.invalidate(studyPlansProvider(suggestion.date));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final date = _suggestion?.date;
    final plansAsync = ref.watch(studyPlansProvider(date));
    final plans = plansAsync.value ?? const <StudyPlan>[];
    final suggestion = _suggestion;
    final selectedMinutes = suggestion == null
        ? 0
        : <int>[
            for (var i = 0; i < suggestion.items.length; i++)
              if (_selected.contains(i)) suggestion.items[i].estimatedMinutes,
          ].fold<int>(0, (sum, value) => sum + value);

    return DetailScaffold(
      title: '今晚计划',
      subtitle: '先按截止时间和优先级排序，再由你决定做哪些',
      onRefresh: () async {
        await _generate();
        ref.invalidate(studyPlansProvider(date));
      },
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('今晚可用时间', style: AppText.caption.copyWith(color: c.pencil)),
            const SizedBox(height: Gap.sm),
            Wrap(
              spacing: Gap.sm,
              children: <int>[30, 60, 120, 180].map((minutes) {
                return ChoiceChip(
                  label: Text('$minutes 分钟'),
                  selected: _availableMinutes == minutes,
                  onSelected: _loading
                      ? null
                      : (_) {
                          setState(() => _availableMinutes = minutes);
                          _generate();
                        },
                );
              }).toList(),
            ),
            if (plans.isNotEmpty) ...<Widget>[
              const SizedBox(height: Gap.xl),
              SectionHeader(
                title: '已有计划',
                count: plans.length,
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: Gap.sm),
              for (final plan in plans.take(3)) _ExistingPlanCard(plan: plan),
            ],
            const SizedBox(height: Gap.xl),
            SectionHeader(
              title: '建议顺序',
              count: suggestion?.items.length,
              padding: EdgeInsets.zero,
            ),
            const SizedBox(height: Gap.sm),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: Gap.xxl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              EmptyState(
                icon: AppIcons.circleAlert,
                title: '今晚建议加载失败',
                description: apiErrorMessage(_error!),
                actionLabel: '重新生成',
                onAction: _generate,
              )
            else if (suggestion == null || suggestion.items.isEmpty)
              const EmptyState(
                icon: AppIcons.circleCheck,
                title: '今晚没有待办建议',
                description: '新的作业、子任务和临近截止时间会出现在这里，不会凭空生成学习任务。',
              )
            else ...<Widget>[
              for (var i = 0; i < suggestion.items.length; i++)
                _SuggestionTile(
                  item: suggestion.items[i],
                  selected: _selected.contains(i),
                  onChanged: (value) {
                    setState(() {
                      if (value == true) {
                        _selected.add(i);
                      } else {
                        _selected.remove(i);
                      }
                    });
                  },
                ),
              if (suggestion.deferredCount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gap.md),
                  child: Text(
                    '另有 ${suggestion.deferredCount} 项未纳入本次建议；今晚做不完可以明天再安排。',
                    style: AppText.caption.copyWith(
                      color: c.pencil,
                      height: 1.5,
                    ),
                  ),
                ),
              const SizedBox(height: Gap.sm),
              PrimaryButton(
                label: _selected.isEmpty
                    ? '请至少选择一项'
                    : '生成计划草稿（${_selected.length} 项 · 约 $selectedMinutes 分钟）',
                icon: AppIcons.plus,
                loading: _creating,
                onTap: _selected.isEmpty ? null : _createPlan,
              ),
              const SizedBox(height: Gap.sm),
              Text(
                '创建后仍需确认；完成计划项不会自动完成原待办。',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.pencil),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 已存在的计划入口，展示状态和完成进度。
class _ExistingPlanCard extends StatelessWidget {
  const _ExistingPlanCard({required this.plan});

  final StudyPlan plan;

  /// 计划状态转中文。
  String get _statusLabel => switch (plan.status) {
    'draft' => '草稿待确认',
    'confirmed' => '已确认',
    'in_progress' => '进行中',
    'completed' => '已完成',
    _ => plan.status,
  };

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final done = plan.items
        .where((item) => item.status == 'completed' || item.status == 'skipped')
        .length;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: AppCard(
        onTap: () => context.push('/study/plans/${plan.id}'),
        padding: const EdgeInsets.all(Gap.md),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(plan.title, style: AppText.bodyStrong),
                  const SizedBox(height: 3),
                  Text(
                    '$_statusLabel · $done/${plan.items.length} 项 · ${plan.availableMinutes} 分钟',
                    style: AppText.caption.copyWith(color: c.pencil),
                  ),
                ],
              ),
            ),
            const LineIcon(AppIcons.chevronRight, size: 18),
          ],
        ),
      ),
    );
  }
}

/// 单条今晚建议及选择框。
class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.item,
    required this.selected,
    required this.onChanged,
  });

  final TonightItem item;
  final bool selected;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(Gap.sm, Gap.md, Gap.md, Gap.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Checkbox(value: selected, onChanged: onChanged),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(item.title, style: AppText.bodyStrong),
                  const SizedBox(height: 4),
                  Text(
                    '约 ${item.estimatedMinutes} 分钟 · ${item.reasons.join(' · ')}',
                    style: AppText.caption.copyWith(
                      color: c.pencil,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单条学习计划详情，支持确认、完成、跳过和进入专注。
class StudyPlanPage extends ConsumerStatefulWidget {
  const StudyPlanPage({super.key, required this.planId});

  final String planId;

  @override
  ConsumerState<StudyPlanPage> createState() => _StudyPlanPageState();
}

class _StudyPlanPageState extends ConsumerState<StudyPlanPage> {
  bool _busy = false;

  /// 确认草稿计划；重复确认由后端幂等处理。
  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(studyRecordRepositoryProvider).confirmPlan(widget.planId);
      _refresh();
    } on Object catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 更新计划项状态，不改动关联 DDL 的完成状态。
  Future<void> _updateItem(StudyPlanItem item, String status) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(studyRecordRepositoryProvider)
          .updatePlanItem(widget.planId, item.id, status: status);
      _refresh();
    } on Object catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 刷新详情和计划列表。
  void _refresh() {
    ref.invalidate(studyPlanProvider(widget.planId));
    ref.invalidate(studyPlansProvider(null));
  }

  /// 显示可核对的后端错误。
  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final asyncPlan = ref.watch(studyPlanProvider(widget.planId));
    return DetailScaffold(
      title: '学习计划',
      subtitle: '每完成一步再勾选；原待办需要单独确认完成',
      onRefresh: () async {
        ref.invalidate(studyPlanProvider(widget.planId));
        await ref.read(studyPlanProvider(widget.planId).future);
      },
      body: AsyncView<StudyPlan>(
        value: asyncPlan,
        onRetry: () => ref.invalidate(studyPlanProvider(widget.planId)),
        builder: (plan) {
          final done = plan.items
              .where(
                (item) =>
                    item.status == 'completed' || item.status == 'skipped',
              )
              .length;
          final canFocus = plan.status != 'draft';
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(plan.title, style: AppText.headline),
                          ),
                          AppTag(
                            switch (plan.status) {
                              'draft' => '待确认',
                              'confirmed' => '已确认',
                              'in_progress' => '进行中',
                              'completed' => '已完成',
                              _ => plan.status,
                            },
                            tone: plan.status == 'draft'
                                ? TagTone.amber
                                : TagTone.blue,
                          ),
                        ],
                      ),
                      const SizedBox(height: Gap.xs),
                      Text(
                        '${plan.planDate} · $done/${plan.items.length} 项 · 可用 ${plan.availableMinutes} 分钟',
                        style: AppText.caption.copyWith(color: c.pencil),
                      ),
                      if (plan.status == 'draft') ...<Widget>[
                        const SizedBox(height: Gap.lg),
                        PrimaryButton(
                          label: '确认计划并开始',
                          icon: AppIcons.check,
                          loading: _busy,
                          onTap: _confirm,
                        ),
                        const SizedBox(height: Gap.sm),
                        Text(
                          '确认后才能从计划项进入专注；计划仍可随时调整状态。',
                          style: AppText.caption.copyWith(color: c.pencil),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: Gap.xl),
                for (final item in plan.items)
                  _PlanItemCard(
                    item: item,
                    canFocus: canFocus,
                    busy: _busy,
                    onStatus: (status) => _updateItem(item, status),
                    onFocusReturn: _refresh,
                  ),
                const SizedBox(height: Gap.md),
                Text(
                  '专注结束后，实际秒数会回写到关联计划项和子任务；网络失败时仍保留本机计时记录。',
                  style: AppText.caption.copyWith(color: c.pencil, height: 1.6),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 单个计划项的状态、实际用时和操作。
class _PlanItemCard extends StatelessWidget {
  const _PlanItemCard({
    required this.item,
    required this.canFocus,
    required this.busy,
    required this.onStatus,
    required this.onFocusReturn,
  });

  final StudyPlanItem item;
  final bool canFocus;
  final bool busy;
  final ValueChanged<String> onStatus;

  /// 从专注页返回后刷新实际用时。
  final VoidCallback onFocusReturn;

  /// 状态转中文。
  String get _statusLabel => switch (item.status) {
    'in_progress' => '进行中',
    'completed' => '已完成',
    'skipped' => '已跳过',
    _ => '待开始',
  };

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final finished = item.status == 'completed' || item.status == 'skipped';
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    item.title,
                    style: AppText.bodyStrong.copyWith(
                      decoration: item.status == 'completed'
                          ? TextDecoration.lineThrough
                          : null,
                      color: finished ? c.pencil : c.ink,
                    ),
                  ),
                ),
                AppTag(
                  _statusLabel,
                  tone: finished ? TagTone.neutral : TagTone.blue,
                ),
              ],
            ),
            const SizedBox(height: Gap.xs),
            Text(
              '预计 ${item.estimatedMinutes} 分钟'
              '${item.actualSeconds > 0 ? ' · 已专注 ${(item.actualSeconds / 60).round()} 分钟' : ''}',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
            const SizedBox(height: Gap.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: Gap.xs,
              children: <Widget>[
                if (!finished)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () {
                            if (!canFocus) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('请先确认计划，再开始专注')),
                              );
                              return;
                            }
                            final query = <String, String>{
                              'task': item.title,
                              if (item.ddlId != null) 'ddl': item.ddlId!,
                              if (item.subtaskId != null)
                                'subtask': item.subtaskId!,
                              'planItem': item.id,
                            };
                            context
                                .push(
                                  Uri(
                                    path: '/focus',
                                    queryParameters: query,
                                  ).toString(),
                                )
                                .then((_) {
                                  if (context.mounted) onFocusReturn();
                                });
                          },
                    child: const Text('专注'),
                  ),
                if (item.status != 'completed')
                  TextButton(
                    onPressed: busy ? null : () => onStatus('completed'),
                    child: Text(item.status == 'skipped' ? '标记完成' : '完成'),
                  ),
                if (item.status != 'skipped')
                  TextButton(
                    onPressed: busy ? null : () => onStatus('skipped'),
                    child: const Text('跳过'),
                  ),
                if (finished)
                  TextButton(
                    onPressed: busy ? null : () => onStatus('pending'),
                    child: const Text('恢复待办'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
