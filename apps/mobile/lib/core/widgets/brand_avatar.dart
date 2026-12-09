/// 学委品牌头像与用户头像。
///
/// 学生头像全部使用 Canvas 在本地绘制，学委助手使用内置 WebP，
/// 不依赖网络图片或第三方运行时资源。
/// 学生形象采用统一的几何比例、纸感浅色底和品牌色板，小尺寸下仍可辨认。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/app_preferences.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/app_typography.dart';
import 'alternative_avatar_painter.dart';
import 'buttons.dart';
import 'modern_avatar_painter.dart';

/// 学委当前情绪；用于驱动本地表情和小幅动作。
enum XueweiMascotMood { idle, thinking, happy, concerned, sleepy }

/// 学委助手头像：待机轻微呼吸，情绪变化时切换表情并点头回应。
class XueweiMascotAvatar extends StatefulWidget {
  const XueweiMascotAvatar({
    super.key,
    this.size = 40,
    this.onTap,
    this.showRing = false,
    this.mood = XueweiMascotMood.idle,
    this.animated = false,
  });

  final double size;
  final VoidCallback? onTap;
  final bool showRing;
  final XueweiMascotMood mood;

  /// 测试或静态展示时可设为 false；系统减少动态效果也会自动静止。
  final bool animated;

  @override
  State<XueweiMascotAvatar> createState() => _XueweiMascotAvatarState();
}

class _XueweiMascotAvatarState extends State<XueweiMascotAvatar>
    with TickerProviderStateMixin {
  late final AnimationController _breath;
  late final AnimationController _nod;
  late final Animation<double> _breathScale;
  late final Animation<double> _nodOffset;
  Timer? _idleTimer;
  bool _reduceMotion = false;
  bool _idleMoving = false;
  bool _canMove = false;

  /// 初始化呼吸和点头控制器；默认循环只在需要时启动。
  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _nod = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _breathScale = Tween<double>(
      begin: 1,
      end: 1.012,
    ).animate(CurvedAnimation(parent: _breath, curve: Curves.easeInOut));
    _nodOffset = TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 0, end: 0.045),
        weight: 45,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 0.045, end: -0.018),
        weight: 35,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: -0.018, end: 0),
        weight: 20,
      ),
    ]).animate(CurvedAnimation(parent: _nod, curve: Curves.easeInOut));
  }

  /// 情绪变化时播放一次点头；减少动态效果时不启动任何循环或位移。
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion != _reduceMotion) {
      _reduceMotion = reduceMotion;
      _syncAnimation();
    }
  }

  /// 组件更新后同步动画状态，避免页面切换后仍保留旧的循环。
  @override
  void didUpdateWidget(covariant XueweiMascotAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood) {
      if (!_reduceMotion) _playNod();
    }
    _syncAnimation();
  }

  /// 根据开关、无障碍设置和页面可见性安排间歇性呼吸。
  ///
  /// 每轮只播放一次，随后静止约四秒；避免多个小头像持续占用动画帧，
  /// 也避免测试或页面过渡因无限循环而无法结束。
  void _syncAnimation() {
    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    _canMove =
        widget.animated &&
        !_reduceMotion &&
        isCurrentRoute &&
        TickerMode.valuesOf(context).enabled;
    if (!_canMove) {
      _idleTimer?.cancel();
      _idleTimer = null;
      _idleMoving = false;
      _breath.stop();
      _breath.value = 0;
      _nod.stop();
      _nod.value = 0;
      return;
    }
    if (!_idleMoving && (_idleTimer == null || !_idleTimer!.isActive)) {
      _scheduleIdleBreath();
    }
  }

  /// 安排下一次呼吸；页面销毁或变为不可见时会取消计时器。
  void _scheduleIdleBreath() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || !_canMove) return;
      _idleMoving = true;
      _breath.forward(from: 0).whenComplete(() {
        if (!mounted) return;
        _idleMoving = false;
        _breath.reverse(from: 1).whenComplete(() {
          if (!mounted) return;
          _scheduleIdleBreath();
        });
      });
    });
  }

  /// 播放一次轻微点头；从起点重新开始，连续状态变化也能给出反馈。
  void _playNod() {
    _nod.forward(from: 0);
  }

  /// 点击时先回应，再执行外部跳转或提问动作。
  void _handleTap() {
    if (!_reduceMotion) _playNod();
    widget.onTap?.call();
  }

  /// 释放动画控制器，防止页面销毁后继续 tick。
  @override
  void dispose() {
    _idleTimer?.cancel();
    _breath.dispose();
    _nod.dispose();
    super.dispose();
  }

  /// 将情绪映射为已内置的六张表情资源。
  String get _expression {
    return switch (widget.mood) {
      XueweiMascotMood.idle => 'default',
      XueweiMascotMood.thinking => 'strict',
      XueweiMascotMood.happy => 'done',
      XueweiMascotMood.concerned => 'anxious',
      XueweiMascotMood.sleepy => 'sleepy',
    };
  }

  @override
  Widget build(BuildContext context) {
    _syncAnimation();
    final c = XueweiColors.of(context);
    final avatar = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: widget.showRing ? Border.all(color: c.amber, width: 2) : null,
      ),
      child: ClipOval(
        child: Transform.scale(
          scale: 1.32,
          alignment: const Alignment(0, -0.16),
          child: Image.asset(
            'assets/brand/xuewei-$_expression.webp',
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            semanticLabel: '学委',
          ),
        ),
      ),
    );

    final animatedAvatar = AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_breath, _nod]),
      builder: (context, child) {
        final breathValue = _reduceMotion ? 1.0 : _breathScale.value;
        final dy = _reduceMotion ? 0.0 : _nodOffset.value * widget.size;
        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(scale: breathValue, child: child),
        );
      },
      child: avatar,
    );

    if (widget.onTap == null) return animatedAvatar;
    return Pressable(
      onTap: _handleTap,
      borderRadius: BorderRadius.circular(widget.size),
      pressedScale: 0.93,
      child: animatedAvatar,
    );
  }
}

