/// 手动绩点输入弹层与课程成绩录入表单。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../data/local/app_preferences.dart';
import '../../data/remote/api_client.dart';
import '../../domain/models.dart';

/// 手动填写 0～5 绩点；只保存到本机。
class ManualGpaSheet extends ConsumerStatefulWidget {
  const ManualGpaSheet({super.key});

  @override
  ConsumerState<ManualGpaSheet> createState() => _ManualGpaSheetState();
}

class _ManualGpaSheetState extends ConsumerState<ManualGpaSheet> {
  late final TextEditingController _controller;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final value = ref.read(gradePointProvider);
    _controller = TextEditingController(text: value?.toStringAsFixed(2) ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 校验并保存；空输入只在已有值时表示清除。
  Future<void> _save({bool clear = false}) async {
    if (clear) {
      await ref.read(gradePointProvider.notifier).set(null);
      if (mounted) Navigator.pop(context);
      return;
    }
    final value = double.tryParse(_controller.text.trim());
    if (value == null || value < 0 || value > 5) {
      setState(() => _error = '请输入 0～5 之间的绩点');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await ref.read(gradePointProvider.notifier).set(value);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final hasValue = ref.watch(gradePointProvider) != null;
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
          Text('手动填写绩点', style: AppText.headline.copyWith(color: c.ink)),
          const SizedBox(height: Gap.sm),
          Text(
            '默认按 5 分制。不同学校换算方式不同，这里不做自动换算。',
            style: AppText.caption.copyWith(color: c.pencil),
          ),
          const SizedBox(height: Gap.lg),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '当前绩点',
              hintText: '例如 4.2',
              suffixText: '/ 5.0',
              errorText: _error,
            ),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: Gap.xl),
          PrimaryButton(
            label: '保存',
            icon: AppIcons.check,
            loading: _saving,
            onTap: _save,
          ),
          if (hasValue)
            Center(
              child: GhostButton(
                label: '清除手填绩点',
                color: c.pencil,
                onTap: () => _save(clear: true),
              ),
            ),
        ],
      ),
    );
  }
}

/// 录入百分制成绩、学分和课程。
class GradeEditorSheet extends ConsumerStatefulWidget {
  const GradeEditorSheet({super.key, this.preselectedCourseId});

  final String? preselectedCourseId;

  @override
  ConsumerState<GradeEditorSheet> createState() => _GradeEditorSheetState();
}

class _GradeEditorSheetState extends ConsumerState<GradeEditorSheet> {
  final TextEditingController _score = TextEditingController();
  final TextEditingController _credits = TextEditingController();
  String? _courseId;
  String _gradeType = 'final';
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _courseId = widget.preselectedCourseId;
  }

  @override
  void dispose() {
    _score.dispose();
    _credits.dispose();
    super.dispose();
  }

  /// 校验并提交成绩；课程必须来自本人课程列表。
  Future<void> _submit() async {
    final score = double.tryParse(_score.text.trim());
    final credits = double.tryParse(_credits.text.trim());
    if (_courseId == null || _courseId!.isEmpty) {
      setState(() => _error = '请选择课程');
      return;
    }
    if (score == null || score < 0 || score > 100) {
      setState(() => _error = '成绩需为 0～100 分');
      return;
    }
    if (credits == null || credits < 0 || credits > 30) {
      setState(() => _error = '学分需为 0～30');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(studyRecordRepositoryProvider)
          .createGrade(
            courseId: _courseId!,
            score: score,
            credits: credits,
            gradeType: _gradeType,
          );
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final courses = ref.watch(coursesProvider).value ?? const <Course>[];
    final selectedExists = courses.any((course) => course.id == _courseId);

    return Padding(
      padding: EdgeInsets.only(
        left: Gap.page,
        right: Gap.page,
        top: Gap.xl,
        bottom: MediaQuery.viewInsetsOf(context).bottom + Gap.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('录入成绩', style: AppText.headline.copyWith(color: c.ink)),
            const SizedBox(height: Gap.lg),
            DropdownButtonFormField<String>(
              initialValue: selectedExists ? _courseId : null,
              decoration: const InputDecoration(labelText: '课程'),
              items: <DropdownMenuItem<String>>[
                for (final course in courses)
                  DropdownMenuItem(value: course.id, child: Text(course.name)),
              ],
              onChanged: (value) => setState(() => _courseId = value),
            ),
            const SizedBox(height: Gap.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _score,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: '分数',
                      hintText: '0～100',
                    ),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: TextField(
                    controller: _credits,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: '学分',
                      hintText: '例如 3',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            DropdownButtonFormField<String>(
              initialValue: _gradeType,
              decoration: const InputDecoration(labelText: '成绩类型'),
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem(value: 'final', child: Text('期末')),
                DropdownMenuItem(value: 'midterm', child: Text('期中')),
                DropdownMenuItem(value: 'retake', child: Text('重修')),
                DropdownMenuItem(value: 'makeup', child: Text('补考')),
                DropdownMenuItem(value: 'quiz', child: Text('测验')),
                DropdownMenuItem(value: 'other', child: Text('其他')),
              ],
              onChanged: (value) =>
                  setState(() => _gradeType = value ?? 'final'),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: Gap.md),
              Text(_error!, style: AppText.caption.copyWith(color: c.red)),
            ],
            const SizedBox(height: Gap.xl),
            PrimaryButton(
              label: '保存成绩',
              icon: AppIcons.check,
              loading: _saving,
              onTap: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
