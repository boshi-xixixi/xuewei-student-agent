/// 学委 · 通知详情（五节核对）
///
/// 克制点：
/// - 不自动改日程，必须人工确认一次
/// - 原文没写就标「未提及」，不补年份、不猜格式
/// - 只做五节，不做过度承诺
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/remote/api_client.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../domain/models.dart';

/// 通知详情
class NoticeDetailPage extends ConsumerStatefulWidget {
  const NoticeDetailPage({super.key, required this.id});

  final String id;

  @override
  ConsumerState<NoticeDetailPage> createState() => _NoticeDetailPageState();
}

class _NoticeDetailPageState extends ConsumerState<NoticeDetailPage> {
  /// 本地勾选状态。key 为字段类型。
  final Map<String, bool> _selected = <String, bool>{};

  /// 手动纠正后的字段值（尚未确认前只保存在页面内）
  final Map<String, String> _overrides = <String, String>{};
  final Map<String, DateTime> _dueOverrides = <String, DateTime>{};
  bool _hydrated = false;
  bool _submitting = false;

  /// 候选事项的稳定 key；后端使用 item id，Mock 退化为字段类型+序号。
  String _fieldKey(NoticeField field, int index) =>
      '${field.kind.name}_${field.itemId ?? index}';

  @override
  Widget build(BuildContext context) {
    final notices = ref.watch(noticesProvider);

    return notices.when(
      data: (list) {
        final notice = list.where((n) => n.id == widget.id).firstOrNull;
        if (notice == null) {
          return const DetailScaffold(
            title: '通知',
            body: EmptyState(
              icon: AppIcons.circleAlert,
              title: '通知不存在',
              description: '通知可能已被删除。',
            ),
          );
        }

        if (!_hydrated) {
          for (var i = 0; i < notice.fields.length; i++) {
            final f = notice.fields[i];
            _selected[_fieldKey(f, i)] = f.selected;
          }
          _hydrated = true;
        }

        final locked = notice.isConfirmed;

        return DetailScaffold(
          title: '确认通知',
          subtitle: notice.source,
          // 确认操作始终可达，不必先滚过五节长表单。
          footer: locked
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PrimaryButton(
                      label: '加入待办',
                      icon: AppIcons.check,
                      loading: _submitting,
                      onTap: () => _confirm(notice),
                    ),
                    const SizedBox(height: Gap.xs),
                    GhostButton(
                      label: '补充信息',
                      icon: AppIcons.plus,
                      color: XueweiColors.of(context).pencil,
                      onTap: () => _showManualSheet(notice),
                    ),
                  ],
                ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _RawTextCard(rawText: notice.rawText),
              const SizedBox(height: Gap.xl),
              SectionHeader(
                title: '识别结果',
                padding: const EdgeInsets.fromLTRB(
                  Gap.page,
                  0,
                  Gap.page,
                  Gap.md,
                ),
                actionLabel: locked ? null : '全选',
                onAction: locked
                    ? null
                    : () => setState(() {
                        for (var i = 0; i < notice.fields.length; i++) {
                          final f = notice.fields[i];
                          if (!f.isMissing) {
                            _selected[_fieldKey(f, i)] = true;
                          }
                        }
                      }),
              ),
              for (var i = 0; i < notice.fields.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gap.md),
                  child: FadeUpIn(
                    index: i,
                    child: _FieldRow(
                      field: notice.fields[i].copyWith(
                        value: _overrides[_fieldKey(notice.fields[i], i)],
                        dueAt: _dueOverrides[_fieldKey(notice.fields[i], i)],
                      ),
                      selected:
                          _selected[_fieldKey(notice.fields[i], i)] ?? false,
                      locked: locked,
                      onToggle: () => setState(() {
                        final key = _fieldKey(notice.fields[i], i);
                        _selected[key] = !(_selected[key] ?? false);
                      }),
                    ),
                  ),
                ),
              const SizedBox(height: Gap.lg),
              if (locked) _ConfirmedBanner(confirmedAt: notice.confirmedAt!),
            ],
          ),
        );
      },
      loading: () => const DetailScaffold(
        title: '加载中',
        body: Padding(
          padding: EdgeInsets.symmetric(horizontal: Gap.page),
          child: Skeleton(
            child: SkeletonBox(height: 320, radius: Radii.cardBr),
          ),
        ),
      ),
      error: (e, _) => DetailScaffold(
        title: '加载失败',
        body: EmptyState(
          icon: AppIcons.circleAlert,
          title: '加载失败',
          description: apiErrorMessage(e),
          actionLabel: '重试',
          onAction: () => ref.invalidate(noticesProvider),
        ),
      ),
    );
  }

  Future<void> _confirm(Notice notice) async {
    setState(() => _submitting = true);
    try {
      final fields = <NoticeField>[];
      for (var i = 0; i < notice.fields.length; i++) {
        final f = notice.fields[i];
        final key = _fieldKey(f, i);
        fields.add(
          f.copyWith(
            selected: _selected[key] ?? false,
            value: _overrides[key],
            dueAt: _dueOverrides[key],
          ),
        );
      }
      final confirmed = await ref
          .read(noticeRepositoryProvider)
          .confirm(notice.id, fields);
      ref
        ..invalidate(noticesProvider)
        ..invalidate(pendingNoticesProvider)
        ..invalidate(pendingNoticeCountProvider)
        ..invalidate(todayDdlsProvider)
        ..invalidate(ddlListProvider);
      if (!mounted) return;
      // 后端允许先创建无精确日期的 DDL，因此只要确认了事项就算已写入。
      final hasTodo = fields.any(
        (f) => f.kind == NoticeFieldKind.action && f.selected && !f.isMissing,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(hasTodo ? '已加入待办' : '通知已保存，暂未生成待办')),
      );
      // 确认后返回列表，避免停留在已锁定的详情页重复操作。
      if (confirmed.isConfirmed && mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showManualSheet(Notice notice) {
    final deadline = notice.fields
        .where((f) => f.kind == NoticeFieldKind.deadline)
        .firstOrNull;
    final action = notice.fields
        .where((f) => f.kind == NoticeFieldKind.action)
        .firstOrNull;

    final actionIndex = notice.fields.indexOf(action ?? notice.fields.first);
    final deadlineIndex = notice.fields.indexOf(
      deadline ?? notice.fields.first,
    );
    final actionKey = _fieldKey(action ?? notice.fields.first, actionIndex);
    final deadlineKey = _fieldKey(
      deadline ?? notice.fields.first,
      deadlineIndex,
    );
    final hasServerItems = notice.fields.any((f) => f.itemId != null);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: XueweiColors.of(context).paperElevated,
      showDragHandle: true,
      builder: (ctx) => _ManualFillSheet(
        initialDeadline: _overrides[deadlineKey] ?? deadline?.value,
        initialAction: _overrides[actionKey] ?? action?.value,
        initialDueAt: _dueOverrides[actionKey] ?? deadline?.dueAt,
        onSave: (deadlineText, actionText, dueAt) async {
          if (actionText.trim().isEmpty) return;
          Navigator.of(ctx).pop();

          // AI 没给出候选 item 时，原通知无法直接 PATCH，改走 manual 接口。
          if (!hasServerItems) {
            try {
              final created = await ref
                  .read(noticeRepositoryProvider)
                  .createManual(
                    rawText: notice.rawText,
                    title: actionText.trim(),
                    evidence: notice.rawText,
                    dueAt: dueAt,
                    dueText: deadlineText.trim().isEmpty
                        ? null
                        : deadlineText.trim(),
                  );
              ref
                ..invalidate(noticesProvider)
                ..invalidate(pendingNoticesProvider)
                ..invalidate(pendingNoticeCountProvider);
              if (!mounted) return;
              _hydrated = false;
              context.pushReplacement('/notice/${created.id}');
              return;
            } on Object catch (error) {
              if (!mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
              return;
            }
          }

          setState(() {
            if (deadlineText.trim().isNotEmpty) {
              _overrides[deadlineKey] = deadlineText.trim();
              _selected[deadlineKey] = true;
            }
            if (actionText.trim().isNotEmpty) {
              _overrides[actionKey] = actionText.trim();
              _selected[actionKey] = true;
            }
            if (dueAt != null) _dueOverrides[actionKey] = dueAt;
          });
        },
      ),
    );
  }
}

/// 原文卡
class _RawTextCard extends StatelessWidget {
  const _RawTextCard({required this.rawText});

  final String rawText;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: AppCard(
        elevated: false,
        color: c.paperSunken,
        padding: const EdgeInsets.all(Gap.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                LineIcon(AppIcons.quote, size: IconSize.sm, color: c.pencil),
                const SizedBox(width: Gap.xs),
                Text('原文', style: AppText.label.copyWith(color: c.pencil)),
              ],
            ),
            const SizedBox(height: Gap.sm),
            Text(
              rawText,
              style: AppText.bodySm.copyWith(color: c.inkSoft, height: 1.65),
            ),
          ],
        ),
      ),
    );
  }
}

