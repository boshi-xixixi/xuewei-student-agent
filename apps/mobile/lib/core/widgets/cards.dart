/// 学委 · 卡片、标签、分割线等基础容器
library;

import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/app_typography.dart';
import 'brand_avatar.dart';
import 'buttons.dart';

/// 卡片：白底 + 极细描边 + 多层淡阴影
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Gap.lg),
    this.onTap,
    this.color,
    this.borderColor,
    this.borderWidth = 1,
    this.radius,
    this.elevated = true,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final double borderWidth;
  final BorderRadius? radius;
  final bool elevated;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final br = radius ?? Radii.cardBr;

    final content = AnimatedContainer(
      duration: Motion.fast,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.paperElevated,
        borderRadius: br,
        border: Border.all(
          color: borderColor ?? c.hairline,
          width: borderWidth,
        ),
        boxShadow: elevated
            ? Shadows.cardFor(Theme.of(context).brightness, c.ink)
            : null,
      ),
      child: child,
    );

    if (onTap == null) {
      return margin == null
          ? content
          : Padding(padding: margin!, child: content);
    }

    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Pressable(onTap: onTap, borderRadius: br, child: content),
    );
  }
}

/// 标签语义色
enum TagTone { neutral, blue, amber, red, green }

/// 标签
class AppTag extends StatelessWidget {
  const AppTag(
    this.label, {
    super.key,
    this.tone = TagTone.neutral,
    this.icon,
    this.filled = false,
  });

  final String label;
  final TagTone tone;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    final (Color fg, Color bg) = switch (tone) {
      TagTone.neutral => (c.pencil, c.paperSunken.withValues(alpha: 0.72)),
      TagTone.blue => (c.blue, c.blueWash.withValues(alpha: 0.72)),
      TagTone.amber => (const Color(0xFF6F5200), c.amberWash),
      TagTone.red => (c.red, c.redWash.withValues(alpha: 0.8)),
      TagTone.green => (c.green, c.greenWash.withValues(alpha: 0.8)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: filled ? fg : bg,
        borderRadius: Radii.tagBr,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            LineIcon(
              icon!,
              size: 11,
              color: filled ? c.paperElevated : fg,
              strokeWidth: 2,
            ),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: AppText.label.copyWith(color: filled ? c.paperElevated : fg),
          ),
        ],
      ),
    );
  }
}

/// 区块标题：小标题 + 可选右侧动作
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.count,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.sm),
  });

  final String title;
  final int? count;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: padding,
      child: Row(
        children: <Widget>[
          Text(
            title,
            style: AppText.caption.copyWith(
              color: c.pencil,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
          if (count != null) ...<Widget>[
            const SizedBox(width: Gap.xs),
            Text(
              '$count',
              style: AppText.mono.copyWith(fontSize: 11, color: c.pencilFaint),
            ),
          ],
          const Spacer(),
          if (actionLabel != null)
            GhostButton(label: actionLabel!, onTap: onAction),
        ],
      ),
    );
  }
}

/// 荧光笔高亮文字
///
/// 产品最核心的视觉母题：主动提醒不是通知横幅，是一道荧光笔。
/// [progress] 为 0→1 时从左到右划入。
class HighlighterText extends StatelessWidget {
  const HighlighterText({
    super.key,
    required this.text,
    this.style,
    this.progress = 1,
    this.color,
    this.padding = const EdgeInsets.symmetric(horizontal: 3),
  });

  final String text;
  final TextStyle? style;
  final double progress;
  final Color? color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final t = progress.clamp(0.0, 1.0);

    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: Padding(
            padding: padding,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: Curves2.out.transform(t),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color ?? c.amber,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: padding,
          child: Text(text, style: style),
        ),
      ],
    );
  }
}

/// 空状态
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.description,
    this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? description;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.xxxl,
          vertical: Gap.xxl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: c.paperSunken,
                borderRadius: Radii.cardBr,
              ),
              child: Center(
                child: LineIcon(
                  icon ?? AppIcons.sparkle,
                  size: IconSize.lg,
                  color: c.pencil,
                ),
              ),
            ),
            const SizedBox(height: Gap.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppText.cardTitle.copyWith(color: c.ink),
            ),
            if (description != null) ...<Widget>[
              const SizedBox(height: Gap.sm),
              Text(
                description!,
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.pencil),
              ),
            ],
            if (actionLabel != null) ...<Widget>[
              const SizedBox(height: Gap.xl),
              SecondaryButton(
                label: actionLabel!,
                onTap: onAction,
                expand: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 骨架屏占位块
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius});

  final double? width;
  final double height;
  final BorderRadius? radius;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: c.paperSunken,
        borderRadius: radius ?? Radii.tagBr,
      ),
    );
  }
}

/// 旧调用入口：统一表示学委助手；个人头像请使用 [CurrentUserAvatar]。
class XueweiAvatar extends StatelessWidget {
  const XueweiAvatar({
    super.key,
    this.size = 40,
    this.label = '学',
    this.onTap,
    this.showRing = false,
    this.mood = XueweiMascotMood.idle,
    this.animated = false,
  });

  final double size;
  final String label;
  final VoidCallback? onTap;
  final bool showRing;
  final XueweiMascotMood mood;
  final bool animated;

  @override
  Widget build(BuildContext context) {
    return XueweiMascotAvatar(
      size: size,
      onTap: onTap,
      showRing: showRing,
      mood: mood,
      animated: animated,
    );
  }
}

/// 进度条：填充从左生长
class GrowProgressBar extends StatelessWidget {
  const GrowProgressBar({
    super.key,
    required this.value,
    this.height = 6,
    this.color,
    this.background,
  });

  final double value;
  final double height;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: ColoredBox(color: background ?? c.paperSunken),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: value.clamp(0, 1)),
              duration: Motion.slow,
              curve: Curves2.out,
              builder: (context, t, _) {
                return FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: t,
                  // 必须同时撑满高度，否则 DecoratedBox 会按 0 高度绘制。
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color ?? c.blue,
                      borderRadius: BorderRadius.circular(height),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
