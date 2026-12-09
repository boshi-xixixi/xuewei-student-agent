/// 首页 A/B 偏好、切换和 Bento 布局测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/data/local/app_preferences.dart';
import 'package:xuewei_mobile/domain/experiment.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/repositories.dart';
import 'package:xuewei_mobile/domain/study_records.dart';
import 'package:xuewei_mobile/features/assistant/assistant_home_page.dart';
import 'package:xuewei_mobile/features/profile/visual_experiment_page.dart';

/// 为首页提供稳定的空数据，避免测试依赖真实 API。
List<dynamic> _homeOverrides(AppPreferences prefs) => <dynamic>[
  appPreferencesProvider.overrideWithValue(prefs),
  experimentRepositoryProvider.overrideWithValue(
    _FakeExperimentRepository(config: _serverConfig('a')),
  ),
  currentUserProvider.overrideWith((ref) async => null),
  todayDdlsProvider.overrideWith((ref) async => const <Ddl>[]),
  todaySessionsProvider.overrideWith((ref) async => const <CourseSession>[]),
  pendingNoticesProvider.overrideWith((ref) async => const <Notice>[]),
  pendingNoticeCountProvider.overrideWith((ref) async => 0),
  recordingsProvider.overrideWith((ref) async => const <RecordingSummary>[]),
  minutesListProvider.overrideWith((ref) async => const <Minutes>[]),
  reviewQueueProvider(null).overrideWith(
    (ref) async => const ReviewQueue(items: <ReviewCard>[], totalDue: 2),
  ),
];

class _FakeExperimentRepository implements ExperimentRepository {
  _FakeExperimentRepository({this.config, this.error});

  ExperimentConfig? config;
  Object? error;
  final List<String?> choices = <String?>[];
  int reads = 0;

  @override
  Future<ExperimentConfig> mobileHome() async {
    reads += 1;
    if (error != null) throw error!;
    return config!;
  }

  @override
  Future<ExperimentConfig> chooseMobileHome(String? variant) async {
    choices.add(variant);
    if (error != null) throw error!;
    if (variant == null && config?.source == ExperimentSource.auto) {
      return config!;
    }
    return config = ExperimentConfig(
      key: kMobileHomeExperimentKey,
      enabled: true,
      variant: variant ?? 'a',
      source: variant == null ? ExperimentSource.auto : ExperimentSource.manual,
      manualOverride: variant != null,
    );
  }
}

ExperimentConfig _serverConfig(
  String variant, {
  ExperimentSource source = ExperimentSource.auto,
}) => ExperimentConfig(
  key: kMobileHomeExperimentKey,
  enabled: true,
  variant: variant,
  source: source,
  manualOverride: source == ExperimentSource.manual,
);

