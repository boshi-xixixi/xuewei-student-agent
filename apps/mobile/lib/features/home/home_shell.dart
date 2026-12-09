/// 学委 · 主壳
///
/// 底部 5 个入口，切换时保持各 Tab 的滚动位置与状态。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/widgets/bottom_nav.dart';
import '../../core/widgets/gestures.dart';
import '../../data/local/app_preferences.dart';

/// 主壳
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  /// 桌面摘要延后同步，避免整周课表和全部待办与首屏请求并发争抢网络。
  Timer? _widgetSyncTimer;
  bool _widgetSyncReady = false;

  @override
  void initState() {
    super.initState();
    _widgetSyncTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _widgetSyncReady = true);
    });
  }

  @override
  void dispose() {
    _widgetSyncTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final pendingCount = ref.watch(pendingNoticeCountProvider).value ?? 0;
    final location = GoRouterState.of(context).uri.path;
    // 二级页（导入、纪要详情、通知核对）使用全屏，不显示底部 Tab。
    const rootLocations = <String>{
      '/assistant',
      '/courses',
      '/record',
      '/todos',
      '/notice',
    };
    final showBottomNav = rootLocations.contains(location);
    final hideNavLabels = ref.watch(hideNavLabelsProvider);
    if (_widgetSyncReady) ref.watch(homeWidgetSyncProvider);

    /// 切换到相邻主 Tab；到两端后不再循环，避免误滑到未知页面。
    void moveTab(int delta) {
      final next = (shell.currentIndex + delta).clamp(
        0,
        NavTab.values.length - 1,
      );
      if (next != shell.currentIndex) shell.goBranch(next);
    }

    return Scaffold(
      body: TabSwipeScope(
        enabled: showBottomNav,
        onPrevious: shell.currentIndex > 0 ? () => moveTab(-1) : null,
        onNext: shell.currentIndex < NavTab.values.length - 1
            ? () => moveTab(1)
            : null,
        child: shell,
      ),
      bottomNavigationBar: showBottomNav
          ? XueweiBottomNav(
              current: NavTab.values[shell.currentIndex],
              noticeBadge: pendingCount,
              hideLabels: hideNavLabels,
              onChanged: (tab) {
                final index = NavTab.values.indexOf(tab);
                if (index == shell.currentIndex) {
                  // 再次点击当前 Tab：回到该分支的根页面，符合主流导航习惯。
                  shell.goBranch(index, initialLocation: true);
                } else {
                  shell.goBranch(index);
                }
              },
            )
          : null,
    );
  }
}
