/// 启动与请求性能相关的缓存契约测试。
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/data/local/token_store.dart';
import 'package:xuewei_mobile/data/remote/api_client.dart';

/// 带读取次数统计的内存安全存储，避免访问真实 Keychain。
class _CountingSecureStorage extends FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};
  int readCount = 0;

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readCount++;
    return values[key];
  }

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

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }
}

void main() {
  test('令牌读取会合并并发首次访问并复用内存缓存', () async {
    final storage = _CountingSecureStorage();
    storage.values['xuewei_access_token'] = 'access-1';
    storage.values['xuewei_access_expires_at'] = '2026-12-05T12:00:00.000Z';
    storage.values['xuewei_refresh_token'] = 'refresh-1';
    final store = TokenStore(storage);

    final snapshots = await Future.wait<String?>(<Future<String?>>[
      store.readAccess(),
      store.readAccess(),
      store.readAccessExpiry().then((value) => value?.toIso8601String()),
    ]);

    expect(snapshots[0], 'access-1');
    expect(snapshots[1], 'access-1');
    expect(snapshots[2], '2026-12-05T12:00:00.000Z');
    // access 与 expiry 各读一次；并发调用不能造成重复平台读取。
    expect(storage.readCount, 2);

    expect(await store.readAccess(), 'access-1');
    expect(await store.readRefresh(), 'refresh-1');
    expect(storage.readCount, 3);

    await store.save(
      accessToken: 'access-2',
      refreshToken: 'refresh-2',
      accessExpiresAt: DateTime.utc(2026, 12, 6),
    );
    expect(await store.readAccess(), 'access-2');
    expect(await store.readRefresh(), 'refresh-2');
    expect(storage.readCount, 3);

    await store.clear();
    expect(await store.readAccess(), isNull);
    expect(await store.readRefresh(), isNull);
  });

  test('相同并发 GET 共用请求，完成后的刷新仍会重新请求', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    var requestCount = 0;

    server.listen((request) async {
      requestCount++;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'ok': true}));
      await request.response.close();
    });

    final client = ApiClient(
      TokenStore(_CountingSecureStorage()),
      baseUrl: 'http://127.0.0.1:${server.port}/api/v1',
    );

    final results = await Future.wait<Map<String, dynamic>>(
      <Future<Map<String, dynamic>>>[
        client.get<Map<String, dynamic>>(
          '/today',
          query: <String, dynamic>{'a': '1', 'b': '2'},
        ),
        client.get<Map<String, dynamic>>(
          '/today',
          query: <String, dynamic>{'b': '2', 'a': '1'},
        ),
      ],
    );

    expect(results.every((item) => item['ok'] == true), isTrue);
    expect(requestCount, 1);

    await client.get<Map<String, dynamic>>('/today');
    expect(requestCount, 2);
  });

  test('refresh 失败时通知会话失效，避免停在协议检查错误页', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      request.response.statusCode = 401;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode(<String, dynamic>{
          'error': <String, dynamic>{'code': 'UNAUTHORIZED', 'message': '请先登录'},
        }),
      );
      await request.response.close();
    });

    var expiredCount = 0;
    final storage = _CountingSecureStorage();
    storage.values['xuewei_access_token'] = 'expired-access';
    storage.values['xuewei_refresh_token'] = 'expired-refresh';
    final client = ApiClient(
      TokenStore(storage),
      onSessionExpired: () async => expiredCount++,
      baseUrl: 'http://127.0.0.1:${server.port}/api/v1',
    );

    await expectLater(
      client.get<Map<String, dynamic>>('/users/me/legal-status'),
      throwsA(isA<DioException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(expiredCount, 1);
  });
}
