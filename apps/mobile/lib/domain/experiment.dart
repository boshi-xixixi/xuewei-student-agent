/// 移动端首页实验的账号配置与来源。
library;

/// 与后端及埋点属性保持一致的实验键。
const String kMobileHomeExperimentKey = 'mobile_home_bento';

/// 服务端确认的来源；本地缓存/回退不能冒充 auto。
enum ExperimentSource { auto, manual, defaultSource, manualLocal, unknown }

extension ExperimentSourceX on ExperimentSource {
  /// 上报给后端的稳定字符串。
  String get value => switch (this) {
    ExperimentSource.auto => 'auto',
    ExperimentSource.manual => 'manual',
    ExperimentSource.defaultSource => 'default',
    ExperimentSource.manualLocal => 'manual_local',
    ExperimentSource.unknown => 'unknown',
  };

  static ExperimentSource fromApi(String? value) => switch (value) {
    'auto' => ExperimentSource.auto,
    'manual' => ExperimentSource.manual,
    'default' => ExperimentSource.defaultSource,
    'manual_local' => ExperimentSource.manualLocal,
    _ => ExperimentSource.unknown,
  };
}

/// 实验配置；[variant] 仅允许 a / b / b_marker。
class ExperimentConfig {
  const ExperimentConfig({
    required this.key,
    required this.enabled,
    required this.variant,
    required this.source,
    required this.manualOverride,
    this.confirmed = true,
  });

  final String key;
  final bool enabled;
  final String variant;
  final ExperimentSource source;
  final bool manualOverride;

  /// false 表示请求失败后的本地缓存/默认值，尚未得到服务端确认。
  final bool confirmed;

  factory ExperimentConfig.fromJson(Map<String, dynamic> json) {
    final variant = json['variant']?.toString() ?? 'a';
    return ExperimentConfig(
      key: json['key']?.toString() ?? kMobileHomeExperimentKey,
      enabled: json['enabled'] == true,
      variant: const {'a', 'b', 'b_marker'}.contains(variant) ? variant : 'a',
      source: ExperimentSourceX.fromApi(json['source']?.toString()),
      manualOverride: json['manual_override'] == true,
    );
  }

  ExperimentConfig copyWith({
    String? variant,
    ExperimentSource? source,
    bool? manualOverride,
    bool? confirmed,
    bool? enabled,
  }) {
    return ExperimentConfig(
      key: key,
      enabled: enabled ?? this.enabled,
      variant: variant ?? this.variant,
      source: source ?? this.source,
      manualOverride: manualOverride ?? this.manualOverride,
      confirmed: confirmed ?? this.confirmed,
    );
  }
}
