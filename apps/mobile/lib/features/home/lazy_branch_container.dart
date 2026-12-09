/// 主壳分支容器：首次进入某个 Tab 时才构建对应 Navigator。
///
/// go_router 默认的 IndexedStack 会一次性实例化全部 Tab，导致未访问页面
/// 也发起课程、待办、录音等请求。这里记录已访问分支，首次进入后继续保留
/// 在 IndexedStack 中，因此切换回来时不会丢失导航和滚动状态。
library;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

/// 构建按需初始化的分支容器，签名与 go_router 的容器构建器一致。
Widget lazyBranchContainer(
  BuildContext context,
  StatefulNavigationShell navigationShell,
  List<Widget> children,
) {
  return _LazyBranchContainer(
    currentIndex: navigationShell.currentIndex,
    children: children,
  );
}

/// 有状态的 IndexedStack 包装器，保存本次路由生命周期内已访问的分支。
class _LazyBranchContainer extends StatefulWidget {
  const _LazyBranchContainer({
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  State<_LazyBranchContainer> createState() => _LazyBranchContainerState();
}

class _LazyBranchContainerState extends State<_LazyBranchContainer> {
  /// 首页通常是第一个分支；冷启动直接打开其他 Tab 时会在 initState 补充。
  final Set<int> _visitedBranches = <int>{0};

  @override
  void initState() {
    super.initState();
    _visitedBranches.add(widget.currentIndex);
  }

  @override
  void didUpdateWidget(covariant _LazyBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _visitedBranches.add(widget.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.currentIndex,
      children: <Widget>[
        for (var index = 0; index < widget.children.length; index++)
          if (_visitedBranches.contains(index))
            Offstage(
              offstage: widget.currentIndex != index,
              child: TickerMode(
                enabled: widget.currentIndex == index,
                child: widget.children[index],
              ),
            )
          else
            Offstage(
              offstage: widget.currentIndex != index,
              child: const SizedBox.expand(),
            ),
      ],
    );
  }
}