/// 字段行：勾选框 + 字段名 + 值 + 原文依据
class _FieldRow extends StatelessWidget {
  const _FieldRow({
    required this.field,
    required this.selected,
    required this.locked,
    required this.onToggle,
  });

  final NoticeField field;
  final bool selected;
  final bool locked;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final isEvidence = field.kind == NoticeFieldKind.evidence;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: AppCard(
        padding: const EdgeInsets.all(Gap.lg),
        borderColor: selected && !locked
            ? c.blue.withValues(alpha: 0.35)
            : null,
        onTap: locked || field.isMissing ? null : onToggle,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (!isEvidence) ...<Widget>[
              _Check(checked: selected, disabled: locked || field.isMissing),
              const SizedBox(width: Gap.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        field.kind.label,
                        style: AppText.caption.copyWith(color: c.pencil),
                      ),
                      const Spacer(),
                      if (field.isMissing)
                        const AppTag('未提及')
                      else if (field.quote != null)
                        const AppTag('原文依据', tone: TagTone.blue),
                    ],
                  ),
                  const SizedBox(height: Gap.xs),
                  if (isEvidence)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(Gap.md),
                      decoration: BoxDecoration(
                        color: c.paperSunken,
                        borderRadius: Radii.controlBr,
                        border: Border(
                          left: BorderSide(color: c.amber, width: 3),
                        ),
                      ),
                      child: Text(
                        field.value ?? '未提及',
                        style: AppText.bodySm.copyWith(
                          color: c.inkSoft,
                          height: 1.6,
                        ),
                      ),
                    )
                  else
                    Text(
                      field.value ?? '未提及',
                      style: AppText.bodyStrong.copyWith(
                        color: field.isMissing ? c.pencilFaint : c.ink,
                        fontWeight: field.isMissing
                            ? FontWeight.w400
                            : FontWeight.w600,
                      ),
                    ),
                  if (field.quote != null && !isEvidence) ...<Widget>[
                    const SizedBox(height: Gap.sm),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(
                          width: 2,
                          height: 16,
                          margin: const EdgeInsets.only(top: 3, right: Gap.sm),
                          color: c.amber,
                        ),
                        Expanded(
                          child: Text(
                            field.quote!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: c.pencil,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 勾选框
class _Check extends StatelessWidget {
  const _Check({required this.checked, this.disabled = false});

  final bool checked;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final active = checked && !disabled;

    return AnimatedContainer(
      duration: Motion.fast,
      curve: Curves2.inOut,
      width: 22,
      height: 22,
      margin: const EdgeInsets.only(top: 2),
      decoration: BoxDecoration(
        color: active ? c.blue : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: active ? c.blue : c.pencilFaint, width: 1.6),
      ),
      child: AnimatedScale(
        duration: Motion.base,
        curve: Curves.easeOutBack,
        scale: active ? 1 : 0,
        child: LineIcon(
          AppIcons.check,
          size: 14,
          color: c.onBlue,
          strokeWidth: 2.6,
        ),
      ),
    );
  }
}

/// 已确认横幅
class _ConfirmedBanner extends StatelessWidget {
  const _ConfirmedBanner({required this.confirmedAt});

  final DateTime confirmedAt;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: Container(
        padding: const EdgeInsets.all(Gap.lg),
        decoration: BoxDecoration(
          color: c.greenWash,
          borderRadius: Radii.cardBr,
        ),
        child: Row(
          children: <Widget>[
            LineIcon(AppIcons.circleCheck, color: c.green, size: IconSize.md),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Text(
                '已确认，可随时回来查看原文。',
                style: AppText.bodySm.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 手动填写弹层：补充截止时间与要做的事，保存后回到五节核对
class _ManualFillSheet extends StatefulWidget {
  const _ManualFillSheet({
    required this.initialDeadline,
    required this.initialAction,
    required this.initialDueAt,
    required this.onSave,
  });

  final String? initialDeadline;
  final String? initialAction;
  final DateTime? initialDueAt;
  final void Function(String deadline, String action, DateTime? dueAt) onSave;

  @override
  State<_ManualFillSheet> createState() => _ManualFillSheetState();
}

class _ManualFillSheetState extends State<_ManualFillSheet> {
  late final TextEditingController _deadlineController;
  late final TextEditingController _actionController;
  DateTime? _dueAt;

  @override
  void initState() {
    super.initState();
    _deadlineController = TextEditingController(text: widget.initialDeadline);
    _actionController = TextEditingController(text: widget.initialAction);
    _dueAt = widget.initialDueAt;
  }

  /// 选择精确日期和时间；后端要求带时区的 ISO 时间，不能只提交“明天晚上”。
  Future<void> _pickDueAt() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _dueAt ?? now.add(const Duration(days: 1)),
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
      helpText: '选择截止日期',
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        _dueAt ?? DateTime(now.year, now.month, now.day, 23, 59),
      ),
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
      _deadlineController.text =
          '${_dueAt!.year}-${_two(_dueAt!.month)}-'
          '${_two(_dueAt!.day)} ${_two(_dueAt!.hour)}:${_two(_dueAt!.minute)}';
    });
  }

  /// 两位补零
  String _two(int value) => value.toString().padLeft(2, '0');

  @override
  void dispose() {
    _deadlineController.dispose();
    _actionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          Gap.xl,
          Gap.md,
          Gap.xl,
          Gap.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('补充信息', style: AppText.headline.copyWith(color: c.ink)),
            const SizedBox(height: Gap.xs),
            Text(
              '没识别到的内容可以手动补充。',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
            const SizedBox(height: Gap.lg),
            TextField(
              controller: _deadlineController,
              readOnly: true,
              onTap: _pickDueAt,
              decoration: const InputDecoration(
                labelText: '截止时间',
                hintText: '选个具体日期和时间',
                suffixIcon: LineIcon(AppIcons.clock, size: 18),
              ),
            ),
            const SizedBox(height: Gap.md),
            TextField(
              controller: _actionController,
              decoration: const InputDecoration(
                labelText: '要做什么',
                hintText: '比如：交第 8 章习题',
              ),
            ),
            const SizedBox(height: Gap.lg),
            PrimaryButton(
              label: '保存并继续',
              icon: AppIcons.check,
              onTap: () => widget.onSave(
                _deadlineController.text,
                _actionController.text,
                _dueAt,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
