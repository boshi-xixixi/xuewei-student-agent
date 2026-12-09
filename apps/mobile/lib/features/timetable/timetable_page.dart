/// 学委 · 课表
///
/// 七列周网格 + 今日课程列表。支持翻周、单双周过滤。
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
import '../../core/widgets/gestures.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../domain/models.dart';

/// 课表屏
class TimetablePage extends ConsumerWidget {
  const TimetablePage({super.key, this.embedded = false});

  /// 嵌入课程中心时隐藏重复的大标题和导入按钮。
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final week = ref.watch(activeWeekProvider).value;
    final semester = ref.watch(semesterProvider).value;
    final currentWeek = ref.watch(currentWeekProvider).value;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (week != null && semester != null && currentWeek != null)
          _WeekSwitcher(
            week: week,
            totalWeeks: semester.totalWeeks,
            currentWeek: currentWeek,
            monday: semester.mondayOfWeek(week),
            onChange: (next) =>
                ref.read(viewingWeekProvider.notifier).set(next),
          ),
        const SizedBox(height: Gap.lg),
        WeekSwipeScope(
          onPreviousWeek: week != null && week > 1
              ? () => ref.read(viewingWeekProvider.notifier).set(week - 1)
              : null,
          onNextWeek:
              week != null && semester != null && week < semester.totalWeeks
              ? () => ref.read(viewingWeekProvider.notifier).set(week + 1)
              : null,
          child: const _WeekGrid(),
        ),
        const SizedBox(height: Gap.xxl),
        const _TodayCourses(),
      ],
    );

    // 嵌入课程中心时由外层 PageScaffold 统一滚动，避免嵌套 Scaffold。
    if (embedded) return content;

    return PageScaffold(
      title: '课表',
      kicker: week == null ? '加载中…' : '第 $week 周 · 左右滑动切换',
      trailing: CircleIconButton(
        icon: AppIcons.plus,
        size: 42,
        iconSize: IconSize.md,
        border: c.hairlineStrong,
        semanticLabel: '添加课表',
        onTap: () => context.push('/courses/import'),
      ),
      onRefresh: () async {
        ref.invalidate(semesterProvider);
        ref.invalidate(coursesProvider);
        ref.invalidate(weekSessionsProvider);
        await Future.wait<void>(<Future<void>>[
          ref.read(semesterProvider.future),
          ref.read(coursesProvider.future),
          ref.read(weekSessionsProvider.future),
        ]);
      },
      body: content,
    );
  }
}

/// 周切换器
class _WeekSwitcher extends StatelessWidget {
  const _WeekSwitcher({
    required this.week,
    required this.totalWeeks,
    required this.currentWeek,
    required this.monday,
    required this.onChange,
  });

  final int week;
  final int totalWeeks;
  final int currentWeek;
  final DateTime monday;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: Row(
        children: <Widget>[
          CircleIconButton(
            icon: AppIcons.arrowLeft,
            size: 36,
            iconSize: IconSize.md,
            border: c.hairlineStrong,
            onTap: week > 1 ? () => onChange(week - 1) : null,
          ),
          Expanded(
            child: Column(
              children: <Widget>[
                Text(
                  '${monday.month} 月 ${monday.day} 日 - '
                  '${monday.add(const Duration(days: 6)).month} 月 '
                  '${monday.add(const Duration(days: 6)).day} 日',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
                const SizedBox(height: 2),
                Text(
                  week == currentWeek ? '本周' : '第 $week 周',
                  style: AppText.cardTitle.copyWith(color: c.ink),
                ),
              ],
            ),
          ),
          CircleIconButton(
            icon: AppIcons.arrowRight,
            size: 36,
            iconSize: IconSize.md,
            border: c.hairlineStrong,
            onTap: week < totalWeeks ? () => onChange(week + 1) : null,
          ),
        ],
      ),
    );
  }
}

/// 周网格
class _WeekGrid extends ConsumerWidget {
  const _WeekGrid();

  /// 每天最多显示的节次数
  static const int _maxPeriod = 8;

