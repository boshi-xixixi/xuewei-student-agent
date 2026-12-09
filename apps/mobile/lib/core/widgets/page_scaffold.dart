/// 学委 · 页面骨架
///
/// 统一处理：状态栏安全区、页面标题区、左侧页边线、滚动内容、底部导航留白。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../icons.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/app_typography.dart';
import '../../data/remote/api_client.dart';
import 'cards.dart';
import 'motion.dart';

/// 带页边线的页面骨架
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.kicker,
    this.trailing,
    this.onRefresh,
    this.bottomNav,
    this.floatingAction,
    this.showPageLine = false,
    this.controller,
  });

  /// 页面大标题
  final String title;

  /// 标题上方的小字（教学周、状态说明）
  final String? kicker;

  /// 标题区右侧内容（头像、标签等）
  final Widget? trailing;

  /// 主体内容
  final Widget body;

  /// 下拉刷新回调。返回后指示器才收起。
  final Future<void> Function()? onRefresh;

  /// 底部导航
  final Widget? bottomNav;

  /// 悬浮按钮
  final Widget? floatingAction;

  /// 是否显示左侧页边线（纸感线索）
  final bool showPageLine;

  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    Widget content = CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: _PageHeader(title: title, kicker: kicker, trailing: trailing),
        ),
        SliverToBoxAdapter(child: body),
        // 主壳的底部导航由外层 Scaffold 承载，这里只需保留滚动呼吸空间。
        const SliverToBoxAdapter(child: SizedBox(height: Gap.xl)),
      ],
    );

    if (onRefresh != null) {
      content = RefreshIndicator(
        onRefresh: onRefresh!,
        color: c.blue,
        backgroundColor: c.paperElevated,
        displacement: 28,
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: c.paper,
      body: Stack(
        children: <Widget>[
          // 纸感线索：左侧页边线，不随内容滚动
          if (showPageLine)
            Positioned(
              left: 10,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(
                  width: 1,
                  color: c.hairlineStrong.withValues(alpha: 0.5),
                ),
              ),
            ),
          SafeArea(bottom: false, child: content),
          if (bottomNav != null)
            Positioned(left: 0, right: 0, bottom: 0, child: bottomNav!),
          if (floatingAction != null)
            Positioned(
              right: Gap.page,
              bottom: Gap.bottomNav + Gap.lg,
              child: floatingAction!,
            ),
        ],
      ),
    );
  }
}

/// 页面标题区
class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.title, this.kicker, this.trailing});

  final String title;
  final String? kicker;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.sm, Gap.page, Gap.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (kicker != null) ...<Widget>[
                  Text(
                    kicker!,
                    style: AppText.caption.copyWith(
                      color: c.pencil,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: Gap.xs),
                ],
                Text(title, style: AppText.display.copyWith(color: c.ink)),
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: Gap.md),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// 二级页骨架：带返回按钮
class DetailScaffold extends StatelessWidget {
  const DetailScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const <Widget>[],
    this.onRefresh,
    this.footer,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;

  /// 固定在底部的操作区（自动处理安全区与水平边距）
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    Widget content = CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Gap.page,
              Gap.xs,
              Gap.page,
              Gap.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppText.title.copyWith(color: c.ink)),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: Gap.xs),
                  Text(
                    subtitle!,
                    style: AppText.caption.copyWith(color: c.pencil),
                  ),
                ],
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(child: body),
        SliverToBoxAdapter(
          // 有固定操作栏时，为最后一个字段预留足够的滚动空间。
          child: SizedBox(height: footer == null ? Gap.xxxl : 150),
        ),
      ],
    );

    if (onRefresh != null) {
      content = RefreshIndicator(
        onRefresh: onRefresh!,
        color: c.blue,
        backgroundColor: c.paperElevated,
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: c.paper,
      appBar: AppBar(
        backgroundColor: c.paper,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: LineIcon(AppIcons.arrowLeft, color: c.ink),
          tooltip: '返回',
        ),
        actions: <Widget>[
          ...actions,
          const SizedBox(width: Gap.sm),
        ],
      ),
      body: SafeArea(top: false, child: content),
      bottomNavigationBar: footer == null
          ? null
          : Material(
              color: c.paper,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.hairline)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Gap.page,
                      Gap.sm,
                      Gap.page,
                      Gap.sm,
                    ),
                    child: footer,
                  ),
                ),
              ),
            ),
    );
  }
}

/// 异步数据的三态渲染：加载中 / 出错 / 有数据
class AsyncView<T> extends StatelessWidget {
  const AsyncView({
    super.key,
    required this.value,
    required this.builder,
    this.loading,
    this.onRetry,
    this.errorLabel = '加载失败',
  });

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final Widget? loading;
  final VoidCallback? onRetry;
  final String errorLabel;

  @override
  Widget build(BuildContext context) {
    return value.when(
      // 下拉刷新、失效重取和轮询时保留现有内容，避免列表闪回骨架屏；
      // 首次加载没有旧数据，仍会展示对应骨架。
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      data: builder,
      loading: () => loading ?? const _DefaultLoading(),
      error: (error, _) => EmptyState(
        icon: AppIcons.circleAlert,
        title: errorLabel,
        description: apiErrorMessage(error),
        actionLabel: onRetry == null ? null : '重试',
        onAction: onRetry,
      ),
    );
  }
}

/// 默认加载骨架
class _DefaultLoading extends StatelessWidget {
  const _DefaultLoading();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List<Widget>.generate(4, (i) {
          return Padding(
            padding: const EdgeInsets.only(bottom: Gap.md),
            child: Skeleton(
              child: Container(
                height: 88,
                decoration: BoxDecoration(
                  color: XueweiColors.of(context).paperSunken,
                  borderRadius: Radii.cardBr,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
