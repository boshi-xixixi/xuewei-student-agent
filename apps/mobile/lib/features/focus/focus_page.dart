/// 传统专注番茄钟：圆盘倒计时、开始/暂停、专注与短休息切换。
///
/// 第一版保持克制的纸感视觉，不做种树、宠物或排行榜；
/// 后续若有更合适的视觉参考，只替换本页表现层，计时规则可继续复用。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_scaffold.dart';
import 'focus_controller.dart';

/// 专注页
class FocusPage extends ConsumerStatefulWidget {
  const FocusPage({
    super.key,
    this.taskTitle,
    this.taskId,
    this.subtaskId,
    this.planItemId,
  });

  /// 从待办进入时携带的任务标题。
  final String? taskTitle;

  /// 关联的 DDL ID，用于云端专注记录。
  final String? taskId;

  /// 关联子任务 ID。
  final String? subtaskId;

  /// 关联学习计划项 ID。
  final String? planItemId;

  @override
  ConsumerState<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends ConsumerState<FocusPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(focusControllerProvider.notifier)
          .attachTask(
            widget.taskTitle,
            taskId: widget.taskId,
            subtaskId: widget.subtaskId,
            planItemId: widget.planItemId,
          );
    });
  }

  /// 将秒数格式化为 mm:ss，超过一小时时使用 h:mm:ss。
  String _timeLabel(int seconds) {
    final safe = seconds.clamp(0, 86400);
    final hours = safe ~/ 3600;
    final minutes = (safe % 3600) ~/ 60;
    final remain = safe % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = remain.toString().padLeft(2, '0');
    return hours == 0 ? '$mm:$ss' : '$hours:$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final state = ref.watch(focusControllerProvider);
    final controller = ref.read(focusControllerProvider.notifier);
    final todaySeconds = ref.watch(todayFocusSecondsProvider);
    final isFocus = state.phase == FocusPhase.focus;
    final isRunning = state.status == FocusTimerStatus.running;
    final isFinished = state.status == FocusTimerStatus.finished;
    final canEditDuration = state.status == FocusTimerStatus.idle && !isRunning;

    final primaryLabel = switch (state.status) {
      FocusTimerStatus.running => '暂停一下',
      FocusTimerStatus.paused => '继续专注',
      FocusTimerStatus.finished =>
        isFocus ? '开始 ${state.restMinutes} 分钟休息' : '开始下一轮专注',
      FocusTimerStatus.idle => isFocus ? '开始专注' : '开始休息',
    };

    /// 主按钮统一处理开始、暂停和阶段完成后的下一步。
    void onPrimary() {
      if (isRunning) {
        controller.pause();
        return;
      }
      if (isFinished) {
        final nextPhase = isFocus ? FocusPhase.rest : FocusPhase.focus;
        unawaited(
          controller.switchPhase(nextPhase).then((_) => controller.start()),
        );
        return;
      }
      controller.start();
    }

    return DetailScaffold(
      title: '专注',
      subtitle: state.taskTitle ?? '只专注眼前这一件事',
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          children: <Widget>[
            const SizedBox(height: Gap.sm),
            _PhaseSwitch(
              phase: state.phase,
              enabled: !isRunning,
              onChanged: controller.switchPhase,
            ),
            const SizedBox(height: Gap.xxxl),
            _TimerRing(
              progress: state.progress,
              isRest: !isFocus,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  LineIcon(
                    isFocus ? AppIcons.timer : AppIcons.coffee,
                    size: 22,
                    color: isFocus ? c.blue : c.pencil,
                  ),
                  const SizedBox(height: Gap.sm),
                  Text(
                    _timeLabel(state.remainingSec),
                    style: AppText.mono.copyWith(
                      fontSize: 50,
                      height: 1.05,
                      color: c.ink,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  const SizedBox(height: Gap.sm),
                  Text(switch (state.status) {
                    FocusTimerStatus.running => isFocus ? '正在专注' : '休息一下',
                    FocusTimerStatus.paused => '已暂停',
                    FocusTimerStatus.finished => '这一轮完成了',
                    FocusTimerStatus.idle => isFocus ? '准备开始' : '准备休息',
                  }, style: AppText.caption.copyWith(color: c.pencil)),
                ],
              ),
            ),
            const SizedBox(height: Gap.xxxl),
            PrimaryButton(
              label: primaryLabel,
              icon: isRunning ? AppIcons.pause : AppIcons.play,
              onTap: onPrimary,
            ),
            if (state.startedAt != null && !isFinished) ...<Widget>[
              const SizedBox(height: Gap.md),
              SecondaryButton(
                label: '结束并保存本次',
                icon: AppIcons.check,
                onTap: () async {
                  await controller.stopAndRecord();
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('本次专注已保存到本机')));
                  }
                },
              ),
            ],
            if (isFinished) ...<Widget>[
              const SizedBox(height: Gap.md),
              GhostButton(
                label: '结束并保存本次',
                icon: AppIcons.check,
                color: c.pencil,
                onTap: () async {
                  await controller.stopAndRecord();
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('本次专注已保存到本机')));
                  }
                },
              ),
            ],
            if (state.startedAt != null) ...<Widget>[
              const SizedBox(height: Gap.sm),
              Text(
                state.cloudSyncFailed
                    ? '云端同步失败，本次记录仍保存在本机'
                    : state.cloudSessionId != null
                    ? '专注记录已同步'
                    : state.cloudSyncing
                    ? '正在同步专注记录…'
                    : '记录仅保存在本机',
                style: AppText.caption.copyWith(
                  color: state.cloudSyncFailed ? c.amber : c.pencil,
                ),
              ),
            ],
            const SizedBox(height: Gap.xl),
            AppCard(
              elevated: false,
              color: c.paperSunken.withValues(alpha: 0.55),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: _Stat(
                      value: '${todaySeconds ~/ 60}',
                      unit: '分钟',
                      label: '今日专注',
                    ),
                  ),
                  Container(width: 1, height: 34, color: c.hairline),
                  Expanded(
                    child: _Stat(
                      value: '${state.focusMinutes}',
                      unit: '分钟',
                      label: '默认专注时长',
                    ),
                  ),
                ],
              ),
            ),
            if (canEditDuration && isFocus) ...<Widget>[
              const SizedBox(height: Gap.xl),
              Text('专注时长', style: AppText.caption.copyWith(color: c.pencil)),
              const SizedBox(height: Gap.sm),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: Gap.sm,
                children: <int>[15, 25, 45, 60].map((minutes) {
                  final selected = state.focusMinutes == minutes;
                  return _DurationChip(
                    label: '$minutes 分钟',
                    selected: selected,
                    onTap: () => controller.setDurations(focusMinutes: minutes),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 专注 / 休息分段选择。
class _PhaseSwitch extends StatelessWidget {
  const _PhaseSwitch({
    required this.phase,
    required this.enabled,
    required this.onChanged,
  });

  final FocusPhase phase;
  final bool enabled;
  final ValueChanged<FocusPhase> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.paperSunken,
        borderRadius: Radii.pillBr,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _PhaseTab(
            label: '专注',
            selected: phase == FocusPhase.focus,
            onTap: enabled ? () => onChanged(FocusPhase.focus) : null,
          ),
          _PhaseTab(
            label: '休息',
            selected: phase == FocusPhase.rest,
            onTap: enabled ? () => onChanged(FocusPhase.rest) : null,
          ),
        ],
      ),
    );
  }
}

