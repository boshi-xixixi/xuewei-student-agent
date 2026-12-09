/// 移动端首页实验级曝光；与建议曝光分开，供后端按 home_view 统计。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/app_preferences.dart';
import '../../data/remote/analytics_repository.dart';

class HomeExperimentExposureNotifier extends Notifier<void> {
  final Set<String> _sent = <String>{};

  @override
  void build() {
    final props = ref.watch(
      homeVisualProvider.select((settings) => settings.experimentEventProps),
    );
    final signature = '${props['variant']}:${props['source']}';
    if (!_sent.add(signature)) return;
    Future<void>.microtask(() async {
      try {
        final analytics = ref.read(analyticsRepositoryProvider);
        await analytics.track('home_view', props: props);
        await analytics.track('experiment_exposure', props: props);
      } on Object {
        // 曝光失败不影响首页数据；移除标记后允许下次配置更新重试。
        if (ref.mounted) _sent.remove(signature);
      }
    });
  }
}

/// 同一 Provider 生命周期内每个 variant/source 只上报一次。
final homeExperimentExposureProvider =
    NotifierProvider<HomeExperimentExposureNotifier, void>(
      HomeExperimentExposureNotifier.new,
    );