void main() {
  test('首页视觉默认 A，选择 B 与马克笔后可恢复持久化', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [appPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(homeVisualProvider).layout, HomeLayoutVariant.paper);
    await container
        .read(homeVisualProvider.notifier)
        .setLayout(HomeLayoutVariant.bento);
    await container.read(homeVisualProvider.notifier).setMarkerEmphasis(true);

    final restored = AppPreferences(await SharedPreferences.getInstance());
    expect(restored.homeLayout, HomeLayoutVariant.bento);
    expect(restored.markerEmphasis, isTrue);
    expect(HomeLayoutVariant.fromName('unknown'), HomeLayoutVariant.paper);
  });

  test('未登录时只保存本机选择，不请求账号实验且来源为 manual_local', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final experiments = _FakeExperimentRepository();
    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        experimentRepositoryProvider.overrideWithValue(experiments),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(homeVisualProvider.notifier);
    await notifier.setLayout(HomeLayoutVariant.bento);
    await notifier.setMarkerEmphasis(true);
    final manual = container.read(homeVisualProvider);
    expect(manual.experimentActive, isFalse);
    expect(manual.experimentGroup, 'b_marker');
    expect(manual.analyticsGroup, 'b_marker');
    expect(manual.experimentEventProps['source'], 'manual_local');
    expect(experiments.choices, isEmpty);
    expect(experiments.reads, 0);
    expect(prefs.homeLayout, HomeLayoutVariant.bento);
    expect(prefs.markerEmphasis, isTrue);
  });

  test('登录后采用服务端 auto，手动选择保存账号并可清除恢复自动', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final experiments = _FakeExperimentRepository(
      config: _serverConfig('b_marker'),
    );
    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        experimentRepositoryProvider.overrideWithValue(experiments),
        initialLoggedInProvider.overrideWithValue(true),
        currentUserProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await container.read(homeVisualProvider.notifier).refreshFromServer();
    var settings = container.read(homeVisualProvider);
    expect(settings.layout, HomeLayoutVariant.bento);
    expect(settings.markerEmphasis, isTrue);
    expect(settings.experimentSource, ExperimentSource.auto);
    expect(settings.experimentEventProps['source'], 'auto');

    await container.read(homeVisualProvider.notifier).chooseVariant('a');
    settings = container.read(homeVisualProvider);
    expect(experiments.choices.single, 'a');
    expect(settings.experimentSource, ExperimentSource.manual);
    expect(settings.analyticsGroup, 'a');

    experiments.config = _serverConfig('b', source: ExperimentSource.auto);
    await container.read(homeVisualProvider.notifier).leaveExperiment();
    settings = container.read(homeVisualProvider);
    expect(experiments.choices.last, isNull);
    expect(settings.experimentSource, ExperimentSource.auto);
    expect(settings.analyticsGroup, 'b');
    expect(settings.experimentActive, isTrue);
  });

  test('请求失败保留缓存布局，但本次未确认时不上报 auto', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'home_experiment_active_v1': true,
      'home_experiment_group_v1': 'b_marker',
    });
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final experiments = _FakeExperimentRepository(error: StateError('offline'));
    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        experimentRepositoryProvider.overrideWithValue(experiments),
        initialLoggedInProvider.overrideWithValue(true),
        currentUserProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await container.read(homeVisualProvider.notifier).refreshFromServer();
    final settings = container.read(homeVisualProvider);
    expect(settings.layout, HomeLayoutVariant.bento);
    expect(settings.analyticsGroup, 'b_marker');
    expect(settings.experimentSessionConfirmed, isFalse);
    // 旧版本地随机缓存可声明 manual_local，但绝不能声明 auto。
    expect(settings.experimentEventProps['source'], 'manual_local');
    expect(settings.experimentEventProps['variant'], 'b_marker');

    await container.read(homeVisualProvider.notifier).chooseVariant('b');
    final offlineChoice = container.read(homeVisualProvider);
    expect(offlineChoice.experimentSource, ExperimentSource.manualLocal);
    expect(offlineChoice.experimentEventProps['source'], 'manual_local');
  });

  test('建议屏蔽可持久化并一次性恢复', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [appPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(homeVisualProvider.notifier);
    await notifier.muteKind('ddl');
    await notifier.muteKind('notice');
    expect(prefs.mutedSuggestionKinds, <String>{'ddl', 'notice'});

    await notifier.restoreSuggestions();
    expect(container.read(homeVisualProvider).mutedKinds, isEmpty);
    expect(prefs.mutedSuggestionKinds, isEmpty);
  });

  testWidgets('A/B 实验页选择 B 后立即生效并显示马克笔开关', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(home: VisualExperimentPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('纸感流式'), findsOneWidget);
    expect(find.text('Bento 工作台'), findsOneWidget);
    expect(find.text('当前实验边界'), findsOneWidget);

    await tester.tap(find.text('Bento 工作台'));
    await tester.pump();
    expect(prefs.homeLayout, HomeLayoutVariant.bento);
    expect(find.text('只强调“下一步”和“今晚计划”，不铺满卡片'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(prefs.markerEmphasis, isTrue);
  });

  testWidgets('Bento 首页展示真实模块与待办空态，可切回 A 版', (tester) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{
      'home_layout_variant': 'bento',
      'home_marker_emphasis': true,
    });
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        // Riverpod 3 的 Override 类型未从公开入口导出，这里沿用项目测试的推断写法。
        overrides: _homeOverrides(prefs).cast(),
        child: const MaterialApp(home: AssistantHomePage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('下一步'), findsOneWidget);
    expect(find.text('今晚计划'), findsOneWidget);
    expect(find.text('今日复习'), findsOneWidget);
    expect(find.text('今日专注'), findsOneWidget);
    expect(find.text('最近待办'), findsOneWidget);
    expect(find.text('暂无待办，今天可以轻松一点。'), findsOneWidget);
    expect(find.text('2'), findsWidgets);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(AssistantHomePage)),
    );
    await container
        .read(homeVisualProvider.notifier)
        .setLayout(HomeLayoutVariant.paper);
    await tester.pump();
    expect(find.text('常用功能'), findsOneWidget);
    expect(find.text('最近待办'), findsNothing);
  });
}
