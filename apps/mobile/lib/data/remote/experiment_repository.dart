/// 首页实验 HTTP 仓库。
library;

import '../../domain/experiment.dart';
import '../../domain/repositories.dart';
import 'api_client.dart';

class HttpExperimentRepository implements ExperimentRepository {
  const HttpExperimentRepository(this._api);

  final ApiClient _api;

  @override
  Future<ExperimentConfig> mobileHome() async {
    final json = await _api.get<Map<String, dynamic>>(
      '/experiments/mobile-home',
    );
    return ExperimentConfig.fromJson(json);
  }

  @override
  Future<ExperimentConfig> chooseMobileHome(String? variant) async {
    final json = await _api.put<Map<String, dynamic>>(
      '/experiments/mobile-home/choice',
      data: <String, dynamic>{'variant': variant},
    );
    return ExperimentConfig.fromJson(json);
  }
}

/// 演示模式不伪造账号分流；返回未确认的本地默认配置。
class LocalExperimentRepository implements ExperimentRepository {
  const LocalExperimentRepository();

  @override
  Future<ExperimentConfig> mobileHome() async => const ExperimentConfig(
    key: kMobileHomeExperimentKey,
    enabled: false,
    variant: 'a',
    source: ExperimentSource.defaultSource,
    manualOverride: false,
    confirmed: false,
  );

  @override
  Future<ExperimentConfig> chooseMobileHome(String? variant) async {
    return ExperimentConfig(
      key: kMobileHomeExperimentKey,
      enabled: false,
      variant: variant ?? 'a',
      source: variant == null
          ? ExperimentSource.defaultSource
          : ExperimentSource.manualLocal,
      manualOverride: variant != null,
      confirmed: false,
    );
  }
}
