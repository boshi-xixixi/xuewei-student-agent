/// 学委 · 按钮
///
/// 带按压回弹与涟漪反馈。涟漪从手指落点扩散，替代 Material 默认水波。
library;

import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/app_typography.dart';

/// 按压 + 涟漪 + 回弹
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
    this.pressedScale = 0.96,
    this.rippleColor,
    this.enableRipple = true,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? borderRadius;
  final double pressedScale;
  final Color? rippleColor;
  final bool enableRipple;
  final HitTestBehavior behavior;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with TickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: Motion.instant,
    reverseDuration: Motion.base,
    value: 0,
  );

  late final Animation<double> _scale = Tween<double>(
    begin: 1,
    end: widget.pressedScale,
  ).animate(CurvedAnimation(parent: _press, curve: Curves2.out));

  Offset _origin = Offset.zero;
  bool _rippleVisible = false;
  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: Motion.slow,
  );

  @override
  void dispose() {
    _press.dispose();
    _ripple.dispose();
    super.dispose();
  }

  void _handleDown(TapDownDetails details) {
    if (widget.onTap == null && widget.onLongPress == null) return;
    _origin = details.localPosition;
    if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _press.forward();
    }
  }

  void _handleUp(TapUpDetails details) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduceMotion) _press.reverse();
    if (widget.enableRipple && !reduceMotion) {
      setState(() => _rippleVisible = true);
      _ripple.forward(from: 0).whenComplete(() {
        if (mounted) setState(() => _rippleVisible = false);
      });
    }
    widget.onTap?.call();
  }

  void _handleCancel() {
    if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _press.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final radius = widget.borderRadius ?? Radii.cardBr;

    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: _handleDown,
      onTapUp: _handleUp,
      onTapCancel: _handleCancel,
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[_press, _ripple]),
        builder: (context, child) {
          return Transform.scale(scale: _scale.value, child: child);
        },
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            // 保留父级紧宽度：Expanded 内的卡片/统计项才能真正撑满并居中，
            // 同时不会把 mainAxisSize.min 的小按钮强制拉成全宽。
            fit: StackFit.passthrough,
            children: <Widget>[
              widget.child,
              if (_rippleVisible)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _RipplePainter(
                        progress: _ripple.value,
                        origin: _origin,
                        color: widget.rippleColor ?? c.ink,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 涟漪绘制：圆形从落点扩散并淡出
class _RipplePainter extends CustomPainter {
  const _RipplePainter({
    required this.progress,
    required this.origin,
    required this.color,
  });

  final double progress;
  final Offset origin;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final maxRadius = (Offset(size.width, size.height) - origin).distance;
    final radius = maxRadius * Curves2.out.transform(progress);
    final opacity = 0.16 * (1 - progress);
    if (opacity <= 0) return;
    canvas.drawCircle(
      origin,
      radius,
      Paint()..color = color.withValues(alpha: opacity),
    );
  }

  @override
  bool shouldRepaint(_RipplePainter old) =>
      old.progress != progress || old.origin != origin;
}

/// 主按钮：钢笔蓝底 + 品牌色柔和投影
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.trailingIcon,
    this.loading = false,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final enabled = onTap != null && !loading;
    final spinnerColor = enabled ? c.onBlue : c.pencil;

    final content = AnimatedContainer(
      duration: Motion.fast,
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
      decoration: BoxDecoration(
        borderRadius: Radii.buttonBr,
        color: enabled ? c.blue : c.paperSunken,
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (loading)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(spinnerColor),
              ),
            )
          else if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: Gap.sm),
              child: LineIcon(
                icon!,
                size: IconSize.md,
                color: enabled ? c.onBlue : c.pencilFaint,
              ),
            ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.bodyStrong.copyWith(
                color: enabled ? c.onBlue : c.pencilFaint,
              ),
            ),
          ),
          if (trailingIcon != null && !loading)
            Padding(
              padding: const EdgeInsets.only(left: Gap.sm),
              child: LineIcon(
                trailingIcon!,
                size: IconSize.md,
                color: enabled ? c.onBlue : c.pencilFaint,
              ),
            ),
        ],
      ),
    );

    return Pressable(
      onTap: enabled ? onTap : null,
      borderRadius: Radii.buttonBr,
      rippleColor: Colors.white,
      child: Semantics(button: true, label: label, child: content),
    );
  }
}

/// 次按钮：描边
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.expand = true,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool expand;

  /// 提交中的轻量加载状态；为 true 时禁止重复点击。
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final enabled = onTap != null && !loading;

    return Pressable(
      onTap: enabled ? onTap : null,
      borderRadius: Radii.buttonBr,
      child: Opacity(
        opacity: enabled ? 1 : 0.62,
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
          decoration: BoxDecoration(
            color: c.paperElevated,
            borderRadius: Radii.buttonBr,
            border: Border.all(color: c.hairlineStrong, width: 1),
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (loading)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.blue,
                  ),
                )
              else if (icon != null)
                Padding(
                  padding: const EdgeInsets.only(right: Gap.sm),
                  child: LineIcon(icon!, size: IconSize.md, color: c.ink),
                ),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong.copyWith(color: c.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 文字按钮
class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final tint = color ?? c.blue;

    return Pressable(
      onTap: onTap,
      borderRadius: Radii.controlBr,
      rippleColor: tint,
      pressedScale: 0.97,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.md,
          vertical: Gap.sm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              LineIcon(icon!, size: IconSize.sm, color: tint),
              const SizedBox(width: Gap.xs),
            ],
            Text(
              label,
              style: AppText.bodySm.copyWith(
                color: tint,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 圆形图标按钮
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.size = 40,
    this.iconSize = IconSize.md,
    this.background,
    this.foreground,
    this.border,
    this.semanticLabel,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final Color? background;
  final Color? foreground;
  final Color? border;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    // 视觉尺寸可以是 40，但触控区域至少 48，符合 Android 可访问性要求。
    final touchSize = size < 48 ? 48.0 : size;

    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(touchSize),
      pressedScale: 0.92,
      child: SizedBox(
        width: touchSize,
        height: touchSize,
        child: Center(
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: background ?? c.paperElevated,
              shape: BoxShape.circle,
              border: border == null
                  ? null
                  : Border.all(color: border!, width: 1),
            ),
            child: Center(
              child: LineIcon(icon, size: iconSize, color: foreground ?? c.ink),
            ),
          ),
        ),
      ),
    );
  }
}
