/// 常用手势组件：横向滑动返回/前进，以及列表项滑动操作。
library;

import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/app_typography.dart';

/// 主 Tab 横向滑动切换。
///
/// 只响应水平位移明显大于垂直位移的手势，避免和页面上下滚动抢手势。
class TabSwipeScope extends StatelessWidget {
  const TabSwipeScope({
    super.key,
    required this.child,
    required this.onPrevious,
    required this.onNext,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity <= -260 && onNext != null) {
          onNext!();
        } else if (velocity >= 260 && onPrevious != null) {
          onPrevious!();
        }
      },
      child: child,
    );
  }
}

/// 课表左右滑切周；在边界时不触发回调。
class WeekSwipeScope extends StatelessWidget {
  const WeekSwipeScope({
    super.key,
    required this.child,
    required this.onPreviousWeek,
    required this.onNextWeek,
  });

  final Widget child;
  final VoidCallback? onPreviousWeek;
  final VoidCallback? onNextWeek;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity <= -320 && onNextWeek != null) {
          onNextWeek!();
        } else if (velocity >= 320 && onPreviousWeek != null) {
          onPreviousWeek!();
        }
      },
      child: child,
    );
  }
}

/// 列表项背后的滑动操作。
///
/// 向右滑显示「完成/恢复」，向左滑显示「删除」。
/// 阈值触发后立即执行，并在操作前收起卡片，避免卡片停在半开状态。
class SwipeActionTile extends StatefulWidget {
  const SwipeActionTile({
    super.key,
    required this.child,
    required this.onPrimary,
    required this.onDestructive,
    required this.primaryLabel,
    this.destructiveLabel = '删除',
    this.primaryIcon = AppIcons.check,
    this.destructiveIcon = AppIcons.trash,
    this.primaryColor,
  });

  final Widget child;
  final Future<void> Function() onPrimary;
  final Future<void> Function() onDestructive;
  final String primaryLabel;
  final String destructiveLabel;
  final IconData primaryIcon;
  final IconData destructiveIcon;
  final Color? primaryColor;

  @override
  State<SwipeActionTile> createState() => _SwipeActionTileState();
}

class _SwipeActionTileState extends State<SwipeActionTile> {
  /// 卡片横向偏移；正数露出左侧主操作，负数露出右侧删除。
  double _offset = 0;
  bool _busy = false;
  bool _dragging = false;

  static const double _actionWidth = 84;
  static const double _trigger = 56;

  /// 开始拖动时关闭补间动画，让卡片紧跟手指。
  void _onDragStart(DragStartDetails details) {
    if (_busy) return;
    setState(() => _dragging = true);
  }

  /// 根据拖动增量更新偏移，并限制在两个操作位之间。
  void _onDragUpdate(DragUpdateDetails details) {
    if (_busy) return;
    setState(() {
      _offset = (_offset + details.delta.dx).clamp(-_actionWidth, _actionWidth);
    });
  }

  /// 手势被系统取消时，让卡片回到原位。
  void _onDragCancel() {
    if (_busy) return;
    setState(() {
      _dragging = false;
      _offset = 0;
    });
  }

  /// 松手时吸附到关闭或展开位置；滑过阈值则直接执行对应操作。
  Future<void> _onDragEnd(DragEndDetails details) async {
    if (_busy) return;
    setState(() => _dragging = false);
    final velocity = details.primaryVelocity ?? 0;
    if (_offset >= _trigger || velocity > 700) {
      await _run(widget.onPrimary);
    } else if (_offset <= -_trigger || velocity < -700) {
      await _run(widget.onDestructive);
    } else {
      _settle(0);
    }
  }

  /// 执行操作前先复位，避免异步刷新后仍保留偏移。
  Future<void> _run(Future<void> Function() action) async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _offset = 0;
    });
    try {
      await action();
    } finally {
      if (mounted) _busy = false;
    }
  }

  /// 用短动画把卡片吸附到指定位置。
  void _settle(double target) {
    setState(() => _offset = target);
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final primary = widget.primaryColor ?? c.green;

    return ClipRRect(
      borderRadius: Radii.cardBr,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned.fill(
            child: Row(
              children: <Widget>[
                _ActionBackground(
                  label: widget.primaryLabel,
                  icon: widget.primaryIcon,
                  color: primary,
                  alignment: Alignment.centerLeft,
                  visible: _offset > 8,
                ),
                const Spacer(),
                _ActionBackground(
                  label: widget.destructiveLabel,
                  icon: widget.destructiveIcon,
                  color: c.red,
                  alignment: Alignment.centerRight,
                  visible: _offset < -8,
                ),
              ],
            ),
          ),
          AnimatedContainer(
            duration: _dragging
                ? Duration.zero
                : const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(_offset, 0, 0),
            child: GestureDetector(
              onHorizontalDragStart: _onDragStart,
              onHorizontalDragUpdate: _onDragUpdate,
              onHorizontalDragEnd: _onDragEnd,
              onHorizontalDragCancel: _onDragCancel,
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

/// 滑动操作的背景色块与文字。
class _ActionBackground extends StatelessWidget {
  const _ActionBackground({
    required this.label,
    required this.icon,
    required this.color,
    required this.alignment,
    required this.visible,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Alignment alignment;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 120),
      opacity: visible ? 1 : 0,
      child: Container(
        width: 84,
        alignment: alignment,
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
        color: color,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            LineIcon(icon, color: Colors.white, size: IconSize.md),
            const SizedBox(height: 4),
            Text(
              label,
              style: AppText.label.copyWith(color: Colors.white, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
