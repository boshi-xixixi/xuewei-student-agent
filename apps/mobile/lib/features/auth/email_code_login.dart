/// 邮箱验证码登录的校验、倒计时与错误码辅助函数。
library;

import '../../data/remote/api_client.dart';

/// 验证码表单校验与倒计时纯函数。
abstract final class EmailCodeLoginValidation {
  /// 校验登录邮箱，规则与密码注册保持一致。
  static String? email(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return '请输入邮箱';
    if (email.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return '请输入有效的邮箱地址';
    }
    return null;
  }

  /// 验证码固定为六位数字。
  static String? code(String? value) {
    final code = value?.trim() ?? '';
    if (code.isEmpty) return '请输入验证码';
    if (!RegExp(r'^\d{6}$').hasMatch(code)) return '验证码为 6 位数字';
    return null;
  }

  /// 倒计时逐秒递减，最小为零。
  static int decrementCountdown(int seconds) => seconds > 0 ? seconds - 1 : 0;

  /// 从 429 的 details 或中文 message 中提取重发等待时间。
  static int? retryAfterSeconds(Object error) {
    if (apiErrorCode(error) != 'RATE_LIMITED') return null;
    final details = error is ApiException ? error.details : null;
    if (details is Map) {
      for (final key in <String>[
        'resend_after',
        'retry_after',
        'retry_after_seconds',
      ]) {
        final seconds = _positiveSeconds(details[key]);
        if (seconds != null) return seconds;
      }
    }
    final message = apiErrorMessage(error);
    final match = RegExp(r'(\d+)\s*秒').firstMatch(message);
    if (match != null) return _positiveSeconds(match.group(1));
    return null;
  }

  static int? _positiveSeconds(Object? value) {
    final seconds = value is num ? value.toInt() : int.tryParse('$value');
    if (seconds == null || seconds <= 0) return null;
    return seconds.clamp(1, 3600);
  }
}
