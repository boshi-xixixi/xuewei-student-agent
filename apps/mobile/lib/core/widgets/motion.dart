/// 学委 · 动效封装
///
/// 统一封装进场、错峰、数字滚动、循环动效。
/// 全部走 token，且响应系统的「减少动态效果」设置。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:shimmer/shimmer.dart';

import '../theme/app_tokens.dart';

/// 动效是否被系统关闭
bool motionDisabled(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// 淡入上浮。列表项、卡片进场用这个。
class FadeUpIn extends StatelessWidget {
  const FadeUpIn({
    super.key,
    required this.child,
    this.index = 0,
    this.delay,
    this.offset = 14,
  });

  final Widget child;

  /// 错峰序号。单屏最多错峰 8 个，超过就分批。
  final int index;
  final Duration? delay;
  final double offset;

  @override
  Widget build(BuildContext context) {
    if (motionDisabled(context)) return child;

    // 只给前 5 项错峰，后续内容立即出现；长列表不会越等越久。
    final effective = delay ?? Motion.stagger * index.clamp(0, 4);
    return Animate(
      delay: effective,
      effects: <Effect>[
        FadeEffect(duration: Motion.fast, curve: Curves2.out),
        SlideEffect(
          begin: Offset(0, offset / 100),
          end: Offset.zero,
          duration: Motion.base,
          curve: Curves2.out,
        ),
      ],
      child: child,
    );
  }
}

/// 缩放进场。指标卡、课表格子用这个。
class ScaleIn extends StatelessWidget {
  const ScaleIn({
    super.key,
    required this.child,
    this.index = 0,
    this.begin = 0.92,
    this.delay,
  });

  final Widget child;
  final int index;
  final double begin;
  final Duration? delay;

  @override
  Widget build(BuildContext context) {
    if (motionDisabled(context)) return child;

    final effective = delay ?? Motion.stagger * index.clamp(0, 4);
    return Animate(
      delay: effective,
      effects: <Effect>[
        FadeEffect(duration: Motion.fast, curve: Curves2.out),
        ScaleEffect(
          begin: Offset(begin, begin),
          end: const Offset(1, 1),
          duration: Motion.base,
          curve: Curves2.out,
        ),
      ],
      child: child,
    );
  }
}

/// 侧滑进场。抽屉、横幅用这个。
class SlideInRight extends StatelessWidget {
  const SlideInRight({
    super.key,
    required this.child,
    this.index = 0,
    this.offset = 24,
  });

  final Widget child;
  final int index;
  final double offset;

  @override
  Widget build(BuildContext context) {
    if (motionDisabled(context)) return child;

    return Animate(
      delay: Motion.stagger * (index % 8),
      effects: <Effect>[
        FadeEffect(duration: Motion.base, curve: Curves2.out),
        SlideEffect(
          begin: Offset(offset / 100, 0),
          end: Offset.zero,
          duration: Motion.base,
          curve: Curves2.out,
        ),
      ],
      child: child,
    );
  }
}

/// 页面内容进场。切换页面时整屏淡入上浮。
class PageEnter extends StatelessWidget {
  const PageEnter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (motionDisabled(context)) return child;

    return Animate(
      effects: <Effect>[
        FadeEffect(duration: Motion.page, curve: Curves2.out),
        SlideEffect(
          begin: const Offset(0, 0.012),
          end: Offset.zero,
          duration: Motion.page,
          curve: Curves2.out,
        ),
      ],
      child: child,
    );
  }
}

/// 数字从 0 滚动到目标值。easeOutExpo，进场快、收尾稳。
class CountUpText extends StatelessWidget {
  const CountUpText({
    super.key,
    required this.value,
    required this.style,
    this.decimals = 0,
    this.suffix = '',
    this.prefix = '',
    this.duration = const Duration(milliseconds: 900),
  });

  final num value;
  final TextStyle style;
  final int decimals;
  final String suffix;
  final String prefix;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (motionDisabled(context)) {
      return Text(
        '$prefix${value.toStringAsFixed(decimals)}$suffix',
        style: style,
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.toDouble()),
      duration: duration,
      curve: Curves.easeOutExpo,
      builder: (context, v, _) {
        return Text(
          '$prefix${v.toStringAsFixed(decimals)}$suffix',
          style: style,
        );
      },
    );
  }
}

/// 呼吸脉冲。录音状态点、当前课程点。
class BreatheDot extends StatefulWidget {
  const BreatheDot({
    super.key,
    required this.color,
    this.size = 8,
    this.halo = true,
  });

  final Color color;
  final double size;
  final bool halo;

  @override
  State<BreatheDot> createState() => _BreatheDotState();
}

class _BreatheDotState extends State<BreatheDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.breathe,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 注意：不能在 initState 读取 MediaQuery，否则会触发
    // dependOnInheritedWidgetOfExactType 在 initState 完成前调用的断言。
    if (motionDisabled(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves2.inOut.transform(_c.value);
        final scale = 1 - 0.15 * t;
        final opacity = 1 - 0.65 * t;
        return SizedBox(
          width: widget.size * 2.2,
          height: widget.size * 2.2,
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                if (widget.halo)
                  Container(
                    width: widget.size * 2.2 * scale,
                    height: widget.size * 2.2 * scale,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.color.withValues(alpha: 0.18 * opacity),
                    ),
                  ),
                Container(
                  width: widget.size * scale,
                  height: widget.size * scale,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: opacity),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 实时音量波形：每根竖条对应一个最近的声音采样窗口。
///
/// [levels] 的取值范围为 0..1，按时间从旧到新排列；
/// 暂停时停止更新，波形会自然停在最后一次采样。
class Waveform extends StatelessWidget {
  const Waveform({
    super.key,
    required this.color,
    required this.levels,
    this.height = 64,
  });

  final Color color;
  final List<double> levels;
  final double height;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = motionDisabled(context);

    return Semantics(
      label: '实时麦克风音量波形',
      child: SizedBox(
        height: height,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            for (final level in levels)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: AnimatedContainer(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 90),
                  curve: Curves.easeOut,
                  width: 3,
                  // 安静时保留一个小圆点，避免波形整块消失。
                  height: 4 + (height - 4) * level.clamp(0.0, 1.0),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 骨架屏容器：整块横向流动高光
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled || motionDisabled(context)) return child;

    return Shimmer.fromColors(
      baseColor: Colors.transparent,
      highlightColor: Theme.of(context).brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.white.withValues(alpha: 0.6),
      period: Motion.shimmer,
      child: child,
    );
  }
}
