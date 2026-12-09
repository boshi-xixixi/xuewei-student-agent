/// 课程中心：课程列表与周课表双视图。
///
/// 列表用于按课程找资料，课表用于看时间；两种视图都可进入课程详情。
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
import '../../domain/models.dart';
import '../timetable/timetable_page.dart';

/// 课程中心
class CoursesPage extends ConsumerStatefulWidget {
  const CoursesPage({super.key, this.initialView = 'courses'});

  /// courses / week，可通过 /courses?view=week 指定初始页。
  final String initialView;

  @override
  ConsumerState<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends ConsumerState<CoursesPage> {
  late bool _weekView = widget.initialView == 'week';

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final courses = ref.watch(coursesProvider);

    return PageScaffold(
      title: '课程',
      kicker: _weekView ? '左右滑动切换周次' : '课件、纪要和作业，按课程整理',
      trailing: CircleIconButton(
        icon: AppIcons.plus,
        size: 42,
        iconSize: IconSize.md,
        border: c.hairlineStrong,
        semanticLabel: '添加课程',
        onTap: () => context.push('/courses/import'),
      ),
      onRefresh: () async {
        ref.invalidate(coursesProvider);
        ref.invalidate(weekSessionsProvider);
        await Future.wait<void>(<Future<void>>[
          ref.read(coursesProvider.future),
          ref.read(weekSessionsProvider.future),
        ]);
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: c.paperSunken,
                borderRadius: Radii.pillBr,
              ),
              child: Row(
                children: <Widget>[
                  _ViewTab(
                    label: '全部课',
                    selected: !_weekView,
                    onTap: () => setState(() => _weekView = false),
                  ),
                  _ViewTab(
                    label: '看课表',
                    selected: _weekView,
                    onTap: () => setState(() => _weekView = true),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.xl),
          if (_weekView)
            const TimetablePage(embedded: true)
          else
            AsyncView<List<Course>>(
              value: courses,
              onRetry: () => ref.invalidate(coursesProvider),
              builder: (list) {
                if (list.isEmpty) {
                  return EmptyState(
                    icon: AppIcons.timetable,
                    title: '暂无课程',
                    description: '导入课表后，课件、纪要和作业会按课程整理。',
                    actionLabel: '导入课表',
                    onAction: () => context.push('/courses/import'),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.page),
                  child: Column(
                    children: <Widget>[
                      for (final course in list)
                        _CourseListCard(course: course),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// 课程 / 课表切换项
class _ViewTab extends StatelessWidget {
  const _ViewTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Expanded(
      child: Pressable(
        onTap: onTap,
        enableRipple: false,
        child: AnimatedContainer(
          duration: Motion.fast,
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.paperElevated : Colors.transparent,
            borderRadius: Radii.pillBr,
            boxShadow: selected
                ? Shadows.cardFor(Theme.of(context).brightness, c.ink)
                : null,
          ),
          child: Text(
            label,
            style: AppText.label.copyWith(
              color: selected ? c.blue : c.pencil,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// 课程列表卡片；资料数量由各课程独立 Provider 懒加载。
class _CourseListCard extends ConsumerWidget {
  const _CourseListCard({required this.course});

  final Course course;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final materialCount = ref.watch(materialsProvider(course.id)).value?.length;
    final minutesCount = ref
        .watch(minutesOfCourseProvider(course.id))
        .value
        ?.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        onTap: () => context.push('/courses/${course.id}'),
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: course.color(isDark: isDark).withValues(alpha: 0.1),
                borderRadius: Radii.controlBr,
              ),
              alignment: Alignment.center,
              child: Text(
                course.name.isEmpty ? '课' : course.name.substring(0, 1),
                style: AppText.bodyStrong.copyWith(
                  color: course.color(isDark: isDark),
                  fontSize: 16,
                ),
              ),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    course.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.cardTitle.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${course.teacher.isEmpty ? '老师未填' : course.teacher}'
                    ' · ${course.room.isEmpty ? '教室未填' : course.room}'
                    ' · ${materialCount ?? '—'} 课件 / ${minutesCount ?? '—'} 纪要',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: c.pencil),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.sm),
            LineIcon(AppIcons.chevronRight, size: 17, color: c.pencilFaint),
          ],
        ),
      ),
    );
  }
}
