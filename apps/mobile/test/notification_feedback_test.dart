/// 通知反馈请求契约测试：防止领域枚举与后端 useful/useless 不一致。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/data/local/token_store.dart';
import 'package:xuewei_mobile/data/remote/api_client.dart';
import 'package:xuewei_mobile/data/remote/http_repositories.dart';
import 'package:xuewei_mobile/domain/models.dart';

/// 只实现令牌读取接口；测试不会写入 Keychain。
class _FakeTokenStore extends TokenStore {
  _FakeTokenStore() : super(_FakeSecureStorage());

  @override
  Future<String?> readAccess() async => 'test-access-token';

  @override
  Future<DateTime?> readAccessExpiry() async => null;
}

/// 内存安全存储假实现，避免测试调用 Keychain / EncryptedSharedPreferences。
class _FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

void main() {
  test('无用反馈发送后端约定的 useless，而不是 not_useful', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final requestFuture = server.first;

    final client = ApiClient(_FakeTokenStore());
    // ApiClient 使用编译期 API 地址；这里替换 Dio 拦截器之外的基础地址，
    // 通过公开 dio 字段指向本地测试服务器，不修改生产配置。
    client.dio.options.baseUrl = 'http://127.0.0.1:${server.port}/api/v1';
    final repository = HttpNudgeRepository(client);

    final sendFuture = repository.feedback('notice-1', NudgeFeedback.useless);
    final request = await requestFuture;
    final body = await utf8.decoder.bind(request).join();

    expect(request.method, 'POST');
    expect(request.uri.path, '/api/v1/notifications/notice-1/feedback');
    expect(jsonDecode(body), <String, dynamic>{'feedback': 'useless'});
    request.response.headers.contentType = ContentType.json;
    request.response.write('{}');
    await request.response.close();
    await sendFuture;
  });
}