/// 可切换的学生头像；[index] 为 0..35，包含人物、动物和四种扩展画风。
class StudentAvatar extends StatelessWidget {
  const StudentAvatar({
    super.key,
    required this.index,
    this.size = 40,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.semanticLabel = '个人头像',
  });

  final int index;
  final double size;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final avatar = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? c.blue : c.hairlineStrong,
          width: selected ? 2.5 : 1,
        ),
      ),
      child: ClipOval(
        child: CustomPaint(
          painter: index >= AppPreferences.alternativeAvatarStart
              ? AlternativeAvatarPainter(index: index)
              : ModernStudentAvatarPainter(index: index),
        ),
      ),
    );

    final semantics = Semantics(
      button: onTap != null,
      selected: selected,
      label: semanticLabel,
      child: avatar,
    );
    if (onTap == null) return semantics;
    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(size),
      pressedScale: 0.94,
      child: semantics,
    );
  }
}

/// 读取本机头像选择并重建；账号后端目前没有头像字段。
class CurrentUserAvatar extends ConsumerWidget {
  const CurrentUserAvatar({
    super.key,
    this.size = 40,
    this.onTap,
    this.onLongPress,
  });

  final double size;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(avatarStyleProvider);
    return StudentAvatar(
      index: index,
      size: size,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// 显示三十六款头像选择器；按画风分组，选择后立即保存到本机。
Future<void> showAvatarPickerSheet(BuildContext context, WidgetRef ref) {
  final selected = ref.read(avatarStyleProvider);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final c = XueweiColors.of(sheetContext);
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.72;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('选一个你的形象', style: AppText.headline.copyWith(color: c.ink)),
                const SizedBox(height: Gap.xs),
                Text(
                  '三十六款头像，六种画风；选择后保存在这台手机。',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
                const SizedBox(height: Gap.lg),
                for (final group in _avatarGroups) ...<Widget>[
                  Text(
                    group.title,
                    style: AppText.bodyStrong.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: Gap.md),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 350),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: Gap.lg,
                        runSpacing: Gap.lg,
                        children: <Widget>[
                          for (final index in group.indexes)
                            StudentAvatar(
                              index: index,
                              size: 62,
                              selected: selected == index,
                              semanticLabel: group.semanticLabel(index),
                              onTap: () async {
                                await ref
                                    .read(avatarStyleProvider.notifier)
                                    .select(index);
                                if (sheetContext.mounted) {
                                  Navigator.pop(sheetContext);
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (group != _avatarGroups.last)
                    const SizedBox(height: Gap.xl),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 头像选择面板的分组定义；编号顺序与本地存储保持一致。
class _AvatarGroup {
  const _AvatarGroup({
    required this.title,
    required this.indexes,
    required this.labelPrefix,
    this.names,
  });

  final String title;
  final List<int> indexes;
  final String labelPrefix;
  final List<String>? names;

  /// 返回无障碍标签，扩展风格额外带角色名，便于辨认和测试。
  String semanticLabel(int index) {
    if (labelPrefix == '头像') return '头像 ${index + 1}';
    final roleNames = names ?? _animalNames;
    return '$labelPrefix ${roleNames[index - indexes.first]}';
  }
}

/// 十二款动物的显示名，顺序与绘制分支和编号严格对应。
const List<String> _animalNames = <String>[
  '橘猫',
  '柴犬',
  '兔子',
  '熊猫',
  '狐狸',
  '水豚',
  '企鹅',
  '小熊',
  '仓鼠',
  '奶牛猫',
  '青蛙',
  '小鹿',
];

/// 人物与动物各十二款；动物编号从 12 开始，不能插入人物编号中间。
const List<_AvatarGroup> _avatarGroups = <_AvatarGroup>[
  _AvatarGroup(
    title: '人物',
    indexes: <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11],
    labelPrefix: '头像',
  ),
  _AvatarGroup(
    title: '动物',
    indexes: <int>[12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23],
    labelPrefix: '动物头像',
  ),
  _AvatarGroup(
    title: '极简线条',
    indexes: <int>[24, 25, 26],
    labelPrefix: '线条头像',
    names: <String>['线条同学', '线条猫', '线条兔'],
  ),
  _AvatarGroup(
    title: '像素校园',
    indexes: <int>[27, 28, 29],
    labelPrefix: '像素头像',
    names: <String>['像素同学', '像素橘猫', '像素青蛙'],
  ),
  _AvatarGroup(
    title: '潮流贴纸',
    indexes: <int>[30, 31, 32],
    labelPrefix: '贴纸头像',
    names: <String>['眨眼同学', '墨镜橘猫', '爱心兔子'],
  ),
  _AvatarGroup(
    title: '几何积木',
    indexes: <int>[33, 34, 35],
    labelPrefix: '几何头像',
    names: <String>['学习机器人', '几何狐狸', '星球猫'],
  ),
];
