/// 考试安排列表与手动录入。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// 考试页；[courseId] 不为空时只显示该课程。
class ExamsPage extends ConsumerWidget {
  const ExamsPage({super.key, this.courseId});

  final String? courseId;

  /// 打开新建考试表单，成功后刷新列表。
  Future<void> _createExam(BuildContext context, WidgetRef ref) async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExamEditorSheet(preselectedCourseId: courseId),
    );
    if (created == true) ref.invalidate(examsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncExams = ref.watch(examsProvider);
    final all = asyncExams.value ?? const <ExamRecord>[];
    final exams = courseId == null
        ? all
        : all.where((exam) => exam.courseId == courseId).toList();

    return DetailScaffold(
      title: courseId == null ? '考试安排' : '课程考试',
      subtitle: '考试时间、地点和座位集中管理，不与普通待办混在一起',
      actions: <Widget>[
        IconButton(
          tooltip: '添加考试',
          onPressed: () => _createExam(context, ref),
          icon: const LineIcon(AppIcons.plus),
        ),
      ],
      onRefresh: () async {
        ref.invalidate(examsProvider);
        await ref.read(examsProvider.future);
      },
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            PrimaryButton(
              label: '添加考试',
              icon: AppIcons.plus,
              onTap: () => _createExam(context, ref),
            ),
            const SizedBox(height: Gap.xl),
            if (asyncExams.hasError && exams.isEmpty)
              EmptyState(
                icon: AppIcons.circleAlert,
                title: '考试安排加载失败',
                description: apiErrorMessage(asyncExams.error!),
                actionLabel: '重试',
                onAction: () => ref.invalidate(examsProvider),
              )
            else if (exams.isEmpty && !asyncExams.isLoading)
              EmptyState(
                icon: AppIcons.graduation,
                title: '暂无考试安排',
                description: '手动录入考试时间、地点和座位，近期考试会在这里按时间排列。',
                actionLabel: '添加考试',
                onAction: () => _createExam(context, ref),
              )
            else
              for (final exam in exams)
                _ExamCard(
                  exam: exam,
                  onStatusChanged: (status) async {
                    await ref
                        .read(studyRecordRepositoryProvider)
                        .updateExamStatus(exam.id, status);
                    ref.invalidate(examsProvider);
                  },
                  onDelete: () async {
                    await ref
                        .read(studyRecordRepositoryProvider)
                        .deleteExam(exam.id);
                    ref.invalidate(examsProvider);
                  },
                ),
          ],
        ),
      ),
    );
  }
}

/// 单场考试卡片与状态操作。
class _ExamCard extends StatelessWidget {
  const _ExamCard({
    required this.exam,
    required this.onStatusChanged,
    required this.onDelete,
  });

  final ExamRecord exam;
  final ValueChanged<String> onStatusChanged;
  final VoidCallback onDelete;

  /// 格式化考试日期与时间。
  String _dateTime() {
    final local = exam.startAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}年${local.month}月${local.day}日 '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final cancelled = exam.status == 'cancelled';
    final completed = exam.status == 'completed';
    final days = exam.startAt.toLocal().difference(DateTime.now()).inDays;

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
                    exam.title,
                    style: AppText.bodyStrong.copyWith(
                      color: cancelled ? c.pencil : c.ink,
                      decoration: cancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                AppTag(
                  cancelled
                      ? '已取消'
                      : completed
                      ? '已结束'
                      : days <= 0
                      ? '今天'
                      : '还有 $days 天',
                  tone: cancelled || completed
                      ? TagTone.neutral
                      : days <= 7
                      ? TagTone.amber
                      : TagTone.blue,
                ),
              ],
            ),
            const SizedBox(height: Gap.sm),
            Text(
              '${exam.courseName ?? '课程'} · ${_dateTime()}',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
            if (exam.location?.isNotEmpty == true ||
                exam.seat?.isNotEmpty == true) ...<Widget>[
              const SizedBox(height: Gap.xs),
              Text(
                <String>[
                  if (exam.location?.isNotEmpty == true) exam.location!,
                  if (exam.seat?.isNotEmpty == true) '座位 ${exam.seat}',
                ].join(' · '),
                style: AppText.bodySm.copyWith(color: c.inkSoft),
              ),
            ],
            if (exam.scopeText?.isNotEmpty == true) ...<Widget>[
              const SizedBox(height: Gap.sm),
              Text(
                '范围：${exam.scopeText}',
                style: AppText.caption.copyWith(color: c.pencil, height: 1.5),
              ),
            ],
            const SizedBox(height: Gap.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (!completed && !cancelled)
                  TextButton(
                    onPressed: () => onStatusChanged('completed'),
                    child: const Text('标记已结束'),
                  ),
                if (!cancelled)
                  TextButton(
                    onPressed: () => onStatusChanged('cancelled'),
                    child: const Text('取消考试'),
                  ),
                TextButton(
                  onPressed: onDelete,
                  child: Text('删除', style: TextStyle(color: c.red)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 新建考试表单。
class ExamEditorSheet extends ConsumerStatefulWidget {
  const ExamEditorSheet({super.key, this.preselectedCourseId});

  final String? preselectedCourseId;

  @override
  ConsumerState<ExamEditorSheet> createState() => _ExamEditorSheetState();
}

class _ExamEditorSheetState extends ConsumerState<ExamEditorSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _location = TextEditingController();
  final TextEditingController _seat = TextEditingController();
  final TextEditingController _scope = TextEditingController();
  String? _courseId;
  DateTime _startAt = DateTime.now().add(const Duration(days: 7, hours: 2));
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _courseId = widget.preselectedCourseId;
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _seat.dispose();
    _scope.dispose();
    super.dispose();
  }

  /// 选择本地日期和时间，提交时由仓库转换为 UTC。
  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _startAt,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startAt),
    );
    if (time == null) return;
    setState(() {
      _startAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  /// 校验并创建考试。
  Future<void> _submit() async {
    if (_courseId == null) {
      setState(() => _error = '请选择课程');
      return;
    }
    if (_title.text.trim().isEmpty) {
      setState(() => _error = '请填写考试名称');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(studyRecordRepositoryProvider)
          .createExam(
            courseId: _courseId!,
            title: _title.text.trim(),
            startAt: _startAt,
            location: _location.text,
            seat: _seat.text,
            scopeText: _scope.text,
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
            Text('添加考试', style: AppText.headline.copyWith(color: c.ink)),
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
            TextField(
              controller: _title,
              decoration: const InputDecoration(
                labelText: '考试名称',
                hintText: '例如 高等数学期末考试',
              ),
            ),
            const SizedBox(height: Gap.md),
            OutlinedButton.icon(
              onPressed: _pickDateTime,
              icon: const LineIcon(AppIcons.clock, size: 17),
              label: Text(
                '${_startAt.year}-${_startAt.month.toString().padLeft(2, '0')}-'
                '${_startAt.day.toString().padLeft(2, '0')} '
                '${_startAt.hour.toString().padLeft(2, '0')}:'
                '${_startAt.minute.toString().padLeft(2, '0')}',
              ),
            ),
            const SizedBox(height: Gap.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _location,
                    decoration: const InputDecoration(labelText: '地点'),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: TextField(
                    controller: _seat,
                    decoration: const InputDecoration(labelText: '座位'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            TextField(
              controller: _scope,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: '考试范围（选填）',
                hintText: '例如 第 1～4 章，重点看极限与导数',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: Gap.md),
              Text(_error!, style: AppText.caption.copyWith(color: c.red)),
            ],
            const SizedBox(height: Gap.xl),
            PrimaryButton(
              label: '保存考试',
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