/// 分段选择中的单项。
class _PhaseTab extends StatelessWidget {
  const _PhaseTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Pressable(
      onTap: onTap,
      enableRipple: false,
      child: AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.symmetric(horizontal: Gap.xl, vertical: 9),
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
    );
  }
}

/// 圆盘进度与中心内容。
class _TimerRing extends StatelessWidget {
  const _TimerRing({
    required this.progress,
    required this.isRest,
    required this.child,
  });

  final double progress;
  final bool isRest;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final color = isRest ? c.green : c.blue;
    return SizedBox(
      width: 264,
      height: 264,
      child: CustomPaint(
        painter: _RingPainter(
          progress: progress,
          trackColor: c.paperSunken,
          progressColor: color,
        ),
        child: Center(child: child),
      ),
    );
  }
}

/// 绘制细圆进度；只重绘圆环，不触发布局变化。
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 8;
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7;
    final arc = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, track);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -1.57079632679,
      6.28318530718 * progress.clamp(0, 1),
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progressColor != progressColor;
  }
}

/// 今日专注统计项。
class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.unit, required this.label});

  final String value;
  final String unit;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Column(
      children: <Widget>[
        Text.rich(
          TextSpan(
            text: value,
            style: AppText.metric.copyWith(fontSize: 25, color: c.ink),
            children: <InlineSpan>[
              TextSpan(
                text: ' $unit',
                style: AppText.caption.copyWith(color: c.pencil),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: AppText.caption.copyWith(color: c.pencil)),
      ],
    );
  }
}

/// 专注时长快捷选项。
class _DurationChip extends StatelessWidget {
  const _DurationChip({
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
    return Pressable(
      onTap: onTap,
      enableRipple: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Gap.md, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.blueWash : c.paperElevated,
          borderRadius: Radii.pillBr,
          border: Border.all(color: selected ? c.blue : c.hairline),
        ),
        child: Text(
          label,
          style: AppText.caption.copyWith(
            color: selected ? c.blue : c.pencil,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
