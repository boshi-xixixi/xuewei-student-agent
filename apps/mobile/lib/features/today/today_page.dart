/// 学委 · 今日
///
/// 产品宪法第六条：打开 App 第一屏只有「今天」。
/// 视觉重心是荧光笔提醒卡——主动提醒不是通知横幅，是一道荧光笔。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/brand_avatar.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../domain/models.dart';

/// 今日屏
class TodayPage extends ConsumerWidget {
  const TodayPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final now = ref.watch(clockProvider);
    return PageScaffold(
      title: '今日',
      kicker: _kicker(ref, now),
      trailing: CurrentUserAvatar(
        size: 42,
        onTap: () => context.push('/profile'),
      ),
      onRefresh: () async {
        ref.invalidate(nudgesProvider);
        ref.invalidate(todaySessionsProvider);
        ref.invalidate(todayDdlsProvider);
        ref.invalidate(nudgeQuotaProvider);
        await Future.wait<void>(<Future<void>>[
          ref.read(nudgesProvider.future),
          ref.read(todaySessionsProvider.future),
          ref.read(todayDdlsProvider.future),
          ref.read(nudgeQuotaProvider.future),
        ]);
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _NudgeSection(),
          const SizedBox(height: Gap.lg),
          const _AssistantEntry(),
          const SizedBox(height: Gap.xxl),
          const _TimelineSection(),
          const SizedBox(height: Gap.xxl),
          const _TodoSection(),
          const SizedBox(height: Gap.xxl),
          const _QuotaSection(),
          SizedBox(
            height: Gap.xl,
            child: ColoredBox(color: c.paper),
          ),
        ],
      ),
    );
  }

  /// 标题上方的小字：第几教学周 · 周几
  String _kicker(WidgetRef ref, DateTime now) {
    final week = ref.watch(currentWeekProvider).value;
    const weekdays = <String>['一', '二', '三', '四', '五', '六', '日'];
    final day = weekdays[now.weekday - 1];
    if (week == null) return '周$day';
    return '第 $week 周 · 周$day';
  }
}

// ------------------------------------------------------------------ 提醒

/// 主动提醒区
class _NudgeSection extends ConsumerWidget {
  const _NudgeSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nudges = ref.watch(nudgesProvider);

