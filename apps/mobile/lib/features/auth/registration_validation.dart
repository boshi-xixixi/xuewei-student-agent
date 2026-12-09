/// 学委 · 注册表单本地校验
library;

/// 注册表单校验结果；返回 null 表示通过，否则返回可直接展示的中文提示。
abstract final class RegistrationValidation {
  /// 校验邮箱。后端使用 EmailStr，前端只拦截明显缺失或格式错误的输入。
  static String? email(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return '请输入邮箱';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return '请输入有效的邮箱地址';
    }
    return null;
  }

  /// 校验密码：至少 8 位，且同时包含字母和数字，与后端规则一致。
  static String? password(String? value) {
    final password = value ?? '';
    final length = password.runes.length;
    if (length < 8) return '密码至少需要 8 位';
    if (length > 128) return '密码不能超过 128 位';
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(password) ||
        !RegExp(r'\p{N}', unicode: true).hasMatch(password)) {
      return '密码需同时包含字母和数字';
    }
    return null;
  }

  /// 校验确认密码，避免两次输入不一致。
  static String? confirmPassword(String password, String? value) {
    final confirmation = value ?? '';
    if (confirmation.isEmpty) return '请再次输入密码';
    if (password != confirmation) return '两次输入的密码不一致';
    return null;
  }

  /// 昵称可选，仅限制与后端一致的最大长度。
  static String? displayName(String? value) {
    if ((value ?? '').trim().length > 80) return '昵称不能超过 80 个字符';
    return null;
  }
}
