/// 首页 B 版：Bento 模块化布局。
///
/// 与 A 版共用真实 Provider 和路由，只改变信息组织与少量视觉强调。
/// 不展示没有数据来源的专注分数、掌握度或虚假完成率。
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
import '../../domain/models.dart';
import '../../domain/repositories.dart';
import '../focus/focus_controller.dart';
import 'home_next_action_card.dart';
import 'next_actions.dart';
import 'voice_question_sheet.dart';

/// Bento 首页。
class BentoHomePage extends ConsumerWidget {
  const BentoHomePage({super.key});

  /// 刷新首页真实数据；复习队列由独立 Provider 自行刷新。
  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(currentUserProvider);
    ref.invalidate(todayDdlsProvider);
    ref.invalidate(pendingNoticeCountProvider);
    ref.invalidate(pendingNoticesProvider);
    ref.invalidate(todaySessionsProvider);
    ref.invalidate(recordingsProvider);
    ref.invalidate(minutesListProvider);
    ref.invalidate(reviewQueueProvider(null));
    await Future.wait<void>(<Future<void>>[
      ref.read(currentUserProvider.future),
      ref.read(todayDdlsProvider.future),
      ref.read(pendingNoticeCountProvider.future),
      ref.read(pendingNoticesProvider.future),
      ref.read(todaySessionsProvider.future),
      ref.read(recordingsProvider.future),
      ref.read(minutesListProvider.future),
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final user = ref.watch(currentUserProvider).value;
    final now = ref.watch(clockProvider);
    final ddls = ref.watch(todayDdlsProvider).value ?? const <Ddl>[];
    final sessions =
        ref.watch(todaySessionsProvider).value ?? const <CourseSession>[];
    final notices = ref.watch(pendingNoticesProvider).value ?? const <Notice>[];
    final recordings =
        ref.watch(recordingsProvider).value ?? const <RecordingSummary>[];
    final minutes = ref.watch(minutesListProvider).value ?? const <Minutes>[];
    final noticeCount = ref.watch(pendingNoticeCountProvider).value ?? 0;
    final pending = ddls
        .where((item) => item.status == DdlStatus.pending)
        .toList();
    final overdue = pending.where((item) => item.isOverdue(now)).length;
    final next = buildNextActions(
      now: now,
      todos: ddls,
      pendingNotices: notices,
      recordings: recordings,
      minutes: minutes,
      todaySessions: sessions,
      limit: 1,
      mutedKinds: ref.watch(
        homeVisualProvider.select((settings) => settings.mutedKinds),
      ),
    ).first;
    final visual = ref.watch(homeVisualProvider);
    final review = ref.watch(reviewQueueProvider(null)).value;
    final focusMinutes = ref.watch(todayFocusSecondsProvider) ~/ 60;

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: c.blue,
          backgroundColor: c.paperElevated,
          onRefresh: () => _refresh(ref),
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
                          '${now.month}月${now.day}日 · 你的学习工作台',
                          style: AppText.caption.copyWith(color: c.pencil),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _greeting(now, user?.nickname),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.title.copyWith(color: c.ink),
                        ),
                      ],
                    ),
                  ),
                  CurrentUserAvatar(
                    size: 42,
                    onTap: () => context.push('/profile'),
                    onLongPress: () => showAvatarPickerSheet(context, ref),
                  ),
                ],
              ),
              const SizedBox(height: Gap.lg),
              _AskBar(onTap: () => context.push('/assistant/chat')),
              const SizedBox(height: Gap.md),
              HomeNextActionCard(
                action: next,
                emphasis: true,
                marker: visual.markerEmphasis,
              ),
              const SizedBox(height: Gap.md),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: _MetricTile(
                        icon: AppIcons.timetable,
                        label: '今日课程',
                        value: '${sessions.length}',
                        detail: sessions.isEmpty ? '今天没有课次' : '查看课表',
                        onTap: () => context.go('/courses?view=week'),
                      ),
                    ),
                    const SizedBox(width: Gap.md),
                    Expanded(
                      child: _MetricTile(
                        icon: AppIcons.circleCheck,
                        label: '待办',
                        value: '${pending.length}',
                        detail: overdue > 0 ? '$overdue 项已逾期' : '暂无逾期',
                        alert: overdue > 0,
                        onTap: () => context.go('/todos'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.md),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: _MetricTile(
                        icon: AppIcons.book,
                        label: '今日复习',
                        value: review == null ? '—' : '${review.totalDue}',
                        detail: '到期卡片',
                        onTap: () => context.push('/review'),
                      ),
                    ),
                    const SizedBox(width: Gap.md),
                    Expanded(
                      child: _MetricTile(
                        icon: AppIcons.timer,
                        label: '今日专注',
                        value: '$focusMinutes',
                        unit: '分钟',
                        detail: '本机累计',
                        onTap: () => context.push('/focus'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.md),
              _WideActionCard(
                icon: AppIcons.listChecks,
                title: '今晚计划',
                marker: visual.markerEmphasis,
                subtitle: '按截止时间、优先级和预计耗时安排',
                onTap: () => context.push('/study/tonight'),
              ),
              const SizedBox(height: Gap.md),
              _TodoPreview(
                todos: pending.take(3).toList(),
                now: now,
                onAll: () => context.go('/todos'),
                onTap: () => context.go('/todos'),
              ),
              const SizedBox(height: Gap.md),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _SmallAction(
                      icon: AppIcons.doc,
                      label: '课堂纪要',
                      onTap: () => context.push('/record/minutes'),
                    ),
                  ),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: _SmallAction(
                      icon: AppIcons.notice,
                      label: '通知',
                      badge: noticeCount,
                      onTap: () => context.go('/notice'),
                    ),
                  ),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: _SmallAction(
                      icon: AppIcons.files,
                      label: '文件工具',
                      onTap: () => context.push('/file-tools'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 按时段生成问候，避免出现与当前时间不符的文案。
  String _greeting(DateTime now, String? nickname) {
    final period = now.hour < 6
        ? '夜深了'
        : now.hour < 11
        ? '早上好'
        : now.hour < 13
        ? '中午好'
        : now.hour < 18
        ? '下午好'
        : '晚上好';
    return '$period，${nickname == null || nickname.isEmpty ? '同学' : nickname}';
  }
}

/// B 版问答入口；语音操作保持独立，避免误触。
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
            borderRadius: Radii.controlBr,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
              decoration: BoxDecoration(
                color: c.paperElevated,
                borderRadius: Radii.controlBr,
                border: Border.all(color: c.hairlineStrong),
              ),
              child: Row(
                children: <Widget>[
                  LineIcon(AppIcons.sparkle, size: 18, color: c.blue),
                  const SizedBox(width: Gap.md),
                  Text('问问学委', style: AppText.bodySm.copyWith(color: c.pencil)),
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
          borderRadius: Radii.controlBr,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: c.ink,
              borderRadius: Radii.controlBr,
            ),
            child: LineIcon(AppIcons.record, size: 20, color: c.amber),
          ),
        ),
      ],
    );
  }
}

