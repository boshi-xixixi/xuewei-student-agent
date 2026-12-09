/// DDL 子任务管理与 AI 拆解候选确认。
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
import '../../domain/models.dart';
import '../../domain/study_records.dart';

/// 子任务页；[ddl] 提供标题和课程等展示信息。
class SubtasksPage extends ConsumerStatefulWidget {
  const SubtasksPage({super.key, required this.ddl});

  final Ddl ddl;

  @override
  ConsumerState<SubtasksPage> createState() => _SubtasksPageState();
}

class _SubtasksPageState extends ConsumerState<SubtasksPage> {
  bool _busy = false;
  List<TaskCandidate>? _candidates;
  final Set<int> _selectedCandidates = <int>{};
  bool _aiLoading = false;
  Object? _aiError;

  /// 刷新子任务、今晚建议和待办列表。
  void _refresh() {
    ref.invalidate(subtasksProvider(widget.ddl.id));
    ref.invalidate(ddlListProvider);
  }

  /// 切换子任务完成状态；忽略状态使用 dismissed，不影响原 DDL。
  Future<void> _setStatus(SubtaskRecord item, String status) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(studyRecordRepositoryProvider)
          .updateSubtask(item.id, status: status);
      _refresh();
    } on Object catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 删除子任务，计划中的标题快照不会被级联删除。
  Future<void> _delete(SubtaskRecord item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这个子任务？'),
        content: Text(item.title),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(studyRecordRepositoryProvider).deleteSubtask(item.id);
      _refresh();
    } on Object catch (error) {
      _showError(error);
    }
  }

  /// 打开新增或编辑弹层。
  Future<void> _edit([SubtaskRecord? item]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SubtaskEditor(ddlId: widget.ddl.id, existing: item),
    );
    if (saved == true) _refresh();
  }

  /// 请求 AI 拆解；候选只在本页暂存，不直接写数据库。
  Future<void> _generateCandidates() async {
    setState(() {
      _aiLoading = true;
      _aiError = null;
    });
    try {
      final result = await ref
          .read(studyRecordRepositoryProvider)
          .aiTaskCandidates(widget.ddl.id);
      if (!mounted) return;
      setState(() {
        _candidates = result;
        _selectedCandidates
          ..clear()
          ..addAll(Iterable<int>.generate(result.length));
      });
    } on Object catch (error) {
      if (mounted) setState(() => _aiError = error);
    } finally {
      if (mounted) setState(() => _aiLoading = false);
    }
  }

  /// 批量确认勾选候选，成功后清空候选区并刷新正式列表。
  Future<void> _confirmCandidates() async {
    final candidates = _candidates;
    if (candidates == null || _selectedCandidates.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(studyRecordRepositoryProvider).confirmTaskCandidates(
        widget.ddl.id,
        <TaskCandidate>[
          for (var i = 0; i < candidates.length; i++)
            if (_selectedCandidates.contains(i)) candidates[i],
        ],
      );
      if (!mounted) return;
      setState(() {
        _candidates = null;
        _selectedCandidates.clear();
      });
      _refresh();
    } on Object catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 显示真实错误信息。
  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final asyncItems = ref.watch(subtasksProvider(widget.ddl.id));
    final items = asyncItems.value ?? const <SubtaskRecord>[];
    final pending = items.where((item) => !item.isClosed).toList();
    final closed = items.where((item) => item.isClosed).toList();

    return DetailScaffold(
      title: '拆分任务',
      subtitle: widget.ddl.title,
      actions: <Widget>[
        IconButton(
          tooltip: '新增子任务',
          onPressed: () => _edit(),
          icon: const LineIcon(AppIcons.plus),
        ),
      ],
      onRefresh: () async {
        ref.invalidate(subtasksProvider(widget.ddl.id));
        await ref.read(subtasksProvider(widget.ddl.id).future);
      },
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: PrimaryButton(
                    label: '手动添加',
                    icon: AppIcons.plus,
                    onTap: () => _edit(),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: SecondaryButton(
                    label: _aiLoading ? 'AI 拆解中…' : 'AI 拆解',
                    icon: AppIcons.sparkle,
                    onTap: _aiLoading ? null : _generateCandidates,
                  ),
                ),
              ],
            ),
            if (_aiError != null) ...<Widget>[
              const SizedBox(height: Gap.md),
              Text(
                'AI 拆解失败：${apiErrorMessage(_aiError!)}。仍可手动添加。',
                style: AppText.caption.copyWith(color: c.red, height: 1.5),
              ),
            ],
            if (_candidates != null) ...<Widget>[
              const SizedBox(height: Gap.xl),
              _CandidatesPanel(
                candidates: _candidates!,
                selected: _selectedCandidates,
                busy: _busy,
                onToggle: (index, value) {
                  setState(() {
                    if (value == true) {
                      _selectedCandidates.add(index);
                    } else {
                      _selectedCandidates.remove(index);
                    }
                  });
                },
                onConfirm: _confirmCandidates,
              ),
            ],
            const SizedBox(height: Gap.xl),
            if (asyncItems.hasError && items.isEmpty)
              EmptyState(
                icon: AppIcons.circleAlert,
                title: '子任务加载失败',
                description: apiErrorMessage(asyncItems.error!),
                actionLabel: '重试',
                onAction: () => ref.invalidate(subtasksProvider(widget.ddl.id)),
              )
            else if (items.isEmpty && !asyncItems.isLoading)
              const EmptyState(
                icon: AppIcons.listChecks,
                title: '还没有拆分步骤',
                description: '把作业拆成约 25 分钟就能开始的小动作，今晚会按预计耗时安排。',
              )
            else ...<Widget>[
              SectionHeader(
                title: '待完成',
                count: pending.length,
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: Gap.sm),
              for (final item in pending)
                _SubtaskTile(
                  item: item,
                  busy: _busy,
                  onStatus: (status) => _setStatus(item, status),
                  onEdit: () => _edit(item),
                  onDelete: () => _delete(item),
                ),
              if (closed.isNotEmpty) ...<Widget>[
                const SizedBox(height: Gap.lg),
                SectionHeader(
                  title: '已结束',
                  count: closed.length,
                  padding: EdgeInsets.zero,
                ),
                const SizedBox(height: Gap.sm),
                for (final item in closed)
                  _SubtaskTile(
                    item: item,
                    busy: _busy,
                    onStatus: (status) => _setStatus(item, status),
                    onEdit: () => _edit(item),
                    onDelete: () => _delete(item),
                  ),
              ],
            ],
            const SizedBox(height: Gap.lg),
            Text(
              '子任务全部完成不会自动勾选原待办；请根据整个 DDL 的实际完成情况单独确认。',
              style: AppText.caption.copyWith(color: c.pencil, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }
}

