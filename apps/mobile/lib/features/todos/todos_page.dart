/// 学委 · 全部待办
///
/// 展示所有来源（手动、通知、纪要）的待办，支持点击卡片完成/恢复。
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
import '../../core/widgets/gestures.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../domain/models.dart';
import '../assistant/next_action_controller.dart';

/// 全部待办页
class TodosPage extends ConsumerWidget {
  const TodosPage({super.key, this.highlightDdlId});

  /// 从问答来源进入时需要定位的待办 ID。
  final String? highlightDdlId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ddls = ref.watch(ddlListProvider);

    final now = ref.watch(clockProvider);

    return PageScaffold(
      title: '待办',
      kicker: '点圆圈完成，点卡片编辑',
      onRefresh: () async {
        ref.invalidate(ddlListProvider);
        await ref.read(ddlListProvider.future);
      },
      trailing: CircleIconButton(
        icon: AppIcons.plus,
        size: 42,
        iconSize: IconSize.md,
        border: XueweiColors.of(context).hairlineStrong,
        semanticLabel: '新建待办',
        onTap: () => _showAddTodo(context, now),
      ),
      body: AsyncView<List<Ddl>>(
        value: ddls,
        onRetry: () => ref.invalidate(ddlListProvider),
        builder: (items) {
          final pending = items
              .where((d) => d.status == DdlStatus.pending)
              .toList();
          final done = items.where((d) => d.status == DdlStatus.done).toList();

          if (pending.isEmpty && done.isEmpty) {
            return EmptyState(
              icon: AppIcons.circleCheck,
              title: '暂无待办',
              description: '作业和通知里的截止时间会出现在这里。',
              actionLabel: '添加待办',
              onAction: () => _showAddTodo(context, now),
            );
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (pending.isNotEmpty) ...<Widget>[
                  SectionHeader(
                    title: '待完成',
                    count: pending.length,
                    padding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: Gap.md),
                  for (var i = 0; i < pending.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.md),
                      child: FadeUpIn(
                        index: i,
                        child: _TodoTile(
                          key: ValueKey<String>('todo-${pending[i].id}'),
                          ddl: pending[i],
                          highlighted: pending[i].id == highlightDdlId,
                        ),
                      ),
                    ),
                ],
                if (done.isNotEmpty) ...<Widget>[
                  const SizedBox(height: Gap.xl),
                  SectionHeader(
                    title: '已完成',
                    count: done.length,
                    padding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: Gap.md),
                  for (var i = 0; i < done.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.md),
                      child: FadeUpIn(
                        index: i,
                        child: _TodoTile(
                          key: ValueKey<String>('done-${done[i].id}'),
                          ddl: done[i],
                          highlighted: done[i].id == highlightDdlId,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 打开新建待办弹层。
void _showAddTodo(BuildContext context, DateTime now) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: XueweiColors.of(context).paperElevated,
    showDragHandle: true,
    builder: (_) => _DdlEditorSheet(now: now),
  );
}

/// 新增或编辑待办表单
class _DdlEditorSheet extends ConsumerStatefulWidget {
  const _DdlEditorSheet({required this.now, this.ddl});

  final DateTime now;
  final Ddl? ddl;

  @override
  ConsumerState<_DdlEditorSheet> createState() => _DdlEditorSheetState();
}

class _DdlEditorSheetState extends ConsumerState<_DdlEditorSheet> {
  late final TextEditingController _titleController;
  late DateTime _dueAt;
  String? _courseId;
  DdlPriority _priority = DdlPriority.soft;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.ddl;
    _titleController = TextEditingController(text: existing?.title ?? '');
    _courseId = existing?.courseId;
    _priority = existing?.priority ?? DdlPriority.soft;
    // 新增时默认明天 23:59；编辑时保留原时间，无时间则使用明天。
    final tomorrow = widget.now.add(const Duration(days: 1));
    _dueAt =
        existing?.dueAt ??
        DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 23, 59);
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  /// 依次选择日期与时间；取消任一步都保留原值
  Future<void> _pickDueAt() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _dueAt,
      firstDate: DateTime(widget.now.year, widget.now.month, widget.now.day),
      lastDate: widget.now.add(const Duration(days: 365)),
      helpText: '选择截止日期',
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_dueAt),
      helpText: '选择截止时间',
    );
    if (!mounted || time == null) return;
    setState(() {
      _dueAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  /// 保存新增或编辑结果，并刷新今日页、全部待办
  Future<void> _save() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请输入待办内容')));
      return;
    }
    setState(() => _saving = true);
    try {
      final repo = ref.read(ddlRepositoryProvider);
      final existing = widget.ddl;
      if (existing == null) {
        await repo.add(
          Ddl(
            id: 'ddl_manual_${DateTime.now().microsecondsSinceEpoch}',
            title: title,
            dueAt: _dueAt,
            courseId: _courseId,
            priority: _priority,
          ),
        );
      } else {
        await repo.update(
          existing.id,
          title: title,
          dueAt: _dueAt,
          courseId: _courseId,
          priority: _priority,
        );
      }
      ref
        ..invalidate(ddlListProvider)
        ..invalidate(todayDdlsProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(existing == null ? '已添加' : '已保存')));
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败：${apiErrorMessage(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final courses =
        ref.watch(courseMapProvider).value?.values.toList() ?? const [];
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.ddl == null ? '新建待办' : '编辑待办',
              style: AppText.headline.copyWith(color: c.ink),
            ),
            const SizedBox(height: Gap.lg),
            TextField(
              controller: _titleController,
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '要做什么',
                hintText: '比如：写完高数第 8 章习题',
              ),
            ),
            const SizedBox(height: Gap.lg),
            Text('截止时间', style: AppText.caption.copyWith(color: c.pencil)),
            const SizedBox(height: Gap.xs),
            AppCard(
              elevated: false,
              color: c.paperSunken,
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.lg,
                vertical: Gap.md,
              ),
              onTap: _pickDueAt,
              child: Row(
                children: <Widget>[
                  LineIcon(AppIcons.clock, size: 18, color: c.blue),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Text(
                      '${_dueAt.year} 年 ${_dueAt.month} 月 ${_dueAt.day} 日 '
                      '${_dueAt.hour.toString().padLeft(2, '0')}:'
                      '${_dueAt.minute.toString().padLeft(2, '0')}',
                      style: AppText.bodyStrong.copyWith(color: c.ink),
                    ),
                  ),
                  LineIcon(AppIcons.chevronRight, size: 18, color: c.pencil),
                ],
              ),
            ),
            const SizedBox(height: Gap.md),
            Text('课程', style: AppText.caption.copyWith(color: c.pencil)),
            const SizedBox(height: Gap.xs),
            DropdownButtonFormField<String?>(
              initialValue: _courseId,
              decoration: const InputDecoration(hintText: '不选也行'),
              items: <DropdownMenuItem<String?>>[
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('不选课程'),
                ),
                for (final course in courses)
                  DropdownMenuItem<String?>(
                    value: course.id,
                    child: Text(course.name),
                  ),
              ],
              onChanged: (value) => setState(() => _courseId = value),
            ),
            const SizedBox(height: Gap.md),
            Text('优先级', style: AppText.caption.copyWith(color: c.pencil)),
            const SizedBox(height: Gap.xs),
            Row(
              children: <Widget>[
                Expanded(
                  child: ChoiceChip(
                    label: const Text('普通'),
                    selected: _priority == DdlPriority.soft,
                    onSelected: (_) =>
                        setState(() => _priority = DdlPriority.soft),
                  ),
                ),
                const SizedBox(width: Gap.sm),
                Expanded(
                  child: ChoiceChip(
                    label: const Text('重要'),
                    selected: _priority == DdlPriority.hard,
                    onSelected: (_) =>
                        setState(() => _priority = DdlPriority.hard),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.xl),
            PrimaryButton(
              label: _saving ? '保存中…' : '保存',
              icon: AppIcons.check,
              loading: _saving,
              onTap: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

/// 单条待办卡片
class _TodoTile extends ConsumerStatefulWidget {
  const _TodoTile({super.key, required this.ddl, this.highlighted = false});

  final Ddl ddl;

  /// 是否来自问答依据；用细蓝边提示刚才引用的是哪一条。
  final bool highlighted;

  @override
  ConsumerState<_TodoTile> createState() => _TodoTileState();
}

class _TodoTileState extends ConsumerState<_TodoTile> {
  bool _toggling = false;

  /// 本地暂存目标状态，让勾选先响应；请求成功后以服务端刷新结果为准。
  DdlStatus? _optimisticStatus;

  /// 当前展示状态：优先使用乐观更新，列表刷新后清除暂存值。
  DdlStatus get _status => _optimisticStatus ?? widget.ddl.status;

  @override
  void didUpdateWidget(covariant _TodoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ddl.status != widget.ddl.status) {
      _optimisticStatus = null;
    }
  }

  /// 切换完成状态，并同步今日页与全部待办。
  Future<void> _toggle() async {
    if (_toggling) return;
    final wasDone = _status == DdlStatus.done;
    final nextStatus = wasDone ? DdlStatus.pending : DdlStatus.done;
    setState(() {
      _toggling = true;
      _optimisticStatus = nextStatus;
    });
    try {
      await ref
          .read(ddlRepositoryProvider)
          .toggleDone(widget.ddl.id, currentlyDone: wasDone);
      await reportDdlCompletionFromHome(
        ref,
        ddlId: widget.ddl.id,
        wasDone: wasDone,
      );
      if (!mounted) return;
      ref
        ..invalidate(ddlListProvider)
        ..invalidate(todayDdlsProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(nextStatus == DdlStatus.done ? '已完成' : '已恢复为待办'),
            duration: const Duration(milliseconds: 1100),
          ),
        );
    } on Object catch (error) {
      if (mounted) {
        setState(() => _optimisticStatus = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('操作失败：${apiErrorMessage(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  /// 删除前先问一句，避免左滑误删；通知来源的待办也只删除这一条。
  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除待办？'),
        content: Text(widget.ddl.title),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(ddlRepositoryProvider).delete(widget.ddl.id);
      ref
        ..invalidate(ddlListProvider)
        ..invalidate(todayDdlsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已删除')));
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('删除失败：${apiErrorMessage(error)}')),
        );
      }
    }
  }

  /// 打开编辑弹层；点卡片左侧圆圈仍然只切换完成状态。
  Future<void> _openEditor() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: XueweiColors.of(context).paperElevated,
      showDragHandle: true,
      builder: (_) =>
          _DdlEditorSheet(now: ref.read(clockProvider), ddl: widget.ddl),
    );
  }

  /// 延期到用户选择的新时间，保留后端 postponed_to 记录。
  Future<void> _postpone() async {
    final now = ref.read(clockProvider);
    final initial = widget.ddl.dueAt ?? now.add(const Duration(days: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: '延期到哪一天',
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: '新的截止时间',
    );
    if (!mounted || time == null) return;
    final dueAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    try {
      await ref.read(ddlRepositoryProvider).postpone(widget.ddl.id, dueAt);
      ref
        ..invalidate(ddlListProvider)
        ..invalidate(todayDdlsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已修改截止时间')));
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('延期失败：${apiErrorMessage(error)}')),
        );
      }
    }
  }

  /// 从当前待办进入专注页，任务标题会随专注记录保存到本机。
  void _openFocus() {
    final title = Uri.encodeComponent(widget.ddl.title);
    context.push('/focus?task=$title&ddl=${widget.ddl.id}');
  }

  /// 长按卡片显示编辑、专注与延期，避免和完成、删除手势冲突。
  void _showEditActions() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const LineIcon(AppIcons.edit),
              title: const Text('编辑待办'),
              onTap: () {
                Navigator.pop(ctx);
                _openEditor();
              },
            ),
            ListTile(
              leading: const LineIcon(AppIcons.listChecks),
              title: const Text('拆分子任务'),
              subtitle: const Text('手动拆分或确认 AI 候选步骤'),
              onTap: () {
                Navigator.pop(ctx);
                context.push('/todos/subtasks', extra: widget.ddl);
              },
            ),
            ListTile(
              leading: const LineIcon(AppIcons.timer),
              title: const Text('开始专注'),
              subtitle: const Text('关联这条待办，默认 25 分钟'),
              onTap: () {
                Navigator.pop(ctx);
                _openFocus();
              },
            ),
            ListTile(
              leading: const LineIcon(AppIcons.clock),
              title: const Text('修改截止时间'),
              onTap: () {
                Navigator.pop(ctx);
                _postpone();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final now = ref.watch(clockProvider);
    final courses = ref.watch(courseMapProvider).value ?? const {};
    final course = courses[widget.ddl.courseId];
    final done = _status == DdlStatus.done;
    final overdue = !done && widget.ddl.isOverdue(now);
    final urgent = !done && widget.ddl.isFinalHour(now);
    final accent = done ? c.pencilFaint : (overdue || urgent ? c.red : c.blue);

    return SwipeActionTile(
      primaryLabel: done ? '恢复' : '完成',
      primaryIcon: done ? AppIcons.refresh : AppIcons.check,
      primaryColor: done ? c.blue : c.green,
      onPrimary: _toggle,
      onDestructive: _confirmDelete,
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        borderColor: widget.highlighted ? c.blue.withValues(alpha: 0.55) : null,
        onTap: _openEditor,
        child: GestureDetector(
          onLongPress: _showEditActions,
          behavior: HitTestBehavior.translucent,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // 勾选圈独立响应完成操作；点卡片其他区域进入编辑，避免误触。
              Pressable(
                onTap: _toggle,
                borderRadius: Radii.pillBr,
                child: Semantics(
                  button: true,
                  checked: done,
                  label: done ? '恢复为待办' : '标记为已完成',
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        curve: Curves2.inOut,
                        decoration: BoxDecoration(
                          color: done ? c.green : Colors.transparent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: done ? c.green : c.hairlineStrong,
                            width: 1.6,
                          ),
                        ),
                        child: AnimatedScale(
                          duration: motionDisabled(context)
                              ? Duration.zero
                              : Motion.base,
                          curve: Curves.easeOutBack,
                          scale: done ? 1 : 0,
                          child: LineIcon(
                            AppIcons.check,
                            size: 14,
                            color: c.onBlue,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.ddl.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(
                        fontSize: 15,
                        color: done ? c.pencil : c.ink,
                        decoration: done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 5,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          done ? '已完成' : widget.ddl.remainingLabel(now),
                          style: AppText.caption.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (course != null)
                          Text(
                            '· ${course.shortName}',
                            style: AppText.caption.copyWith(color: c.pencil),
                          ),
                        Text(
                          '· ${widget.ddl.source.label}',
                          style: AppText.caption.copyWith(color: c.pencilFaint),
                        ),
                        if (widget.ddl.priority == DdlPriority.hard && !done)
                          Text(
                            '· 重要',
                            style: AppText.caption.copyWith(color: c.red),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!done) ...<Widget>[
                const SizedBox(width: Gap.xs),
                Pressable(
                  onTap: _openFocus,
                  borderRadius: Radii.pillBr,
                  child: Semantics(
                    button: true,
                    label: '专注完成这条待办',
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: Center(
                        child: LineIcon(
                          AppIcons.timer,
                          size: 18,
                          color: c.pencil,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
