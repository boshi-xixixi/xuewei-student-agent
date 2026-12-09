/// 登录令牌的安全存储。
///
/// access/refresh token 只写入系统 Keychain / EncryptedSharedPreferences，
/// 不写日志，也不放入普通 SharedPreferences。
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 令牌存储。
///
/// 安全存储通过系统 Keychain / EncryptedSharedPreferences 读写，频繁调用有
/// 明显的平台通道开销。这里在内存中缓存当前令牌，并合并并发首次读取；
/// 登录、刷新和退出时同步更新缓存，避免每个 API 请求都读取两次磁盘。
class TokenStore {
  TokenStore(this._storage);

  final FlutterSecureStorage _storage;

  static const _accessKey = 'xuewei_access_token';
  static const _refreshKey = 'xuewei_refresh_token';
  static const _accessExpiryKey = 'xuewei_access_expires_at';

  /// access token 与过期时间共用一次加载，避免两个并发请求重复读取。
  Future<({String? token, DateTime? expiry})>? _accessSnapshot;

  /// refresh token 的进行中或已完成读取。
  Future<String?>? _refreshToken;

  /// 保存登录或刷新后的令牌，并立即更新内存缓存。
  Future<void> save({
    required String accessToken,
    required String refreshToken,
    DateTime? accessExpiresAt,
  }) async {
    final expiryUtc = accessExpiresAt?.toUtc();
    await Future.wait(<Future<void>>[
      _storage.write(key: _accessKey, value: accessToken),
      _storage.write(key: _refreshKey, value: refreshToken),
      _storage.write(
        key: _accessExpiryKey,
        value: expiryUtc?.toIso8601String(),
      ),
    ]);
    _accessSnapshot = Future.value((token: accessToken, expiry: expiryUtc));
    _refreshToken = Future.value(refreshToken);
  }

  /// 读取 access token；首次读取后复用内存值。
  Future<String?> readAccess() async {
    final snapshot = await _loadAccessSnapshot();
    return snapshot.token;
  }

  /// 读取 refresh token；首次读取后复用内存值。
  Future<String?> readRefresh() => _loadRefreshToken();

  /// access token 的过期时间；旧版本没有记录时返回 null。
  Future<DateTime?> readAccessExpiry() async {
    final snapshot = await _loadAccessSnapshot();
    return snapshot.expiry;
  }

  /// 清除全部登录信息，并丢弃内存中的旧令牌。
  Future<void> clear() async {
    await Future.wait(<Future<void>>[
      _storage.delete(key: _accessKey),
      _storage.delete(key: _refreshKey),
      _storage.delete(key: _accessExpiryKey),
    ]);
    _accessSnapshot = Future.value((token: null, expiry: null));
    _refreshToken = Future.value();
  }

  /// 加载 access token 与过期时间；读取失败时允许后续请求重新尝试。
  Future<({String? token, DateTime? expiry})> _loadAccessSnapshot() async {
    final pending = _accessSnapshot;
    if (pending != null) return pending;

    final future = _readAccessSnapshotFromStorage();
    _accessSnapshot = future;
    try {
      return await future;
    } on Object {
      if (identical(_accessSnapshot, future)) _accessSnapshot = null;
      rethrow;
    }
  }

  /// 并行读取 access token 和过期时间，减少首次加载等待。
  Future<({String? token, DateTime? expiry})>
  _readAccessSnapshotFromStorage() async {
    final values = await Future.wait<String?>(<Future<String?>>[
      _storage.read(key: _accessKey),
      _storage.read(key: _accessExpiryKey),
    ]);
    final rawExpiry = values[1];
    return (
      token: values[0],
      expiry: rawExpiry == null ? null : DateTime.tryParse(rawExpiry),
    );
  }

  /// 加载 refresh token；读取失败时清除进行中状态以便重试。
  Future<String?> _loadRefreshToken() async {
    final pending = _refreshToken;
    if (pending != null) return pending;

    final future = _storage.read(key: _refreshKey);
    _refreshToken = future;
    try {
      return await future;
    } on Object {
      if (identical(_refreshToken, future)) _refreshToken = null;
      rethrow;
    }
  }
}