    return AsyncView<List<ProactiveNudge>>(
      value: nudges,
      onRetry: () => ref.invalidate(nudgesProvider),
      loading: const Padding(
        padding: EdgeInsets.symmetric(horizontal: Gap.page),
        child: Skeleton(child: SkeletonBox(height: 120, radius: Radii.cardBr)),
      ),
      builder: (list) {
        if (list.isEmpty) return const SizedBox.shrink();
        return Column(
          children: <Widget>[
            for (var i = 0; i < list.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: Gap.md),
                child: FadeUpIn(
                  index: i,
                  child: NudgeCard(nudge: list[i]),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 荧光笔提醒卡
class NudgeCard extends ConsumerStatefulWidget {
  const NudgeCard({super.key, required this.nudge});

  final ProactiveNudge nudge;

  @override
  ConsumerState<NudgeCard> createState() => _NudgeCardState();
}

class _NudgeCardState extends ConsumerState<NudgeCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: Motion.slow,
  );

  bool _feedbackSent = false;

  @override
  void initState() {
    super.initState();
    // 入场延迟 300ms 后自动划一次荧光笔
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _sweep.forward();
    });
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final n = widget.nudge;
    // 琥珀提醒卡在暗色主题下仍保持黄底，因此文字固定使用墨色。
    const nudgeInk = Color(0xFF1C1B19);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: Pressable(
        borderRadius: Radii.cardBr,
        pressedScale: 0.985,
        onTap: () {
          if (n.kind == NudgeKind.minutesReady ||
              n.relatedCourseId != null && n.relatedDdlId == null) {
            context.go('/record/minutes');
          } else if (n.relatedDdlId != null) {
            context.push('/todos');
          }
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: Radii.cardBr,
            boxShadow: Shadows.cardFor(Theme.of(context).brightness, c.ink),
          ),
          child: ClipRRect(
            borderRadius: Radii.cardBr,
            child: Stack(
              children: <Widget>[
                // 琥珀底从左到右划入
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _sweep,
                    builder: (context, _) {
                      return FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: Curves2.out.transform(_sweep.value),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: <Color>[c.amber, c.amberDeep],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                // 左侧钢笔蓝竖条，从上往下生长
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: AnimatedBuilder(
                    animation: _sweep,
                    builder: (context, _) {
                      return FractionallySizedBox(
                        alignment: Alignment.topCenter,
                        heightFactor: Curves2.out.transform(_sweep.value),
                        child: Container(width: 4, color: c.blue),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Gap.xl,
                    Gap.lg,
                    Gap.lg,
                    Gap.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          XueweiAvatar(size: 26, label: '学'),
                          const SizedBox(width: Gap.sm),
                          Text(
                            '学委 · ${n.kind.label}',
                            style: AppText.label.copyWith(
                              color: nudgeInk.withValues(alpha: 0.7),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _relative(n.createdAt),
                            style: AppText.mono.copyWith(
                              color: nudgeInk.withValues(alpha: 0.55),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Gap.md),
                      _HighlightedBody(
                        text: n.text,
                        highlights: n.highlights,
                        foreground: nudgeInk,
                      ),
                      const SizedBox(height: Gap.md),
                      Row(
                        children: <Widget>[
                          Text(
                            '有帮助吗',
                            style: AppText.caption.copyWith(
                              color: nudgeInk.withValues(alpha: 0.6),
                            ),
                          ),
                          const Spacer(),
                          _FeedbackChip(
                            icon: AppIcons.thumbsUp,
                            label: '有用',
                            selected: n.feedback == NudgeFeedback.useful,
                            onTap: () => _send(NudgeFeedback.useful),
                          ),
                          const SizedBox(width: Gap.sm),
                          _FeedbackChip(
                            icon: AppIcons.thumbsDown,
                            label: '没用',
                            selected: n.feedback == NudgeFeedback.useless,
                            onTap: () => _send(NudgeFeedback.useless),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _send(NudgeFeedback feedback) async {
    if (_feedbackSent) return;
    _feedbackSent = true;
    await ref.read(nudgeRepositoryProvider).feedback(widget.nudge.id, feedback);
    ref.invalidate(nudgesProvider);
  }

  String _relative(DateTime at) {
    final diff = DateTime.now().difference(at);
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    return '${diff.inDays} 天前';
  }
}

/// 把正文里需要强调的片段用墨色浅底标出
class _HighlightedBody extends StatelessWidget {
  const _HighlightedBody({
    required this.text,
    required this.highlights,
    this.foreground,
  });

  final String text;
  final List<String> highlights;

  /// 可选的固定文字颜色（用于不随主题变色的琥珀提醒卡）
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final base = AppText.bodyStrong.copyWith(
      color: foreground ?? c.ink,
      height: 1.6,
    );

    if (highlights.isEmpty) {
      return Text(text, style: base);
    }

    final spans = <TextSpan>[];
    var cursor = 0;
    final pattern = highlights
        .where((h) => h.isNotEmpty)
        .map(RegExp.escape)
        .join('|');
    if (pattern.isEmpty) return Text(text, style: base);

    final regex = RegExp(pattern);
    for (final match in regex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: TextStyle(
            backgroundColor: (foreground ?? c.ink).withValues(alpha: 0.13),
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(TextSpan(children: spans), style: base);
  }
}

/// 反馈小按钮
class _FeedbackChip extends StatelessWidget {
  const _FeedbackChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    const nudgeInk = Color(0xFF1C1B19);

    return Pressable(
      onTap: onTap,
      borderRadius: Radii.pillBr,
      pressedScale: 0.92,
      rippleColor: nudgeInk,
      child: AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.symmetric(horizontal: Gap.sm, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? nudgeInk : nudgeInk.withValues(alpha: 0.08),
          borderRadius: Radii.pillBr,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            LineIcon(
              icon,
              size: 13,
              color: selected ? c.amber : nudgeInk,
              strokeWidth: 2,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppText.label.copyWith(
                color: selected ? c.amber : nudgeInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ AI 问答入口

/// 今日页的学委问答入口：明确告诉用户 AI 能依据真实数据做什么。
class _AssistantEntry extends StatelessWidget {
  const _AssistantEntry();

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: Pressable(
        onTap: () => context.push('/assistant'),
        borderRadius: Radii.cardBr,
        child: Container(
          padding: const EdgeInsets.all(Gap.lg),
          decoration: BoxDecoration(
            color: c.blueWash,
            borderRadius: Radii.cardBr,
            border: Border.all(color: c.blue.withValues(alpha: 0.14)),
          ),
          child: Row(
            children: <Widget>[
              XueweiAvatar(
                size: 42,
                label: '学',
                showRing: true,
                animated: true,
                onTap: () => context.push('/assistant'),
              ),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          '问学委',
                          style: AppText.cardTitle.copyWith(color: c.ink),
                        ),
                        const SizedBox(width: Gap.sm),
                        AppTag('AI', tone: TagTone.blue),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '我现在该先做什么？明天有什么课？',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(color: c.pencil),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Gap.sm),
              LineIcon(AppIcons.arrowRight, size: 18, color: c.blue),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ 时间轴

/// 课程时间轴
class _TimelineSection extends ConsumerWidget {
  const _TimelineSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final sessions = ref.watch(todaySessionsProvider);
    final courseMap = ref.watch(courseMapProvider).value ?? const {};
    final now = ref.watch(clockProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: '课程',
          count: sessions.value?.length,
          actionLabel: '课表',
          onAction: () => context.go('/timetable'),
        ),
        AsyncView<List<CourseSession>>(
          value: sessions,
          onRetry: () => ref.invalidate(todaySessionsProvider),
          loading: const Padding(
            padding: EdgeInsets.symmetric(horizontal: Gap.page),
            child: Skeleton(
              child: Column(
                children: <Widget>[
                  SkeletonBox(height: 76, radius: Radii.cardBr),
                  SizedBox(height: Gap.md),
                  SkeletonBox(height: 76, radius: Radii.cardBr),
                ],
              ),
            ),
          ),
          builder: (list) {
            if (list.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.page),
                child: AppCard(
                  elevated: false,
                  color: c.paperSunken,
                  child: Row(
                    children: <Widget>[
                      LineIcon(AppIcons.sparkle, color: c.pencil),
                      const SizedBox(width: Gap.md),
                      Expanded(
                        child: Text(
                          '今天没课。',
                          style: AppText.bodySm.copyWith(color: c.pencil),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < list.length; i++)
                    FadeUpIn(
                      index: i,
                      child: _TimelineRow(
                        session: list[i],
                        course: courseMap[list[i].courseId],
                        isLast: i == list.length - 1,
                        now: now,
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

/// 时间轴单行
class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.session,
    required this.course,
    required this.isLast,
    required this.now,
  });

  final CourseSession session;
  final Course? course;
  final bool isLast;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final courseColor = course?.color(isDark: isDark) ?? c.blue;

    final state = _stateOf(session, now);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 时间列
          SizedBox(
            width: 46,
            child: Padding(
              padding: const EdgeInsets.only(top: Gap.lg),
              child: Text(
                session.startTime,
                textAlign: TextAlign.right,
                style: AppText.mono.copyWith(
                  color: state == _SessionState.ongoing ? c.blue : c.pencil,
                  fontWeight: state == _SessionState.ongoing
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
            ),
          ),
          const SizedBox(width: Gap.md),
          // 轴线 + 节点
          SizedBox(
            width: 20,
            child: Column(
              children: <Widget>[
                const SizedBox(height: Gap.lg + 3),
                if (state == _SessionState.ongoing)
                  BreatheDot(color: c.red, size: 9)
                else
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: state == _SessionState.past
                          ? c.pencilFaint
                          : courseColor,
                    ),
                  ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.only(top: Gap.xs),
                      color: c.hairlineStrong,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Gap.md),
          // 卡片
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : Gap.md),
              child: AppCard(
                padding: const EdgeInsets.all(Gap.lg),
                borderColor: state == _SessionState.ongoing
                    ? c.blue
                    : c.hairline,
                borderWidth: state == _SessionState.ongoing ? 1.5 : 1,
                onTap: () => context.go('/timetable'),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 4,
                      height: 38,
                      decoration: BoxDecoration(
                        color: courseColor,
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
                              color: state == _SessionState.past
                                  ? c.pencil
                                  : c.ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: <Widget>[
                              LineIcon(
                                AppIcons.pin,
                                size: IconSize.sm,
                                color: c.pencil,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                course?.room ?? '待定教室',
                                style: AppText.caption.copyWith(
                                  color: c.pencil,
                                ),
                              ),
                              const SizedBox(width: Gap.md),
                              Text(
                                '${session.startTime} - ${session.endTime}',
                                style: AppText.mono.copyWith(color: c.pencil),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (state == _SessionState.ongoing)
                      const AppTag('正在上课', tone: TagTone.blue)
                    else if (state == _SessionState.past)
                      const AppTag('已结束')
                    else if (state == _SessionState.soon)
                      const AppTag('即将开始', tone: TagTone.amber),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 判断课次状态
  _SessionState _stateOf(CourseSession s, DateTime now) {
    final start = _at(s.startTime);
    final end = _at(s.endTime);
    if (now.isAfter(end)) return _SessionState.past;
    if (now.isAfter(start)) return _SessionState.ongoing;
    if (start.difference(now).inMinutes <= 30) return _SessionState.soon;
    return _SessionState.upcoming;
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

enum _SessionState { past, ongoing, soon, upcoming }

// ------------------------------------------------------------------ 待办

/// 待办区
class _TodoSection extends ConsumerWidget {
  const _TodoSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ddls = ref.watch(todayDdlsProvider);
    final courseMap = ref.watch(courseMapProvider).value ?? const {};
    final now = ref.watch(clockProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: '待办',
          count: ddls.value?.length,
          actionLabel: '全部',
          onAction: () => context.push('/todos'),
        ),
        AsyncView<List<Ddl>>(
          value: ddls,
          onRetry: () => ref.invalidate(todayDdlsProvider),
          loading: const Padding(
            padding: EdgeInsets.symmetric(horizontal: Gap.page),
            child: Skeleton(
              child: Column(
                children: <Widget>[
                  SkeletonBox(height: 68, radius: Radii.cardBr),
                  SizedBox(height: Gap.md),
                  SkeletonBox(height: 68, radius: Radii.cardBr),
                ],
              ),
            ),
          ),
          builder: (list) {
            if (list.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(horizontal: Gap.page),
                child: EmptyState(
                  icon: AppIcons.circleCheck,
                  title: '今天暂无待办',
                  description: '新的截止时间会出现在这里。',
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
                        child: TodoCard(
                          ddl: list[i],
                          course: courseMap[list[i].courseId],
                          now: now,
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

/// 待办卡
class TodoCard extends ConsumerStatefulWidget {
  const TodoCard({
    super.key,
    required this.ddl,
    required this.course,
    required this.now,
  });

  final Ddl ddl;
  final Course? course;
  final DateTime now;

  @override
  ConsumerState<TodoCard> createState() => _TodoCardState();
}

class _TodoCardState extends ConsumerState<TodoCard> {
  bool _toggling = false;
  DdlStatus? _optimisticStatus;

  /// 服务端状态刷新后清除临时状态，避免覆盖其他端的修改。
  @override
  void didUpdateWidget(covariant TodoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ddl.status != widget.ddl.status) {
      _optimisticStatus = null;
    }
  }

  /// 首页点按整卡即可完成或恢复；失败时回退并说明原因。
  Future<void> _toggle() async {
    if (_toggling) return;
    final ddl = widget.ddl;
    final wasDone = (_optimisticStatus ?? ddl.status) == DdlStatus.done;
    final nextStatus = wasDone ? DdlStatus.pending : DdlStatus.done;
    setState(() {
      _toggling = true;
      _optimisticStatus = nextStatus;
    });
    try {
      await ref
          .read(ddlRepositoryProvider)
          .toggleDone(ddl.id, currentlyDone: wasDone);
      if (!mounted) return;
      ref
        ..invalidate(ddlListProvider)
        ..invalidate(todayDdlsProvider);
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

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ddl = widget.ddl;
    final course = widget.course;
    final now = widget.now;
    final done = (_optimisticStatus ?? ddl.status) == DdlStatus.done;

    // 红笔只用于硬 DDL 最后一小时
    final urgent =
        !done && ddl.priority == DdlPriority.hard && ddl.isFinalHour(now);
    final courseColor = course?.color(isDark: isDark) ?? c.blue;

    return AppCard(
      padding: const EdgeInsets.all(Gap.lg),
      onTap: _toggle,
      child: Row(
        children: <Widget>[
          // 勾选框：描边动画
          _AnimatedCheck(checked: done),
          const SizedBox(width: Gap.md),
          Container(
            width: 3,
            height: 34,
            decoration: BoxDecoration(
              color: done ? c.pencilFaint : (urgent ? c.red : courseColor),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AnimatedDefaultTextStyle(
                  duration: Motion.fast,
                  style: AppText.cardTitle.copyWith(
                    color: done ? c.pencilFaint : c.ink,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: c.pencilFaint,
                  ),
                  child: Text(
                    ddl.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: <Widget>[
                    LineIcon(
                      AppIcons.clock,
                      size: IconSize.sm,
                      color: urgent ? c.red : c.pencil,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      ddl.remainingLabel(now),
                      style: AppText.caption.copyWith(
                        color: urgent ? c.red : c.pencil,
                        fontWeight: urgent ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    if (course != null) ...<Widget>[
                      const SizedBox(width: Gap.sm),
                      Text(
                        '· ${course.shortName}',
                        style: AppText.caption.copyWith(color: c.pencil),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: Gap.sm),
          if (urgent)
            const AppTag('紧急', tone: TagTone.red, icon: AppIcons.flame)
          else if (ddl.priority == DdlPriority.hard)
            const AppTag('重要', tone: TagTone.blue)
          else
            const AppTag('普通'),
        ],
      ),
    );
  }
}

/// 勾选框：外框变色 + 对勾描边生长
class _AnimatedCheck extends StatelessWidget {
  const _AnimatedCheck({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return AnimatedContainer(
      duration: Motion.fast,
      curve: Curves2.inOut,
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: checked ? c.blue : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: checked ? c.blue : c.pencilFaint, width: 1.6),
      ),
      child: AnimatedScale(
        duration: motionDisabled(context) ? Duration.zero : Motion.base,
        curve: Curves.easeOutBack,
        scale: checked ? 1 : 0,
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

// ------------------------------------------------------------------ 配额

/// 今日用量
class _QuotaSection extends ConsumerWidget {
  const _QuotaSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final usage = ref.watch(usageProvider).value;
    final quota = ref.watch(nudgeQuotaProvider).value;

    if (usage == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: AppCard(
        padding: const EdgeInsets.all(Gap.lg),
        onTap: () => context.push('/profile'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  '今日转写',
                  style: AppText.caption.copyWith(
                    color: c.pencil,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  '转写 ${usage.usedMin} / ${usage.limitMin} 分钟',
                  style: AppText.mono.copyWith(color: c.inkSoft),
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            GrowProgressBar(
              value: usage.ratio,
              color: usage.ratio > 0.85 ? c.red : c.blue,
            ),
            const SizedBox(height: Gap.md),
            Row(
              children: <Widget>[
                LineIcon(AppIcons.bell, size: IconSize.sm, color: c.pencil),
                const SizedBox(width: Gap.xs),
                Text(
                  quota == null
                      ? '主动提醒'
                      : '主动提醒 ${quota.sent} / ${quota.limit} 条',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
                const Spacer(),
                Text(
                  '还剩 ${usage.remainingMin} 分钟',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
