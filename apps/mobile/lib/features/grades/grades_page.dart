/// 成绩与绩点页：支持手动绩点，也支持课程成绩记录和服务端汇总。
///
/// 手动绩点始终保留，避免学校暂未配置规则时阻塞学生；
/// 有成绩记录时优先展示服务端按 5 分制计算的结果，并明确统计口径。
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
import '../../data/local/app_preferences.dart';
import '../../data/remote/api_client.dart';
import '../../domain/study_records.dart';
import 'manual_gpa_sheet.dart';

/// 成绩与绩点页。
class GradesPage extends ConsumerWidget {
  const GradesPage({super.key, this.courseId});

  /// 从课程进入时只展示该课程，并作为录入成绩的默认课程。
  final String? courseId;

  /// 打开手动绩点编辑弹层。
  Future<void> _editManualGpa(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const ManualGpaSheet(),
    );
  }

  /// 打开成绩录入表单。
  Future<void> _addGrade(BuildContext context, WidgetRef ref) async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => GradeEditorSheet(preselectedCourseId: courseId),
    );
    if (created == true) {
      ref.invalidate(gradesProvider);
      ref.invalidate(gradeSummaryProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final manualGpa = ref.watch(gradePointProvider);
    final gradesAsync = ref.watch(gradesProvider);
    final summaryAsync = courseId == null
        ? ref.watch(gradeSummaryProvider)
        : null;
    final allGrades = gradesAsync.value ?? const <GradeRecord>[];
    final grades = courseId == null
        ? allGrades
        : allGrades.where((grade) => grade.courseId == courseId).toList();
    final summary = summaryAsync?.value;
    final displayedSummary = courseId == null
        ? summary
        : _courseSummary(grades);

    return DetailScaffold(
      title: courseId == null ? '成绩与绩点' : '课程成绩',
      subtitle: '按 5 分制统计；重修等每条记录默认都计入',
      onRefresh: () async {
        ref.invalidate(gradesProvider);
        if (courseId == null) ref.invalidate(gradeSummaryProvider);
        await ref.read(gradesProvider.future);
      },
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _SummaryCard(
              summary: displayedSummary,
              manualGpa: manualGpa,
              courseMode: courseId != null,
              loading:
                  gradesAsync.isLoading || (summaryAsync?.isLoading ?? false),
              onEditManual: () => _editManualGpa(context),
            ),
            if (courseId == null &&
                (summary?.ruleWarning.isNotEmpty ?? false)) ...<Widget>[
              const SizedBox(height: Gap.sm),
              Text(
                summary!.ruleWarning,
                style: AppText.caption.copyWith(color: c.pencil),
              ),
            ],
            const SizedBox(height: Gap.xl),
            Row(
              children: <Widget>[
                Expanded(
                  child: PrimaryButton(
                    label: '录入成绩',
                    icon: AppIcons.plus,
                    onTap: () => _addGrade(context, ref),
                  ),
                ),
                if (courseId == null) ...<Widget>[
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: SecondaryButton(
                      label: '手填绩点',
                      icon: AppIcons.edit,
                      onTap: () => _editManualGpa(context),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Gap.xl),
            SectionHeader(
              title: '成绩记录',
              count: grades.length,
              padding: EdgeInsets.zero,
            ),
            if (gradesAsync.hasError && grades.isEmpty)
              EmptyState(
                icon: AppIcons.circleAlert,
                title: '成绩记录加载失败',
                description: apiErrorMessage(gradesAsync.error!),
                actionLabel: '重试',
                onAction: () => ref.invalidate(gradesProvider),
              )
            else if (grades.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Gap.xl),
                child: EmptyState(
                  icon: AppIcons.graduation,
                  title: '还没有成绩记录',
                  description: courseId == null
                      ? '录入分数和学分后，可以查看加权均分、已获学分和绩点。'
                      : '录入分数和学分后，可以查看本课加权均分和已获学分。',
                  actionLabel: '录入第一条成绩',
                  onAction: () => _addGrade(context, ref),
                ),
              )
            else
              for (final grade in grades)
                _GradeTile(
                  grade: grade,
                  onDelete: () async {
                    final confirmed = await _confirmDelete(context);
                    if (confirmed != true) return;
                    try {
                      await ref
                          .read(studyRecordRepositoryProvider)
                          .deleteGrade(grade.id);
                      ref.invalidate(gradesProvider);
                      if (courseId == null) {
                        ref.invalidate(gradeSummaryProvider);
                      }
                    } on Object catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(apiErrorMessage(error))),
                        );
                      }
                    }
                  },
                ),
            const SizedBox(height: Gap.xxl),
            Text(
              courseId != null
                  ? '本课统计只包含当前课程的成绩记录；全校绩点和累计学分请返回“成绩与绩点”查看。'
                  : summary?.recordPolicyDescription.isNotEmpty == true
                  ? summary!.recordPolicyDescription
                  : '不同学校的绩点换算可能不同。服务端规则未覆盖时，可使用“手填绩点”按学校结果自行填写。',
              style: AppText.caption.copyWith(color: c.pencil, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  /// 删除前二次确认，避免误删成绩历史。
  Future<bool?> _confirmDelete(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条成绩？'),
        content: const Text('删除后汇总结果会立即重算，此操作不能撤销。'),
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
  }
}

/// 按当前课程的记录计算均分与学分，不把全校汇总误当成单课结果。
GradeSummary _courseSummary(List<GradeRecord> grades) {
  if (grades.isEmpty) return GradeSummary.empty;
  var attemptedCredits = 0.0;
  var earnedCredits = 0.0;
  var weightedScore = 0.0;
  for (final grade in grades) {
    attemptedCredits += grade.credits;
    if (grade.isPassed) earnedCredits += grade.credits;
    weightedScore += grade.score * grade.credits;
  }
  return GradeSummary(
    hasData: true,
    recordCount: grades.length,
    courseCount: 1,
    attemptedCredits: attemptedCredits,
    earnedCredits: earnedCredits,
    weightedAverage: attemptedCredits == 0
        ? 0
        : weightedScore / attemptedCredits,
    gpa: 0,
    scale: 5,
  );
}

/// 绩点与加权均分摘要；课程模式只展示均分和学分。
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.summary,
    required this.manualGpa,
    required this.loading,
    required this.onEditManual,
    this.courseMode = false,
  });

  final GradeSummary? summary;
  final double? manualGpa;
  final bool loading;
  final VoidCallback onEditManual;
  final bool courseMode;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final hasServerData = summary?.hasData ?? false;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      courseMode
                          ? '本课加权均分'
                          : hasServerData
                          ? '加权绩点'
                          : '我的绩点',
                      style: AppText.caption.copyWith(color: c.pencil),
                    ),
                    const SizedBox(height: Gap.xs),
                    Text.rich(
                      TextSpan(
                        text: courseMode
                            ? (hasServerData
                                  ? summary!.weightedAverage.toStringAsFixed(1)
                                  : '—')
                            : hasServerData
                            ? summary!.gpa.toStringAsFixed(2)
                            : (manualGpa?.toStringAsFixed(2) ?? '—'),
                        style: AppText.metric.copyWith(
                          fontSize: 38,
                          color: c.blue,
                        ),
                        children: <InlineSpan>[
                          TextSpan(
                            text: courseMode ? ' / 100' : ' / 5.0',
                            style: AppText.body.copyWith(color: c.pencil),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!courseMode)
                TextButton.icon(
                  onPressed: onEditManual,
                  icon: const LineIcon(AppIcons.edit, size: 15),
                  label: Text(hasServerData ? '修改手填值' : '手动填写'),
                ),
            ],
          ),
          if (loading && !hasServerData)
            const LinearProgressIndicator(minHeight: 2)
          else ...<Widget>[
            const SizedBox(height: Gap.md),
            Row(
              children: <Widget>[
                _Metric(
                  label: courseMode ? '计分学分' : '加权均分',
                  value: hasServerData
                      ? (courseMode
                            ? summary!.attemptedCredits.toStringAsFixed(1)
                            : summary!.weightedAverage.toStringAsFixed(1))
                      : '—',
                ),
                _Metric(
                  label: '已获学分',
                  value: hasServerData
                      ? summary!.earnedCredits.toStringAsFixed(1)
                      : '—',
                ),
                _Metric(
                  label: '成绩记录',
                  value: hasServerData ? '${summary!.recordCount}' : '—',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 单个汇总指标。
class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(value, style: AppText.bodyStrong.copyWith(color: c.ink)),
          const SizedBox(height: 2),
          Text(label, style: AppText.caption.copyWith(color: c.pencil)),
        ],
      ),
    );
  }
}

/// 单条成绩记录。
class _GradeTile extends StatelessWidget {
  const _GradeTile({required this.grade, required this.onDelete});

  final GradeRecord grade;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: grade.isPassed ? c.blueWash : c.redWash,
                borderRadius: Radii.controlBr,
              ),
              child: Center(
                child: Text(
                  grade.score.toStringAsFixed(0),
                  style: AppText.bodyStrong.copyWith(
                    color: grade.isPassed ? c.blue : c.red,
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
                    grade.courseName ?? '课程',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${grade.credits.toStringAsFixed(1)} 学分 · ${_typeLabel(grade.gradeType)}',
                    style: AppText.caption.copyWith(color: c.pencil),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '删除成绩',
              onPressed: onDelete,
              icon: LineIcon(AppIcons.trash, size: 17, color: c.pencil),
            ),
          ],
        ),
      ),
    );
  }

  /// 成绩批次转中文。
  String _typeLabel(String type) => switch (type) {
    'midterm' => '期中',
    'retake' => '重修',
    'makeup' => '补考',
    'quiz' => '测验',
    'other' => '其他',
    _ => '期末',
  };
}
