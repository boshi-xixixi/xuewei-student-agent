/// 学习周报与下周/本周目标追踪：真实统计、明确确认、自定义完成和复盘。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../data/remote/weekly_review_repository.dart';
import '../../domain/weekly_review.dart';

/// 周报页；周起始日期始终为周一。
class WeeklyReviewPage extends ConsumerStatefulWidget {
  const WeeklyReviewPage({super.key, this.initialWeekStart});

  /// 可选的初始周一日期，主要用于测试或通知深链。
  final String? initialWeekStart;

  @override
  ConsumerState<WeeklyReviewPage> createState() => _WeeklyReviewPageState();
}

class _WeeklyReviewPageState extends ConsumerState<WeeklyReviewPage> {
  late DateTime _monday;
  WeeklyReport? _report;
  WeeklyGoals? _goals;
  List<WeeklyGoal> _draftGoals = <WeeklyGoal>[];
  final TextEditingController _reflectionController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _monday = _parseMonday(widget.initialWeekStart) ?? _currentMonday();
    Future<void>.microtask(_load);
  }

  @override
  void dispose() {
    _reflectionController.dispose();
    super.dispose();
  }

  /// 计算本机当前周的周一；后端按校园时区汇总。
  DateTime _currentMonday() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
  }

  /// 解析传入日期并归一化到周一；无效参数返回 null。
  DateTime? _parseMonday(String? value) {
    final parsed = DateTime.tryParse(value ?? '');
    if (parsed == null) return null;
    final day = DateTime(parsed.year, parsed.month, parsed.day);
    return day.subtract(Duration(days: day.weekday - 1));
  }

  /// 转为接口使用的 YYYY-MM-DD。
  String get _weekKey => _dateKey(_monday);

  /// 格式化日期，不依赖额外国际化包。
  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// 并行加载统计和目标；任一失败都不展示伪造的零值周报。
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repository = ref.read(weeklyReviewRepositoryProvider);
      final results = await Future.wait<Object>([
        repository.report(_weekKey),
        repository.goals(_weekKey),
      ]);
      if (!mounted) return;
      final goals = results[1] as WeeklyGoals;
      setState(() {
        _report = results[0] as WeeklyReport;
        _goals = goals;
        _draftGoals = [...goals.goals];
        _reflectionController.text = goals.reflection;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(error);
        _loading = false;
      });
    }
  }

  /// 切换前后一周并重新加载，未保存修改不跨周携带。
  Future<void> _changeWeek(int offset) async {
    if (_saving) return;
    setState(() => _monday = _monday.add(Duration(days: offset * 7)));
    await _load();
  }

  /// 保存目标；首次点击主按钮即明确确认，之后保存保留首次确认时间。
  Future<void> _save({required bool confirmed}) async {
    if (_saving) return;
    final wasConfirmed = _goals?.confirmed ?? false;
    setState(() => _saving = true);
    try {
      final saved = await ref
          .read(weeklyReviewRepositoryProvider)
          .saveGoals(
            _weekKey,
            goals: _draftGoals,
            confirmed: confirmed || (_goals?.confirmed ?? false),
            reflection: _reflectionController.text,
          );
      if (!mounted) return;
      setState(() {
        _goals = saved;
        _draftGoals = [...saved.goals];
        _reflectionController.text = saved.reflection;
      });
      _message(confirmed && !wasConfirmed ? '本周目标已确认' : '周报和目标已保存');
    } on Object catch (error) {
      if (mounted) _message(apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 显示保存结果或后端错误。
  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// 添加一个自定义目标；量化目标先提供三种真实指标模板。
  Future<void> _addGoal() async {
    if (_draftGoals.length >= 6) {
      _message('每周最多 6 项目标');
      return;
    }
    final selection = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('添加每周目标'),
        children: <Widget>[
          for (final option in const <({String value, String label})>[
            (value: 'ddl_completed', label: '完成待办'),
            (value: 'focus_minutes', label: '专注分钟'),
            (value: 'review_count', label: '复习次数'),
            (value: 'custom', label: '自定义目标'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, option.value),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(option.label),
              ),
            ),
        ],
      ),
    );
    if (selection == null || !mounted) return;
    if (selection == 'custom') {
      final title = await _askText(
        title: '自定义目标',
        hint: '例如：整理高数第三章错题',
      );
      if (title == null || title.isEmpty) return;
      setState(() {
        _draftGoals = [
          ..._draftGoals,
          WeeklyGoal.custom(
            id: 'custom-${DateTime.now().microsecondsSinceEpoch}',
            title: title,
          ),
        ];
      });
      return;
    }

    final defaultTarget = switch (selection) {
      'focus_minutes' => 100,
      'review_count' => 3,
      _ => 3,
    };
    final targetText = await _askText(
      title: '设置目标数量',
      hint: selection == 'focus_minutes' ? '专注分钟数，例如 100' : '目标次数，例如 3',
      number: true,
      initial: '$defaultTarget',
    );
    final target = int.tryParse(targetText ?? '');
    if (target == null || target < 1 || target > 10000) {
      if (targetText != null) _message('请输入 1～10000 的整数');
      return;
    }
    final type = selection;
    final title = switch (type) {
      'focus_minutes' => '本周专注 $target 分钟',
      'review_count' => '本周复习 $target 次',
      _ => '本周完成 $target 项待办',
    };
    setState(() {
      _draftGoals = [
        ..._draftGoals,
        WeeklyGoal(
          id: '$type-${DateTime.now().microsecondsSinceEpoch}',
          type: type,
          title: title,
          target: target,
          done: false,
          current: 0,
          completed: false,
          progress: 0,
        ),
      ];
    });
  }

  /// 通用单行输入对话框，用于目标标题或数量。
  Future<String?> _askText({
    required String title,
    required String hint,
    bool number = false,
    String initial = '',
  }) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => _WeeklyTextDialog(
        title: title,
        hint: hint,
        number: number,
        initial: initial,
      ),
    );
  }

  /// 更新自定义目标勾选；量化目标不允许手动改数。
  void _toggleCustom(WeeklyGoal goal, bool? value) {
    if (!goal.isCustom) return;
    setState(() {
      _draftGoals = [
        for (final item in _draftGoals)
          if (item.id == goal.id) item.copyWith(done: value ?? false) else item,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final isCurrentOrPast = !_monday.isAfter(_currentMonday());
    return DetailScaffold(
      title: '学习周报',
      subtitle: '${_dateKey(_monday)} 至 ${_dateKey(_monday.add(const Duration(days: 6)))}',
      actions: <Widget>[
        IconButton(
          tooltip: '上一周',
          onPressed: _loading || _saving ? null : () => _changeWeek(-1),
          icon: LineIcon(AppIcons.chevronLeft, color: c.ink),
        ),
        IconButton(
          tooltip: '下一周',
          onPressed: _loading || _saving || !isCurrentOrPast
              ? null
              : () => _changeWeek(1),
          icon: LineIcon(AppIcons.arrowRight, color: c.ink),
        ),
      ],
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: _buildBody(c),
      ),
      footer: _loading || _error != null || !isCurrentOrPast
          ? null
          : Row(
              children: <Widget>[
                Expanded(
                  child: SecondaryButton(
                    label: '保存',
                    loading: _saving,
                    onTap: () => _save(confirmed: false),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  flex: 2,
                  child: PrimaryButton(
                    label: _goals?.confirmed == true ? '保存本周进度' : '确认本周目标',
                    loading: _saving,
                    onTap: () => _save(confirmed: true),
                  ),
                ),
              ],
            ),
    );
  }

  /// 构建加载、错误或周报正文。
  Widget _buildBody(XueweiColors c) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(top: Gap.xxxl),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final error = _error;
    if (error != null) {
      return AppCard(
        child: Column(
          children: <Widget>[
            Text('周报暂时无法加载', style: AppText.bodyStrong),
            const SizedBox(height: Gap.sm),
            Text(error, style: AppText.caption, textAlign: TextAlign.center),
            const SizedBox(height: Gap.md),
            SecondaryButton(label: '重新加载', onTap: _load),
          ],
        ),
      );
    }
    final report = _report;
    if (report == null) return const SizedBox.shrink();
    final goals = _goals;
    final completed = _draftGoals.where((goal) {
      return goal.isCustom ? goal.done : goal.current >= goal.target;
    }).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppCard(
          color: c.blueWash.withValues(alpha: 0.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('本周复盘', style: AppText.bodyStrong),
              const SizedBox(height: Gap.sm),
              Text(
                report.summary,
                style: AppText.bodySm.copyWith(height: 1.6),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.md),
        Row(
          children: <Widget>[
            Expanded(child: _StatCard(label: '完成待办', value: '${report.completedDdls}', unit: '项')),
            const SizedBox(width: Gap.sm),
            Expanded(child: _StatCard(label: '专注', value: '${report.focusMinutes}', unit: '分钟')),
            const SizedBox(width: Gap.sm),
            Expanded(child: _StatCard(label: '复习', value: '${report.reviewCount}', unit: '次')),
          ],
        ),
        const SizedBox(height: Gap.sm),
        Row(
          children: <Widget>[
            Expanded(child: _StatCard(label: '新增错题', value: '${report.wrongAdded}', unit: '道')),
            const SizedBox(width: Gap.sm),
            Expanded(
              child: _StatCard(
                label: '复习正确率',
                value: report.reviewAccuracy == null
                    ? '—'
                    : '${(report.reviewAccuracy! * 100).round()}',
                unit: report.reviewAccuracy == null ? '' : '%',
              ),
            ),
            const SizedBox(width: Gap.sm),
            Expanded(child: _StatCard(label: '延期', value: '${report.postponedDdls}', unit: '项')),
          ],
        ),
        const SizedBox(height: Gap.xl),
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('本周目标', style: AppText.bodyStrong),
                  const SizedBox(height: 2),
                  Text(
                    goals?.confirmed == true
                        ? '已确认 · $completed/${_draftGoals.length} 项完成'
                        : '确认后仍可更新自定义完成状态',
                    style: AppText.caption.copyWith(color: c.pencil),
                  ),
                ],
              ),
            ),
            GhostButton(label: '添加目标', icon: AppIcons.plus, onTap: _addGoal),
          ],
        ),
        const SizedBox(height: Gap.sm),
        if (_draftGoals.isEmpty)
          AppCard(
            child: Text(
              '还没有设置目标。可以从完成待办、专注、复习或自定义一件小事开始。',
              style: AppText.caption.copyWith(color: c.pencil, height: 1.6),
            ),
          )
        else
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.xs),
            child: Column(
              children: <Widget>[
                for (var index = 0; index < _draftGoals.length; index += 1) ...[
                  if (index > 0) Divider(color: c.hairline, height: 1),
                  _GoalTile(
                    goal: _draftGoals[index],
                    onChanged: (value) => _toggleCustom(_draftGoals[index], value),
                    onDelete: () => setState(() {
                      _draftGoals = [..._draftGoals]..removeAt(index);
                    }),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: Gap.xl),
        Text('我的周复盘', style: AppText.bodyStrong),
        const SizedBox(height: Gap.sm),
        TextField(
          controller: _reflectionController,
          maxLength: 500,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: '下周想调整什么？只写给自己看。',
          ),
        ),
        const SizedBox(height: Gap.md),
        Text(
          '量化目标按本周真实记录计算，不能手动改数；自定义目标由你勾选。'
          '周报不做同学排名，也不把未记录的学习时间算入统计。',
          style: AppText.caption.copyWith(color: c.pencil, height: 1.6),
        ),
      ],
    );
  }
}

