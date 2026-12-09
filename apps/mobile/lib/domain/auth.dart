/// 学委 · 注册状态领域模型
library;

/// 账号注册模式。未知模式按邀请制处理，避免异常响应意外开放注册。
enum RegistrationMode {
  /// 允许邮箱自助注册。
  open,

  /// 仅允许管理员发号或邀请加入。
  inviteOnly;

  /// 将后端稳定枚举值转换为注册模式。
  static RegistrationMode fromApi(String? value) {
    return value == 'open'
        ? RegistrationMode.open
        : RegistrationMode.inviteOnly;
  }
}

/// 用户明确保存的学习偏好记忆；关闭时条目保留但不参与问答。
class LearningMemory {
  const LearningMemory({required this.enabled, required this.items});

  /// 默认不启用，避免在用户不知情时把个人偏好发送给模型。
  static const LearningMemory empty = LearningMemory(
    enabled: false,
    items: <String>[],
  );

  final bool enabled;
  final List<String> items;

  /// 从专用接口响应解析，并在客户端再次限制数量和单条长度。
  factory LearningMemory.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<String>()
              .map((item) => item.trim())
              .where((item) => item.isNotEmpty)
              .take(20)
              .toList(growable: false)
        : const <String>[];
    return LearningMemory(enabled: json['enabled'] == true, items: items);
  }

  /// 复制开关或条目，供页面编辑草稿。
  LearningMemory copyWith({bool? enabled, List<String>? items}) {
    return LearningMemory(
      enabled: enabled ?? this.enabled,
      items: items ?? this.items,
    );
  }

  /// 序列化为专用保存接口请求体。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'items': items,
  };
}

/// 发送邮箱验证码的结果。
class EmailCodeSentResult {
  const EmailCodeSentResult({
    required this.sent,
    required this.expireMinutes,
    required this.resendAfter,
    this.debugCode,
  });

  /// 是否真正发送了邮件；false 时不能提示“验证码已发送”。
  final bool sent;

  /// 验证码有效分钟数。
  final int expireMinutes;

  /// 建议的重发等待秒数。
  final int resendAfter;

  /// 开发或测试环境返回的调试码；生产环境应为空。
  final String? debugCode;

  /// 解析发送接口响应，缺失数值使用安全默认值。
  factory EmailCodeSentResult.fromJson(Map<String, dynamic> json) {
    final rawDebugCode = json['debug_code']?.toString().trim();
    return EmailCodeSentResult(
      sent: json['sent'] == true,
      expireMinutes: _nonNegativeInt(json['expire_minutes'], fallback: 5),
      resendAfter: _nonNegativeInt(json['resend_after'], fallback: 60),
      debugCode: rawDebugCode == null || rawDebugCode.isEmpty
          ? null
          : rawDebugCode,
    );
  }

  static int _nonNegativeInt(Object? value, {required int fallback}) {
    final parsed = value is num ? value.toInt() : int.tryParse('$value');
    if (parsed == null || parsed < 0) return fallback;
    return parsed;
  }
}

/// 公开的注册开关与模式。
class RegistrationStatus {
  const RegistrationStatus({required this.enabled, required this.mode});

  /// 后端是否允许自助注册。
  final bool enabled;

  /// 当前注册模式。
  final RegistrationMode mode;

  /// 只有开关和模式都明确开放时才展示注册表单。
  bool get canRegister => enabled && mode == RegistrationMode.open;

  /// 解析 `/auth/registration-status` 响应；缺字段时安全地按关闭处理。
  factory RegistrationStatus.fromJson(Map<String, dynamic> json) {
    return RegistrationStatus(
      enabled: json['enabled'] == true,
      mode: RegistrationMode.fromApi(json['mode']?.toString()),
    );
  }
}