/// AI 候选列表与确认操作。
class _CandidatesPanel extends StatelessWidget {
  const _CandidatesPanel({
    required this.candidates,
    required this.selected,
    required this.busy,
    required this.onToggle,
    required this.onConfirm,
  });

  final List<TaskCandidate> candidates;
  final Set<int> selected;
  final bool busy;
  final void Function(int index, bool? value) onToggle;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      color: c.blueWash.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('AI 候选尚未保存', style: AppText.bodyStrong),
          const SizedBox(height: Gap.xs),
          Text(
            '勾选需要的步骤并确认，不会自动修改原待办。',
            style: AppText.caption.copyWith(color: c.pencil),
          ),
          const SizedBox(height: Gap.md),
          for (var i = 0; i < candidates.length; i++)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Checkbox(
                  value: selected.contains(i),
                  onChanged: (value) => onToggle(i, value),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: Gap.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(candidates[i].title, style: AppText.bodySm),
                        const SizedBox(height: 3),
                        Text(
                          '约 ${candidates[i].estimatedMinutes} 分钟 · 依据：${candidates[i].evidence}',
                          style: AppText.caption.copyWith(
                            color: c.pencil,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: Gap.md),
          PrimaryButton(
            label: '确认添加 ${selected.length} 项',
            icon: AppIcons.check,
            loading: busy,
            onTap: selected.isEmpty ? null : onConfirm,
          ),
        ],
      ),
    );
  }
}

/// 单个子任务及状态操作。
class _SubtaskTile extends StatelessWidget {
  const _SubtaskTile({
    required this.item,
    required this.busy,
    required this.onStatus,
    required this.onEdit,
    required this.onDelete,
  });