/// 周报目标的单行输入对话框，由自身 State 管理并释放控制器。
class _WeeklyTextDialog extends StatefulWidget {
  const _WeeklyTextDialog({
    required this.title,
    required this.hint,
    required this.number,
    required this.initial,
  });

  final String title;
  final String hint;
  final bool number;
  final String initial;

  @override
  State<_WeeklyTextDialog> createState() => _WeeklyTextDialogState();
}

class _WeeklyTextDialogState extends State<_WeeklyTextDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 返回去除首尾空白的输入。
  void _submit() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.number ? 5 : 80,
        keyboardType: widget.number ? TextInputType.number : TextInputType.text,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(hintText: widget.hint),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}

/// 单个真实指标或自定义指标。
class _GoalTile extends StatelessWidget {
  const _GoalTile({
    required this.goal,
    required this.onChanged,
    required this.onDelete,
  });

  final WeeklyGoal goal;
  final ValueChanged<bool?> onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final completed = goal.isCustom ? goal.done : goal.current >= goal.target;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.sm),
      child: Row(
        children: <Widget>[
          if (goal.isCustom)
            Checkbox(value: goal.done, onChanged: onChanged)
          else
            SizedBox(
              width: 32,
              height: 32,
              child: Center(
                child: LineIcon(
                  completed ? AppIcons.circleCheck : AppIcons.target,
                  size: 20,
                  color: completed ? c.green : c.blue,
                ),
              ),
            ),
          const SizedBox(width: Gap.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  goal.title,
                  style: AppText.bodySm.copyWith(
                    decoration: completed ? TextDecoration.lineThrough : null,
                    color: completed ? c.pencil : c.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  goal.isCustom
                      ? (goal.done ? '已完成' : '由我手动标记')
                      : '真实进度 ${goal.current}/${goal.target}',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
                if (!goal.isCustom) ...<Widget>[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: Radii.pillBr,
                    child: LinearProgressIndicator(
                      value: goal.progress.clamp(0, 1),
                      minHeight: 5,
                      backgroundColor: c.paperSunken,
                      color: completed ? c.green : c.blue,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: '删除这项目标',
            onPressed: onDelete,
            icon: LineIcon(AppIcons.x, size: 17, color: c.pencil),
          ),
        ],
      ),
    );
  }
}

/// 周报顶部的小指标卡。
class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, required this.unit});

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: Gap.md, vertical: Gap.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: AppText.caption.copyWith(color: c.pencil)),
          const SizedBox(height: Gap.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: AppText.title.copyWith(color: c.ink)),
                ),
              ),
              if (unit.isNotEmpty) ...<Widget>[
                const SizedBox(width: 2),
                Text(unit, style: AppText.caption.copyWith(color: c.pencil)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