  /// 单节高度与节间距（逻辑像素）
  static const double _periodHeight = 46;
  static const double _periodGap = 5;
  static const double _gutterWidth = 22;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final sessions = ref.watch(weekSessionsProvider);
    final courseMap = ref.watch(courseMapProvider).value ?? const {};
    final now = ref.watch(clockProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final monday =
        ref
            .watch(semesterProvider)
            .value
            ?.mondayOfWeek(ref.watch(activeWeekProvider).value ?? 1) ??
        now;

    return AsyncView<List<CourseSession>>(
      value: sessions,
      onRetry: () => ref.invalidate(weekSessionsProvider),
      loading: const Padding(
        padding: EdgeInsets.symmetric(horizontal: Gap.page),
        child: Skeleton(child: SkeletonBox(height: 320, radius: Radii.cardBr)),
      ),
      builder: (list) {
        // 记录被课次占用的节位，用于隐藏空白格。
        final occupied = <String>{};
        for (final s in list) {
          for (var p = s.periodStart; p <= s.periodEnd; p++) {
            occupied.add('${s.weekday}-$p');
          }
        }
        final gridHeight =
            _maxPeriod * (_periodHeight + _periodGap) - _periodGap;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.page),
          child: Column(
            children: <Widget>[
              // 星期表头
              Row(
                children: <Widget>[
                  const SizedBox(width: _gutterWidth),
                  for (var d = 1; d <= 7; d++)
                    Expanded(
                      child: _DayHeader(
                        weekday: d,
                        date: monday.add(Duration(days: d - 1)),
                        isToday: _isSameDay(
                          monday.add(Duration(days: d - 1)),
                          now,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: Gap.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // 左侧节次刻度，与网格共用同一套高度
                  SizedBox(
                    width: _gutterWidth,
                    height: gridHeight,
                    child: Column(
                      children: <Widget>[
                        for (var p = 1; p <= _maxPeriod; p++)
                          Container(
                            // 最后一节下面没有间距，高度要与网格总高一致
                            height: p == _maxPeriod
                                ? _periodHeight
                                : _periodHeight + _periodGap,
                            padding: const EdgeInsets.only(top: 14),
                            alignment: Alignment.topCenter,
                            child: Text(
                              '$p',
                              style: AppText.mono.copyWith(
                                fontSize: 11,
                                color: c.pencilFaint,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // 七天：每天一叠定位格子
                  for (var d = 1; d <= 7; d++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: SizedBox(
                          height: gridHeight,
                          child: Stack(
                            children: <Widget>[
                              // 空白节位：只用极浅底色建立节奏，不与课程抢视觉
                              for (var p = 1; p <= _maxPeriod; p++)
                                if (!occupied.contains('$d-$p'))
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    top: (p - 1) * (_periodHeight + _periodGap),
                                    height: _periodHeight,
                                    child: _EmptyCell(
                                      isToday: _isSameDay(
                                        monday.add(Duration(days: d - 1)),
                                        now,
                                      ),
                                    ),
                                  ),
                              // 课次块：从起始节延伸至结束节
                              for (final s in list.where((s) => s.weekday == d))
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top:
                                      (s.periodStart - 1) *
                                      (_periodHeight + _periodGap),
                                  height:
                                      (s.periodEnd - s.periodStart + 1) *
                                          _periodHeight +
                                      (s.periodEnd - s.periodStart) *
                                          _periodGap,
                                  child: _CourseBlock(
                                    session: s,
                                    course: courseMap[s.courseId],
                                    isDark: isDark,
                                    onTap: () => _showSessionDetail(
                                      context,
                                      ref,
                                      s,
                                      courseMap[s.courseId],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

/// 星期表头
class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.weekday,
    required this.date,
    required this.isToday,
  });

  final int weekday;
  final DateTime date;
  final bool isToday;

  static const List<String> _names = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Column(
      children: <Widget>[
        Text(
          _names[weekday - 1],
          style: AppText.caption.copyWith(
            color: isToday ? c.blue : c.pencil,
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isToday ? c.blue : Colors.transparent,
            borderRadius: Radii.tagBr,
          ),
          child: Text(
            '${date.day}',
            style: AppText.mono.copyWith(
              fontSize: 11,
              color: isToday ? c.onBlue : c.pencil,
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

/// 空白节位：弱化成网格纸面，避免 56 个白格子喧宾夺主
class _EmptyCell extends StatelessWidget {
  const _EmptyCell({required this.isToday});

  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: isToday
            ? c.blueWash.withValues(alpha: 0.5)
            : c.paperSunken.withValues(alpha: 0.42),
        borderRadius: Radii.tagBr,
      ),
    );
  }
}

/// 课次块：连堂在一个色块内完整呈现，不再拆成两半
class _CourseBlock extends StatelessWidget {
  const _CourseBlock({
    required this.session,
    required this.course,
    required this.isDark,
    required this.onTap,
  });

  final CourseSession session;
  final Course? course;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final color = course?.color(isDark: isDark) ?? cFallback;
    final removed = session.isRemovedFromSchedule;
    // 调课/停课痕迹降低透明度，不与正常课程争夺视觉注意力。
    final foreground = removed ? c.pencilFaint : color;
    final multiPeriod = session.periodEnd > session.periodStart;

    return ScaleIn(
      index: session.weekday + session.periodStart,
      child: Pressable(
        onTap: onTap,
        borderRadius: Radii.tagBr,
        pressedScale: 0.95,
        child: Container(
          decoration: BoxDecoration(
            color: removed
                ? c.paperSunken.withValues(alpha: 0.72)
                : color.withValues(alpha: isDark ? 0.22 : 0.10),
            borderRadius: Radii.tagBr,
            border: Border.all(
              color: removed ? c.hairline : color.withValues(alpha: 0.22),
            ),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                removed
                    ? (session.occurrenceStatus == 'cancelled' ? '已停课' : '已调走')
                    : _balancedName(course?.shortName ?? '未知'),
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: AppText.label.copyWith(
                  color: foreground,
                  fontSize: 10.5,
                  height: 1.12,
                  fontWeight: FontWeight.w600,
                  decoration: removed ? TextDecoration.lineThrough : null,
                  decorationColor: c.pencilFaint,
                ),
              ),
              if (session.changed && !removed)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '调课',
                    maxLines: 1,
                    style: AppText.caption.copyWith(
                      color: c.blue,
                      fontSize: 9,
                      height: 1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              // 连堂块更高，补充教室信息，提高识别度
              if (multiPeriod && course != null) ...<Widget>[
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    course!.room,
                    maxLines: 1,
                    style: AppText.mono.copyWith(
                      color: c.pencil,
                      fontSize: 9,
                      height: 1,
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

  /// 课程缺失时的兜底颜色（实际取色由上层保证）
  static const Color cFallback = Color(0xFF4B5563);
}

/// 点击课次后的轻量详情弹层：核对时间、地点，并进入录音
void _showSessionDetail(
  BuildContext context,
  WidgetRef ref,
  CourseSession session,
  Course? course,
) {
  final c = XueweiColors.of(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final color = course?.color(isDark: isDark) ?? c.blue;

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.paperElevated,
    showDragHandle: true,
    builder: (ctx) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Text(
                      course?.name ?? '未知课程',
                      style: AppText.headline.copyWith(color: c.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.md),
              Text(
                '${_weekdayName(session.weekday)} · 第 ${session.periodStart}-'
                '${session.periodEnd} 节 · ${session.startTime}-${session.endTime}',
                style: AppText.bodySm.copyWith(color: c.pencil),
              ),
              if ((session.changeNote ?? '').trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: Gap.sm),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(Gap.md),
                  decoration: BoxDecoration(
                    color: session.isRemovedFromSchedule
                        ? c.paperSunken
                        : c.blueWash,
                    borderRadius: Radii.controlBr,
                  ),
                  child: Text(
                    session.changeNote!,
                    style: AppText.bodySm.copyWith(
                      color: session.isRemovedFromSchedule ? c.pencil : c.blue,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: Gap.xs),
              Text(
                '${course?.room ?? '待定教室'} · ${course?.teacher ?? '待定老师'}',
                style: AppText.bodySm.copyWith(color: c.pencil),
              ),
              const SizedBox(height: Gap.xl),
              Row(
                children: <Widget>[
                  Expanded(
                    child: SecondaryButton(
                      label: '课程资料',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        context.push(
                          '/courses/${course?.id ?? session.courseId}',
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: PrimaryButton(
                      label: session.isRemovedFromSchedule ? '补录这节课' : '录这节课',
                      icon: AppIcons.record,
                      onTap: () {
                        // 把当前课次完整带给录音页，避免跨周时被今日课表覆盖。
                        ref
                            .read(selectedRecordSessionProvider.notifier)
                            .select(session);
                        Navigator.of(ctx).pop();
                        context.go('/record');
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.md),
              if (!session.isRemovedFromSchedule)
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _showOverrideSheet(context, ref, session);
                  },
                  icon: const LineIcon(AppIcons.edit, size: 16),
                  label: const Text('调课或停课'),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// 单次调课表单：只影响所选日期，不改整门课的周课次。
Future<void> _showOverrideSheet(
  BuildContext context,
  WidgetRef ref,
  CourseSession session,
) async {
  final semester = ref.read(semesterProvider).value;
  final week = ref.read(activeWeekProvider).value ?? 1;
  final monday = semester?.mondayOfWeek(week) ?? DateTime.now();
  var date = monday.add(Duration(days: session.weekday - 1));
  var newDate = date;
  var action = 'cancel';
  var saving = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: XueweiColors.of(context).paperElevated,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '调整本次课程',
                style: AppText.headline.copyWith(
                  color: XueweiColors.of(context).ink,
                ),
              ),
              const SizedBox(height: Gap.md),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'cancel', label: Text('停课')),
                  ButtonSegment(value: 'move', label: Text('调课')),
                ],
                selected: {action},
                onSelectionChanged: (value) =>
                    setSheetState(() => action = value.first),
              ),
              const SizedBox(height: Gap.md),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const LineIcon(AppIcons.timetable),
                title: Text('原日期：${date.year}-${date.month}-${date.day}'),
              ),
              if (action == 'move')
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const LineIcon(AppIcons.clock),
                  title: Text(
                    '上课日期：${newDate.year}-${newDate.month}-${newDate.day}',
                  ),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: sheetContext,
                      initialDate: newDate,
                      firstDate: DateTime(date.year - 1),
                      lastDate: date.add(const Duration(days: 365)),
                    );
                    if (picked != null) {
                      setSheetState(() => newDate = picked);
                    }
                  },
                ),
              const SizedBox(height: Gap.lg),
              PrimaryButton(
                label: saving ? '正在保存…' : '确认调整',
                loading: saving,
                onTap: saving
                    ? null
                    : () async {
                        setSheetState(() => saving = true);
                        try {
                          await ref.read(timetableRepositoryProvider).createOverride(<
                            String,
                            dynamic
                          >{
                            'session_id': session.id,
                            'course_id': session.courseId,
                            'date':
                                '${date.year.toString().padLeft(4, '0')}-'
                                '${date.month.toString().padLeft(2, '0')}-'
                                '${date.day.toString().padLeft(2, '0')}',
                            'action': action,
                            if (action == 'move')
                              'new_date':
                                  '${newDate.year.toString().padLeft(4, '0')}-'
                                  '${newDate.month.toString().padLeft(2, '0')}-'
                                  '${newDate.day.toString().padLeft(2, '0')}',
                            if (action == 'move')
                              'new_start_time': '${session.startTime}:00',
                            if (action == 'move')
                              'new_end_time': '${session.endTime}:00',
                          });
                          ref
                            ..invalidate(weekSessionsProvider)
                            ..invalidate(todaySessionsProvider)
                            ..invalidate(currentWeekSessionsProvider);
                          if (!sheetContext.mounted) return;
                          Navigator.pop(sheetContext);
                          final messenger = ScaffoldMessenger.of(context);
                          final message = action == 'cancel'
                              ? '这节课已停课'
                              : '已调到 ${newDate.month} 月 ${newDate.day} 日';
                          final semester = ref.read(semesterProvider).value;
                          final targetWeek = semester?.weekOf(newDate);
                          final canJumpToDate =
                              action == 'move' &&
                              semester != null &&
                              targetWeek != null &&
                              targetWeek > 0 &&
                              targetWeek <= semester.totalWeeks;
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(message),
                                action: canJumpToDate
                                    ? SnackBarAction(
                                        label: '查看',
                                        onPressed: () {
                                          ref
                                              .read(
                                                viewingWeekProvider.notifier,
                                              )
                                              .set(targetWeek);
                                        },
                                      )
                                    : null,
                              ),
                            );
                        } on Object catch (error) {
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('保存失败：${apiErrorMessage(error)}'),
                              ),
                            );
                          }
                        } finally {
                          saving = false;
                        }
                      },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 四字中文课程名在窄格里强制二二换行，避免出现「数据结 / 构」的孤字行。
/// 英文短名不能按字符硬拆，否则 Phys 会变成 Ph / ys。
String _balancedName(String name) {
  final isCjk = RegExp(r'^[\u4e00-\u9fa5]{4}$').hasMatch(name);
  if (isCjk) {
    return '${name.substring(0, 2)}\n${name.substring(2)}';
  }
  return name;
}

/// 数字周几转中文
String _weekdayName(int weekday) {
  const names = <String>['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  final index = weekday < 1 ? 0 : (weekday > 7 ? 6 : weekday - 1);
  return names[index];
}

/// 今日课程列表
class _TodayCourses extends ConsumerWidget {
  const _TodayCourses();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final sessions = ref.watch(todaySessionsProvider);
    final courseMap = ref.watch(courseMapProvider).value ?? const {};
    final now = ref.watch(clockProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(title: '今日课程', count: sessions.value?.length),
        AsyncView<List<CourseSession>>(
          value: sessions,
          onRetry: () => ref.invalidate(todaySessionsProvider),
          builder: (list) {
            if (list.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.page),
                child: AppCard(
                  elevated: false,
                  color: c.paperSunken,
                  child: Text(
                    '今天没课。',
                    style: AppText.bodySm.copyWith(color: c.pencil),
                  ),
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < list.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.md),
                      child: FadeUpIn(
                        index: i,
                        child: _CourseRow(
                          session: list[i],
                          course: courseMap[list[i].courseId],
                          now: now,
                          isDark: isDark,
                          onTap: () {
                            ref
                                .read(selectedRecordSessionProvider.notifier)
                                .select(list[i]);
                            context.go('/record');
                          },
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// 课程行
class _CourseRow extends StatelessWidget {
  const _CourseRow({
    required this.session,
    required this.course,
    required this.now,
    required this.isDark,
    required this.onTap,
  });

  final CourseSession session;
  final Course? course;
  final DateTime now;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final color = course?.color(isDark: isDark) ?? c.blue;

    final start = _at(session.startTime);
    final end = _at(session.endTime);
    final past = now.isAfter(end);
    final ongoing = now.isAfter(start) && now.isBefore(end);

    return AppCard(
      padding: const EdgeInsets.all(Gap.lg),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Container(
            width: 4,
            height: 40,
            decoration: BoxDecoration(
              color: past ? c.pencilFaint : color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  course?.name ?? '未知课程',
                  style: AppText.cardTitle.copyWith(
                    color: past ? c.pencil : c.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${session.startTime} - ${session.endTime} · '
                  '${course?.room ?? '待定'} · ${course?.teacher ?? ''}',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ],
            ),
          ),
          if (ongoing)
            const AppTag('上课中', tone: TagTone.blue)
          else if (past)
            const AppTag('已结束')
          else
            const AppTag('未开始'),
        ],
      ),
    );
  }

  DateTime _at(String hhmm) {
    final parts = hhmm.split(':');
    return DateTime(
      now.year,
      now.month,
      now.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
  }
}
