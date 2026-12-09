/// 学委 · 应用入口
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:home_widget/home_widget.dart';

import 'core/providers.dart';
import 'core/recording_temp_files.dart';
import 'core/router.dart';
import 'core/theme/app_theme.dart';
import 'data/local/app_preferences.dart';
import 'data/local/token_store.dart';
import 'data/remote/analytics_repository.dart';
import 'features/focus/focus_controller.dart';
import 'features/widgets/home_widget_route.dart';

import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 启动时先判断是否已有 refresh token，避免登录页/首页闪烁。
  // 安全存储与 SharedPreferences 互不依赖，并行读取以缩短首屏等待。
  final tokenStore = TokenStore(const FlutterSecureStorage());
  final refreshFuture = tokenStore.readRefresh();
  final preferencesFuture = SharedPreferences.getInstance();
  final hasSession = await refreshFuture != null;
  final preferences = AppPreferences(await preferencesFuture);

  // 后台清理超过 24 小时的录音临时文件，不阻塞 App 启动。
  unawaited(cleanupExpiredRecordingTempFiles());

  // 竖屏锁定不参与首屏布局计算，交给平台异步执行，不阻塞 runApp。
  unawaited(
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.portraitUp,
    ]),
  );

  // 状态栏透明，由页面自己处理安全区
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );

  runApp(
    ProviderScope(
      overrides: [
        initialLoggedInProvider.overrideWithValue(hasSession),
        appPreferencesProvider.overrideWithValue(preferences),
        tokenStoreProvider.overrideWithValue(tokenStore),
      ],
      child: const XueweiApp(),
    ),
  );
}

/// 学委 App
class XueweiApp extends ConsumerStatefulWidget {
  const XueweiApp({super.key});

  @override
  ConsumerState<XueweiApp> createState() => _XueweiAppState();
}

class _XueweiAppState extends ConsumerState<XueweiApp>
    with WidgetsBindingObserver {
  Timer? _themeTimer;
  StreamSubscription<Uri?>? _widgetClickSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initHomeWidgetLinks();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncThemeTimer(ref.read(themeModeProvider));
    });
  }

  /// 仅在按时间切换主题时运行分钟定时器，其他模式避免无意义重建。
  void _syncThemeTimer(AppThemeMode mode) {
    if (mode == AppThemeMode.scheduled) {
      _themeTimer ??= Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _themeTimer?.cancel();
      _themeTimer = null;
    }
  }

  /// 处理桌面组件冷启动和后台唤起两种点击链路。
  Future<void> _initHomeWidgetLinks() async {
    try {
      final initial = await HomeWidget.initiallyLaunchedFromHomeWidget();
      _openWidgetRoute(initial);
      _widgetClickSub = HomeWidget.widgetClicked.listen(_openWidgetRoute);
    } on Object {
      // 非 Android 或插件不可用时不影响正常启动。
    }
  }

  /// 将桌面 URI 转为内部路由；未登录时由 GoRouter 自动跳到登录页。
  void _openWidgetRoute(Uri? uri) {
    final route = routeFromHomeWidgetUri(uri);
    if (route == null || !mounted) return;
    ref.read(routerProvider).go(route);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退到后台或暂时失焦时尝试发送遗留事件；失败会保留本机队列。
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(ref.read(analyticsRepositoryProvider).flush());
    }
    // 定时主题从后台回来时立即重算，避免长时间挂起后仍显示旧主题。
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(focusControllerProvider.notifier).syncFromClock();
      if (ref.read(themeModeProvider) == AppThemeMode.scheduled) {
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _widgetClickSub?.cancel();
    _themeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final schedule = ref.watch(themeScheduleProvider);
    ref.listen<AppThemeMode>(
      themeModeProvider,
      (_, next) => _syncThemeTimer(next),
    );

    // 定时模式映射成 Flutter 的 light/dark；其他模式原样交给系统。
    final materialMode = switch (themeMode) {
      AppThemeMode.system => ThemeMode.system,
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark => ThemeMode.dark,
      AppThemeMode.scheduled =>
        schedule.brightnessAt(DateTime.now()) == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light,
    };

    return MaterialApp.router(
      title: '学委',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: materialMode,
      routerConfig: router,
      builder: (context, child) {
        // 限制系统字号缩放范围，避免极端设置破坏课表格子布局
        final media = MediaQuery.of(context);
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final statusStyle = isDark
            ? SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: const Color(0xFF151413),
                systemNavigationBarIconBrightness: Brightness.light,
              )
            : SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: const Color(0xFFF7F6F2),
                systemNavigationBarIconBrightness: Brightness.dark,
              );
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: statusStyle,
          child: MediaQuery(
            data: media.copyWith(
              textScaler: media.textScaler.clamp(
                minScaleFactor: 0.85,
                maxScaleFactor: 1.3,
              ),
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
