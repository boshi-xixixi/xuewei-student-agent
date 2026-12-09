/// 学委首页：Persona + 快捷能力 + 最近建议 + 文字对话入口。
///
/// 首页不是传统今日仪表盘；课程和待办分别进入独立 Tab。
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
import '../../data/local/app_preferences.dart';
import 'bento_home_page.dart';
import 'home_experiment_tracking.dart';
import 'home_next_action_card.dart';
import '../../domain/models.dart';
import '../../domain/repositories.dart';
import 'next_actions.dart';
import '../focus/focus_controller.dart';
import 'voice_question_sheet.dart';

/// 学委 Persona 首页
class AssistantHomePage extends ConsumerWidget {
  const AssistantHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(homeExperimentExposureProvider);
    final layout = ref.watch(
      homeVisualProvider.select((settings) => settings.layout),
    );
    if (layout == HomeLayoutVariant.bento) return const BentoHomePage();
    return const _PaperHomePage();
  }
}

/// A 版原有纸感首页；数据与布局保持独立，便于做视觉对照。
class _PaperHomePage extends ConsumerWidget {
  const _PaperHomePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final user = ref.watch(currentUserProvider).value;
    final now = ref.watch(clockProvider);
    final ddlsAsync = ref.watch(todayDdlsProvider);
    final noticeCount = ref.watch(pendingNoticeCountProvider).value ?? 0;
    final sessionsAsync = ref.watch(todaySessionsProvider);
    final ddls = ddlsAsync.value ?? const <Ddl>[];
    final sessions = sessionsAsync.value ?? const <CourseSession>[];
    final pendingDdls = ddls
        .where((item) => item.status == DdlStatus.pending)
        .toList();
    final recordings =
        ref.watch(recordingsProvider).value ?? const <RecordingSummary>[];
    final minutes = ref.watch(minutesListProvider).value ?? const <Minutes>[];
    final pendingNotices =
        ref.watch(pendingNoticesProvider).value ?? const <Notice>[];
    final urgent = pendingDdls.take(3).toList();
    final overdueCount = pendingDdls
        .where((item) => item.isOverdue(now))
        .length;
    final todayCount = sessions.length;
    final loadingDashboard = ddlsAsync.isLoading || sessionsAsync.isLoading;
    final nextAction = buildNextActions(
      now: now,
      todos: ddls,
      pendingNotices: pendingNotices,
      recordings: recordings,
      minutes: minutes,
      todaySessions: sessions,
      limit: 1,
      mutedKinds: ref.watch(
        homeVisualProvider.select((settings) => settings.mutedKinds),
      ),
    ).first;

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: c.blue,
          backgroundColor: c.paperElevated,
          onRefresh: () async {
            ref.invalidate(currentUserProvider);
            ref.invalidate(todayDdlsProvider);
            ref.invalidate(pendingNoticeCountProvider);
            ref.invalidate(pendingNoticesProvider);
            ref.invalidate(todaySessionsProvider);
            ref.invalidate(recordingsProvider);
            ref.invalidate(minutesListProvider);
            await Future.wait<void>(<Future<void>>[
              ref.read(currentUserProvider.future),
              ref.read(todayDdlsProvider.future),
              ref.read(pendingNoticeCountProvider.future),
              ref.read(pendingNoticesProvider.future),
              ref.read(todaySessionsProvider.future),
              ref.read(recordingsProvider.future),
              ref.read(minutesListProvider.future),
            ]);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(
              Gap.page,
              Gap.xs,
              Gap.page,
              Gap.xl,
            ),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _dateLabel(now),
                          style: AppText.caption.copyWith(color: c.pencil),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _greeting(now, user?.nickname),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.title.copyWith(color: c.ink),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Gap.md),
                  CurrentUserAvatar(
                    size: 42,
                    onTap: () => context.push('/profile'),
                    onLongPress: () => showAvatarPickerSheet(context, ref),
                  ),
                ],
              ),
              const SizedBox(height: Gap.lg),
              _TodaySummary(
                courseCount: todayCount,
                pendingCount: pendingDdls.length,
                overdueCount: overdueCount,
                noticeCount: noticeCount,
                onTapCourses: () => context.go('/courses?view=week'),
                onTapTodos: () => context.go('/todos'),
                onTapNotices: () => context.go('/notice'),
              ),
              const SizedBox(height: Gap.md),
              const _ActiveFocusBanner(),
              const SizedBox(height: Gap.sm),
              _AskBar(onTap: () => context.push('/assistant/chat')),
              const SizedBox(height: Gap.md),
              HomeNextActionCard(action: nextAction),
              const SizedBox(height: Gap.lg),
              SectionHeader(title: '常用功能', padding: EdgeInsets.zero),
              Container(
                decoration: BoxDecoration(
                  color: c.paperElevated,
                  borderRadius: Radii.cardBr,
                  border: Border.all(color: c.hairline),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _QuickAction(
                        icon: AppIcons.target,
                        title: '先做什么',
                        onTap: () => _ask(context, '我现在最该先做什么？'),
                      ),
                    ),
                    _QuickDivider(color: c.hairline),
                    Expanded(
                      child: _QuickAction(
                        icon: AppIcons.doc,
                        title: '课堂纪要',
                        onTap: () => context.push('/record/minutes'),
                      ),
                    ),
                    _QuickDivider(color: c.hairline),
                    Expanded(
                      child: _QuickAction(
                        icon: AppIcons.notice,
                        title: '通知',
                        badge: noticeCount,
                        onTap: () => context.go('/notice'),
                      ),
                    ),
                    _QuickDivider(color: c.hairline),
                    Expanded(
                      child: _QuickAction(
                        icon: AppIcons.timetable,
                        title: '课表',
                        onTap: () => context.go('/courses?view=week'),
                      ),
                    ),
                    _QuickDivider(color: c.hairline),
                    Expanded(
                      child: _QuickAction(
                        icon: AppIcons.timer,
                        title: '专注',
                        onTap: () => context.push('/focus'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.lg),
              SectionHeader(
                title: '待办',
                actionLabel: '全部',
                onAction: () => context.go('/todos'),
                padding: EdgeInsets.zero,
              ),
              if (loadingDashboard && urgent.isEmpty)
                const _HomeLoadingCard()
              else if (urgent.isEmpty)
                AppCard(
                  elevated: false,
                  color: c.paperSunken.withValues(alpha: 0.65),
                  child: Text(
                    '暂无待办，今天可以轻松一点。',
                    style: AppText.bodySm.copyWith(color: c.pencil),
                  ),
                )
              else
                for (final ddl in urgent)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.sm),
                    child: AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Gap.lg,
                        vertical: Gap.md,
                      ),
                      onTap: () => context.go('/todos'),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  ddl.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.bodyStrong.copyWith(
                                    color: c.ink,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  ddl.remainingLabel(now),
                                  style: AppText.caption.copyWith(
                                    color: c.pencil,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          LineIcon(
                            AppIcons.chevronRight,
                            size: 17,
                            color: c.pencilFaint,
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  /// 日期与星期使用中文，避免首页只有问候没有时间上下文。
  String _dateLabel(DateTime date) {
    const weekdays = <String>['一', '二', '三', '四', '五', '六', '日'];
    return '${date.month}月${date.day}日 周${weekdays[date.weekday - 1]}';
  }

  /// 根据时间生成自然问候；未加载出昵称时使用“同学”，不显示占位文字。
  String _greeting(DateTime now, String? nickname) {
    final hour = now.hour;
    final period = hour < 6
        ? '夜深了'
        : hour < 11
        ? '早上好'
        : hour < 13
        ? '中午好'
        : hour < 18
        ? '下午好'
        : '晚上好';
    return '$period，${nickname == null || nickname.isEmpty ? '同学' : nickname}';
  }

  /// 携带预设问题进入完整对话页。
  void _ask(BuildContext context, String question) {
    context.push('/assistant/chat?q=${Uri.encodeComponent(question)}');
  }
}

/// 进行中的专注入口；仅在开始或暂停后出现，倒计时独立刷新。
class _ActiveFocusBanner extends ConsumerWidget {
  const _ActiveFocusBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(
      focusControllerProvider.select(
        (state) =>
            state.startedAt != null &&
            state.status != FocusTimerStatus.finished,
      ),
    );
    if (!active) return const SizedBox.shrink();

    final remaining = ref.watch(
      focusControllerProvider.select((state) => state.remainingSec),
    );
    final paused = ref.watch(
      focusControllerProvider.select(
        (state) => state.status == FocusTimerStatus.paused,
      ),
    );
    final minutes = (remaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (remaining % 60).toString().padLeft(2, '0');
    final c = XueweiColors.of(context);

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.md),
      color: c.blueWash.withValues(alpha: 0.6),
      borderColor: c.blue.withValues(alpha: 0.28),
      onTap: () => context.push('/focus'),
      child: Row(
        children: <Widget>[
          LineIcon(AppIcons.timer, size: 19, color: c.blue),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Text(
              paused
                  ? '专注已暂停 · $minutes:$seconds'
                  : '专注进行中 · $minutes:$seconds',
              style: AppText.bodyStrong.copyWith(color: c.blue),
            ),
          ),
          Text('返回', style: AppText.caption.copyWith(color: c.blue)),
          const SizedBox(width: 2),
          LineIcon(AppIcons.chevronRight, size: 15, color: c.blue),
        ],
      ),
    );
  }
}