  final SubtaskRecord item;
  final bool busy;
  final ValueChanged<String> onStatus;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(Gap.sm, Gap.sm, Gap.md, Gap.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Checkbox(
              value: item.status == 'completed',
              onChanged: busy
                  ? null
                  : (value) =>
                        onStatus(value == true ? 'completed' : 'pending'),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: Gap.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      style: AppText.bodyStrong.copyWith(
                        color: item.isClosed ? c.pencil : c.ink,
                        decoration: item.status == 'completed'
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${item.estimatedMinutes == null ? '未估时' : '约 ${item.estimatedMinutes} 分钟'}'
                      '${item.actualSeconds > 0 ? ' · 已专注 ${(item.actualSeconds / 60).round()} 分钟' : ''}'
                      '${item.status == 'dismissed' ? ' · 已忽略' : ''}',
                      style: AppText.caption.copyWith(color: c.pencil),
                    ),
                    Row(
                      children: <Widget>[
                        TextButton(onPressed: onEdit, child: const Text('编辑')),
                        if (item.status != 'dismissed')
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => onStatus('dismissed'),
                            child: const Text('忽略'),
                          ),
                        TextButton(
                          onPressed: () {
                            final query = <String, String>{
                              'task': item.title,
                              'ddl': item.ddlId,
                              'subtask': item.id,
                            };
                            context.push(
                              Uri(
                                path: '/focus',
                                queryParameters: query,
                              ).toString(),
                            );
                          },
                          child: const Text('专注'),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '删除子任务',
                          onPressed: onDelete,
                          icon: LineIcon(
                            AppIcons.trash,
                            size: 16,
                            color: c.pencil,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 新增或编辑子任务的标题与预计耗时。
class _SubtaskEditor extends ConsumerStatefulWidget {
  const _SubtaskEditor({required this.ddlId, this.existing});

  final String ddlId;
  final SubtaskRecord? existing;

  @override
  ConsumerState<_SubtaskEditor> createState() => _SubtaskEditorState();
}

class _SubtaskEditorState extends ConsumerState<_SubtaskEditor> {
  late final TextEditingController _title;
  late final TextEditingController _minutes;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.existing?.title ?? '');
    _minutes = TextEditingController(
      text: widget.existing?.estimatedMinutes?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _minutes.dispose();
    super.dispose();
  }

  /// 校验并保存；预计耗时可留空，填写时必须为 1～600 分钟。
  Future<void> _save() async {
    final title = _title.text.trim();
    final minutes = int.tryParse(_minutes.text.trim());
    if (title.isEmpty) {
      setState(() => _error = '请填写子任务内容');
      return;
    }
    if (_minutes.text.trim().isNotEmpty &&
        (minutes == null || minutes < 1 || minutes > 600)) {
      setState(() => _error = '预计耗时需为 1～600 分钟');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repository = ref.read(studyRecordRepositoryProvider);
      if (widget.existing == null) {
        await repository.createSubtask(
          widget.ddlId,
          title: title,
          estimatedMinutes: minutes,
        );
      } else {
        await repository.updateSubtask(
          widget.existing!.id,
          title: title,
          estimatedMinutes: minutes,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: Gap.page,
        right: Gap.page,
        top: Gap.xl,
        bottom: MediaQuery.viewInsetsOf(context).bottom + Gap.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            widget.existing == null ? '新增子任务' : '编辑子任务',
            style: AppText.headline,
          ),
          const SizedBox(height: Gap.lg),
          TextField(
            controller: _title,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(labelText: '具体要做什么'),
          ),
          const SizedBox(height: Gap.md),
          TextField(
            controller: _minutes,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '预计分钟数（选填）',
              hintText: '例如 25',
            ),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: Gap.md),
            Text(
              _error!,
              style: AppText.caption.copyWith(
                color: XueweiColors.of(context).red,
              ),
            ),
          ],
          const SizedBox(height: Gap.xl),
          PrimaryButton(
            label: '保存',
            icon: AppIcons.check,
            loading: _saving,
            onTap: _save,
          ),
        ],
      ),
    );
  }
}
