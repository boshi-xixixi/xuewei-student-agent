/// 学委底部导航：学委 / 课程 / 录音 / 待办 / 通知。
///
/// 五项统一为上图标、下文字；录音用蓝色圆钮强调。
/// 可通过设置隐藏文字，隐藏后仍保留 Semantics 与长按 Tooltip。
library;

import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/app_typography.dart';
import 'buttons.dart';

/// 导航 Tab 定义
enum NavTab {
  assistant('学委', AppIcons.sparkle),
  courses('课程', AppIcons.timetable),
  record('录音', AppIcons.record),
  todos('待办', AppIcons.circleCheck),
  notice('通知', AppIcons.notice);

  const NavTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// 底部导航栏
class XueweiBottomNav extends StatelessWidget {
  const XueweiBottomNav({
    super.key,
    required this.current,
    required this.onChanged,
    this.noticeBadge = 0,
    this.hideLabels = false,
  });

  final NavTab current;
  final ValueChanged<NavTab> onChanged;

  /// 通知页待确认数量
  final int noticeBadge;

  /// 是否只显示图标
  final bool hideLabels;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        // 白色底只覆盖常规导航高度；圆钮上方露出页面内容，形成悬浮层次。
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 64 + bottomInset,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.paperElevated,
              border: Border(top: BorderSide(color: c.hairline, width: 1)),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: SizedBox(
            height: 82,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: NavTab.values.map((tab) {
                return Expanded(
                  child: tab == NavTab.record
                      ? _RecordNavItem(
                          selected: tab == current,
                          hideLabel: hideLabels,
                          onTap: () => onChanged(tab),
                        )
                      : _NavItem(
                          tab: tab,
                          selected: tab == current,
                          badge: tab == NavTab.notice ? noticeBadge : 0,
                          hideLabel: hideLabels,
                          onTap: () => onChanged(tab),
                        ),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }
}

/// 中央录音入口：大圆钮向上浮出导航栏，文字与其他 Tab 对齐。
class _RecordNavItem extends StatelessWidget {
  const _RecordNavItem({
    required this.selected,
    required this.hideLabel,
    required this.onTap,
  });

  final bool selected;
  final bool hideLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Tooltip(
      message: NavTab.record.label,
      triggerMode: hideLabel
          ? TooltipTriggerMode.longPress
          : TooltipTriggerMode.manual,
      child: Pressable(
        onTap: onTap,
        borderRadius: Radii.pillBr,
        pressedScale: 0.94,
        enableRipple: false,
        child: Semantics(
          button: true,
          selected: selected,
          label: NavTab.record.label,
          excludeSemantics: true,
          child: SizedBox(
            height: 82,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: AnimatedContainer(
                      duration: Motion.fast,
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? c.blueDeep : c.blue,
                        border: Border.all(color: c.paperElevated, width: 4),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: c.blue.withValues(alpha: 0.22),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: LineIcon(
                        AppIcons.record,
                        size: 23,
                        color: c.onBlue,
                      ),
                    ),
                  ),
                ),
                if (!hideLabel)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 7,
                    child: Text(
                      NavTab.record.label,
                      textAlign: TextAlign.center,
                      style: AppText.label.copyWith(
                        fontSize: 10,
                        height: 1.15,
                        color: selected ? c.blue : c.pencil,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 单个导航项：固定图标槽高度，保证五项文字基线一致。
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.selected,
    required this.onTap,
    required this.hideLabel,
    this.badge = 0,
  });

  final NavTab tab;
  final bool selected;
  final VoidCallback onTap;
  final int badge;
  final bool hideLabel;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final color = selected ? c.blue : c.pencil;

    final iconSlot = SizedBox(
      height: 28,
      child: Center(
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            LineIcon(tab.icon, size: 22, color: color),
            if (badge > 0)
              Positioned(
                right: -8,
                top: -6,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 16),
                  height: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: c.red,
                    borderRadius: Radii.pillBr,
                    border: Border.all(color: c.paperElevated, width: 1.5),
                  ),
                  child: Center(
                    child: Text(
                      badge > 99 ? '99+' : '$badge',
                      style: AppText.label.copyWith(
                        fontSize: 9,
                        height: 1,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    return Tooltip(
      message: tab.label,
      triggerMode: hideLabel
          ? TooltipTriggerMode.longPress
          : TooltipTriggerMode.manual,
      child: Pressable(
        onTap: onTap,
        borderRadius: Radii.controlBr,
        pressedScale: 0.96,
        enableRipple: false,
        child: Semantics(
          button: true,
          selected: selected,
          label: tab.label,
          excludeSemantics: true,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: hideLabel ? 18 : 8),
              child: AnimatedContainer(
                duration: Motion.fast,
                curve: Curves.easeOut,
                padding: EdgeInsets.symmetric(
                  horizontal: hideLabel ? 16 : 12,
                  vertical: hideLabel ? 8 : 4,
                ),
                decoration: const BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: Radii.controlBr,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    iconSlot,
                    if (!hideLabel) ...<Widget>[
                      const SizedBox(height: 3),
                      AnimatedDefaultTextStyle(
                        duration: Motion.fast,
                        style: AppText.label.copyWith(
                          fontSize: 10,
                          height: 1.15,
                          color: color,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                        child: Text(tab.label),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