/// 今日三项核心数据：课程、待办、通知。
class _TodaySummary extends StatelessWidget {
  const _TodaySummary({
    required this.courseCount,
    required this.pendingCount,
    required this.overdueCount,
    required this.noticeCount,
    required this.onTapCourses,
    required this.onTapTodos,
    required this.onTapNotices,
  });

  final int courseCount;
  final int pendingCount;
  final int overdueCount;
  final int noticeCount;
  final VoidCallback onTapCourses;
  final VoidCallback onTapTodos;
  final VoidCallback onTapNotices;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Container(
      decoration: BoxDecoration(color: c.ink, borderRadius: Radii.cardBr),
      padding: const EdgeInsets.symmetric(vertical: Gap.md, horizontal: Gap.sm),
      child: Row(
        children: <Widget>[
          _SummaryItem(
            value: '$courseCount',
            label: '今日课程',
            onTap: onTapCourses,
          ),
          _SummaryDivider(color: c.paper.withValues(alpha: 0.14)),
          _SummaryItem(
            value: '$pendingCount',
            label: overdueCount > 0 ? '待办 · 逾期 $overdueCount' : '待办',
            alert: overdueCount > 0,
            onTap: onTapTodos,
          ),
          _SummaryDivider(color: c.paper.withValues(alpha: 0.14)),
          _SummaryItem(
            value: '$noticeCount',
            label: '待确认通知',
            onTap: onTapNotices,
          ),
        ],
      ),
    );
  }
}