/// 两列指标格；高度由内容决定，系统字体放大时不会被裁切。
class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    required this.onTap,
    this.unit,
    this.alert = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final String? unit;
  final bool alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      onTap: onTap,
      radius: Radii.cardBr,
      padding: const EdgeInsets.all(Gap.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              LineIcon(icon, size: 18, color: alert ? c.red : c.blue),
              const SizedBox(width: Gap.xs),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: AppText.metric.copyWith(
                      fontSize: 32,
                      color: alert ? c.red : c.ink,
                    ),
                  ),
                ),
              ),
              if (unit != null) ...<Widget>[
                const SizedBox(width: 3),
                Text(unit!, style: AppText.caption.copyWith(color: c.pencil)),
              ],
            ],
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(color: alert ? c.red : c.pencil),
          ),
        ],
      ),
    );
  }
}

/// 横向功能格，用于今晚计划。
class _WideActionCard extends StatelessWidget {
  const _WideActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.marker,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool marker;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Gap.lg),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: c.amberWash,
              borderRadius: Radii.controlBr,
            ),
            child: LineIcon(icon, size: 20, color: c.ink),
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _MarkerText(
                  title,
                  marker: marker,
                  color: c.ink,
                  highlight: c.amber,
                  style: AppText.bodyStrong,
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ],
            ),
          ),
          LineIcon(AppIcons.chevronRight, size: 18, color: c.pencil),
        ],
      ),
    );
  }
}

/// 待办预览格，最多三条，完整列表仍在待办 Tab。
class _TodoPreview extends StatelessWidget {
  const _TodoPreview({
    required this.todos,
    required this.now,
    required this.onAll,
    required this.onTap,
  });

  final List<Ddl> todos;
  final DateTime now;
  final VoidCallback onAll;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      padding: const EdgeInsets.all(Gap.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text('最近待办', style: AppText.bodyStrong)),
              GhostButton(label: '全部', onTap: onAll),
            ],
          ),
          if (todos.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.md),
              child: Text(
                '暂无待办，今天可以轻松一点。',
                style: AppText.bodySm.copyWith(color: c.pencil),
              ),
            )
          else
            for (final ddl in todos)
              Pressable(
                onTap: onTap,
                borderRadius: Radii.controlBr,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Gap.sm),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: ddl.isOverdue(now) ? c.red : c.blue,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: Gap.md),
                      Expanded(
                        child: Text(
                          ddl.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodySm.copyWith(color: c.inkSoft),
                        ),
                      ),
                      const SizedBox(width: Gap.sm),
                      Text(
                        ddl.remainingLabel(now),
                        style: AppText.caption.copyWith(
                          color: ddl.isOverdue(now) ? c.red : c.pencil,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// 三个次要功能入口。
class _SmallAction extends StatelessWidget {
  const _SmallAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: Gap.md, horizontal: Gap.sm),
      child: Column(
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              LineIcon(icon, size: 20, color: c.pencil),
              if (badge > 0)
                Positioned(
                  right: -10,
                  top: -6,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 15),
                    height: 15,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: c.red,
                      borderRadius: Radii.pillBr,
                    ),
                    child: Center(
                      child: Text(
                        '$badge',
                        style: AppText.label.copyWith(
                          color: Colors.white,
                          fontSize: 8,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Gap.xs),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(color: c.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// 少量荧光笔强调：只铺一道底色，不改变文字和布局。
class _MarkerText extends StatelessWidget {
  const _MarkerText(
    this.text, {
    required this.marker,
    required this.color,
    required this.highlight,
    required this.style,
  });

  final String text;
  final bool marker;
  final Color color;
  final Color highlight;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (!marker) return Text(text, style: style.copyWith(color: color));
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          bottom: 1,
          height: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: highlight.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Text(text, style: style.copyWith(color: color)),
      ],
    );
  }
}
