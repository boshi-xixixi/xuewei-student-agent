/// 运行环境配置。
///
/// 社区版不内置任何官方服务器。Android 模拟器默认通过 10.0.2.2 访问宿主机，
/// iOS 模拟器和桌面调试可改为 127.0.0.1，真机则传入局域网或 HTTPS 域名。
///
/// 构建示例：
/// `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1`
/// USB 真机可执行 `adb reverse tcp:8000 tcp:8000` 后改用 127.0.0.1；
/// 局域网真机可传入电脑地址：
/// `--dart-define=API_BASE_URL=http://192.168.x.x:8000/api/v1`
/// 正式发布应使用有效 HTTPS 域名，不要关闭证书校验。
abstract final class AppConfig {
  /// API 根地址（包含 /api/v1）
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1',
  );

  /// 是否继续使用本地 Mock 数据。默认关闭，即连接真实后端。
  static const bool useMockData = bool.fromEnvironment(
    'USE_MOCK',
    defaultValue: false,
  );

  /// 是否把演示字幕作为最终转写保存。
  /// 默认关闭，避免把界面演示文本污染真实课堂记录。
  static const bool saveDemoTranscript = bool.fromEnvironment(
    'SAVE_DEMO_TRANSCRIPT',
    defaultValue: false,
  );

  /// 网络超时
  static const Duration connectTimeout = Duration(seconds: 10);
  static const Duration receiveTimeout = Duration(seconds: 20);
}