/// 摘要中的单个可点击指标
class _SummaryItem extends StatelessWidget {
  const _SummaryItem({
    required this.value,
    required this.label,
    required this.onTap,
    this.alert = false,
  });

  final String value;
  final String label;
  final bool alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Expanded(
      child: Pressable(
        onTap: onTap,
        enableRipple: false,
        child: Column(
          children: <Widget>[
            Text(
              value,
              style: AppText.metric.copyWith(
                fontSize: 26,
                color: alert ? c.amber : c.paper,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: AppText.caption.copyWith(
                  fontSize: 11.5,
                  color: c.paper.withValues(alpha: 0.62),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 深色摘要卡中的竖向分隔线
class _SummaryDivider extends StatelessWidget {
  const _SummaryDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 30, color: color);
  }
}

/// 全局问答入口，语音作为次要圆形按钮，避免抢占首页视觉中心。
class _AskBar extends StatelessWidget {
  const _AskBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Pressable(
            onTap: onTap,
            borderRadius: Radii.pillBr,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
              decoration: BoxDecoration(
                color: c.paperElevated,
                borderRadius: Radii.pillBr,
                border: Border.all(color: c.hairline),
              ),
              child: Row(
                children: <Widget>[
                  LineIcon(AppIcons.sparkle, size: 18, color: c.blue),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: Text(
                      '问问学委',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySm.copyWith(color: c.pencil),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: Gap.sm),
        Pressable(
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: c.paperElevated,
            showDragHandle: true,
            builder: (_) => VoiceQuestionSheet(
              onQuestion: (question) => context.push(
                '/assistant/chat?q=${Uri.encodeComponent(question)}',
              ),
            ),
          ),
          borderRadius: Radii.pillBr,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle),
            child: LineIcon(AppIcons.record, size: 20, color: c.amber),
          ),
        ),
      ],
    );
  }
}

/// 首页最近待办的加载占位，避免请求未返回时误显示“没有待办”。
class _HomeLoadingCard extends StatelessWidget {
  const _HomeLoadingCard();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      elevated: false,
      color: XueweiColors.of(context).paperSunken.withValues(alpha: 0.65),
      child: Row(
        children: <Widget>[
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: Gap.md),
          Text(
            '正在加载待办…',
            style: AppText.bodySm.copyWith(
              color: XueweiColors.of(context).pencil,
            ),
          ),
        ],
      ),
    );
  }
}

/// 首页快捷能力：四列轻量入口，高度随系统字体自然增长。
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Pressable(
      onTap: onTap,
      borderRadius: Radii.controlBr,
      child: SizedBox(
        height: 72,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                LineIcon(icon, size: 20, color: c.pencil),
                if (badge > 0)
                  Positioned(
                    right: -9,
                    top: -6,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 15),
                      height: 15,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: c.red,
                        borderRadius: Radii.pillBr,
                        border: Border.all(color: c.paperElevated, width: 1.5),
                      ),
                      child: Center(
                        child: Text(
                          '$badge',
                          style: AppText.label.copyWith(
                            color: Colors.white,
                            fontSize: 8.5,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(
                color: c.inkSoft,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 快捷入口之间的竖向分隔线。
class _QuickDivider extends StatelessWidget {
  const _QuickDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 28, color: color);
  }
}
