/// 统一 HTTP 客户端：Bearer 注入、错误转换、单飞刷新令牌。
library;

import 'dart:async';

import 'package:dio/dio.dart';

import '../../core/config.dart';
import '../local/token_store.dart';

/// 后端业务异常，保留稳定错误码与 request_id 便于排查
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.requestId,
    this.details,
  });

  final String code;
  final String message;
  final int? statusCode;
  final String? requestId;
  final Object? details;

  /// 是否为登录失效且无法自动恢复
  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// API 客户端
class ApiClient {
  ApiClient(this.tokens, {this.onSessionExpired, String? baseUrl}) {
    final resolvedBaseUrl = baseUrl ?? AppConfig.apiBaseUrl;
    _dio = Dio(
      BaseOptions(
        baseUrl: resolvedBaseUrl,
        connectTimeout: AppConfig.connectTimeout,
        receiveTimeout: AppConfig.receiveTimeout,
        headers: const <String, Object>{
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        validateStatus: (status) => status != null && status < 400,
      ),
    );
    _dio.interceptors.add(
      InterceptorsWrapper(onRequest: _onRequest, onError: _onError),
    );
    _authDio = Dio(
      BaseOptions(
        baseUrl: resolvedBaseUrl,
        connectTimeout: AppConfig.connectTimeout,
        receiveTimeout: AppConfig.receiveTimeout,
        headers: const <String, Object>{'Content-Type': 'application/json'},
      ),
    );
  }

  final TokenStore tokens;

  /// refresh 也失败时通知全局登录状态；由 Provider 层清除会话并跳转登录页。
  final Future<void> Function()? onSessionExpired;

  late final Dio _dio;

  /// 登录、刷新使用的独立客户端；复用连接池，避免每次请求新建 Dio。
  late final Dio _authDio;

  /// 正在进行的刷新。所有并发 401 共用同一个 Future，避免 refresh 重放。
  Future<bool>? _refreshFuture;

  /// 进行中的相同 GET 请求。完成后立即移除，不做长期数据缓存。
  final Map<String, Future<Object?>> _inflightGets =
      <String, Future<Object?>>{};

  /// 上一次会话失效通知时间，避免并发 401 重复清 token、重复跳登录。
  DateTime? _lastSessionExpiredNoticeAt;

  /// 最近一次 refresh 是否被服务端明确拒绝；网络失败不能据此退出登录。
  bool _refreshRejected = false;

  /// 暴露底层 Dio 给文件上传等需要单独配置的场景
  Dio get dio => _dio;

  /// 普通 GET。
  ///
  /// 同一时刻完全相同的并发 GET 共用一个网络 Future；页面刷新发生在旧请求
  /// 结束后时仍会重新拉取，因此不会影响待办、通知等数据的实时性。
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? query,
    Options? options,
  }) {
    if (options != null) {
      return _getOnce<T>(path, query: query, options: options);
    }

    final key = _getRequestKey(path, query);
    final pending = _inflightGets[key];
    if (pending != null) return pending.then((data) => data as T);

    final future = _getOnce<Object?>(path, query: query);
    _inflightGets[key] = future;
    future.then<void>(
      (_) => _removeInflightGet(key, future),
      onError: (Object _) => _removeInflightGet(key, future),
    );
    return future.then((data) => data as T);
  }

  /// 实际执行一次 GET 并返回响应体。
  Future<T> _getOnce<T>(
    String path, {
    Map<String, dynamic>? query,
    Options? options,
  }) async {
    final response = await _dio.get<Object?>(
      path,
      queryParameters: query,
      options: options,
    );
    return response.data as T;
  }

  /// 只移除自己对应的请求，避免新请求被旧请求的完成回调误删。
  void _removeInflightGet(String key, Future<Object?> future) {
    if (identical(_inflightGets[key], future)) _inflightGets.remove(key);
  }

  /// 生成稳定的请求键；Query 的顺序不影响“同一请求”的判断。
  String _getRequestKey(String path, Map<String, dynamic>? query) {
    if (query == null || query.isEmpty) return path;
    final keys = query.keys.toList()..sort();
    final params = keys.map((key) => '$key=${query[key]}').join('&');
    return '$path?$params';
  }

  /// POST
  Future<T> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Options? options,
  }) async {
    final response = await _dio.post<Object?>(
      path,
      data: data,
      queryParameters: query,
      options: options,
    );
    return response.data as T;
  }

  /// PATCH
  Future<T> patch<T>(String path, {Object? data}) async {
    final response = await _dio.patch<Object?>(path, data: data);
    return response.data as T;
  }

  /// PUT；可选查询参数用于按周保存等资源定位。
  Future<T> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
  }) async {
    final response = await _dio.put<Object?>(
      path,
      data: data,
      queryParameters: query,
    );
    return response.data as T;
  }

  /// DELETE；可携带密码等确认请求体，204 无响应体时返回 null。
  Future<T?> delete<T>(String path, {Object? data}) async {
    final response = await _dio.delete<Object?>(path, data: data);
    return response.data as T?;
  }

  /// 登录/刷新等不需要 Token 的请求使用独立 Dio，避免递归拦截。
  Future<Map<String, dynamic>> authPost(
    String path, {
    required Map<String, dynamic> data,
  }) async {
    try {
      final response = await _authDio.post<Object?>(path, data: data);
      return _asMap(response.data);
    } on DioException catch (error) {
      throw _mapError(error);
    }
  }

  /// 注册状态等公开认证 GET，不携带令牌，也不触发登录失效流程。
  Future<Map<String, dynamic>> authGet(String path) async {
    try {
      final response = await _authDio.get<Object?>(path);
      return _asMap(response.data);
    } on DioException catch (error) {
      throw _mapError(error);
    }
  }

  /// 为每个请求附加 access token；临近过期时先刷新。
  Future<void> _onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      var access = await tokens.readAccess();
      final expiry = await tokens.readAccessExpiry();
      final shouldRefresh =
          expiry != null &&
          DateTime.now().toUtc().isAfter(
            expiry.subtract(const Duration(seconds: 60)),
          );
      if (shouldRefresh) {
        final refreshed = await _ensureRefresh();
        if (refreshed) access = await tokens.readAccess();
      }
      if (access != null && access.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $access';
      }
      handler.next(options);
    } on Object {
      // 读取安全存储失败时不阻断请求，由后端返回 401 后走统一登录失效处理。
      handler.next(options);
    }
  }

  /// 401 时合并刷新；只有刷新成功才重放原请求。
  Future<void> _onError(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final status = error.response?.statusCode;
    final path = error.requestOptions.path;
    final isAuthEndpoint =
        path.contains('/auth/login') ||
        path.contains('/auth/refresh') ||
        path.contains('/auth/register');

    if (status != 401 || isAuthEndpoint) {
      handler.reject(_withApiError(error));
      return;
    }

    try {
      final refreshed = await _ensureRefresh();
      if (!refreshed) {
        // 只有服务端明确拒绝 refresh（401）才清除登录态；断网或超时
        // 仍保留 token，恢复网络后允许自动重试。
        if (_refreshRejected) {
          final now = DateTime.now();
          final last = _lastSessionExpiredNoticeAt;
          if (onSessionExpired != null &&
              (last == null || now.difference(last).inSeconds >= 3)) {
            _lastSessionExpiredNoticeAt = now;
            unawaited(onSessionExpired!.call());
          }
        }
        handler.reject(_withApiError(error));
        return;
      }
      final access = await tokens.readAccess();
      final options = error.requestOptions;
      options.headers['Authorization'] = 'Bearer $access';
      final response = await _dio.fetch<Object?>(options);
      handler.resolve(response);
    } on Object {
      handler.reject(_withApiError(error));
    }
  }

  /// 同一时刻只执行一次 refresh；失败后清除令牌。
  Future<bool> _ensureRefresh() {
    return _refreshFuture ??= _doRefresh().whenComplete(() {
      _refreshFuture = null;
    });
  }

  /// 使用 refresh token 换取新令牌对
  Future<bool> _doRefresh() async {
    _refreshRejected = false;
    final refresh = await tokens.readRefresh();
    if (refresh == null || refresh.isEmpty) {
      _refreshRejected = true;
      return false;
    }
    try {
      final json = await authPost(
        '/auth/refresh',
        data: <String, dynamic>{
          'refresh_token': refresh,
          'platform': 'flutter',
        },
      );
      await tokens.save(
        accessToken: json['access_token'] as String,
        refreshToken: json['refresh_token'] as String,
        accessExpiresAt: DateTime.tryParse(
          json['access_expires_at'] as String? ?? '',
        ),
      );
      return true;
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
        _refreshRejected = true;
        await tokens.clear();
      }
      return false;
    } on Object {
      // 网络暂时不可用时保留 refresh token，下次启动还能重试。
      return false;
    }
  }

  /// 把 Dio 异常转换为中文业务异常
  DioException _withApiError(DioException error) {
    final apiError = _mapError(error);
    return DioException(
      requestOptions: error.requestOptions,
      response: error.response,
      type: error.type,
      error: apiError,
      message: apiError.message,
    );
  }

  /// 解析统一错误体；网络错误给出可操作提示
  ApiException _mapError(DioException error) {
    final data = error.response?.data;
    if (data is Map && data['error'] is Map) {
      final body = data['error'] as Map;
      return ApiException(
        code: body['code']?.toString() ?? 'API_ERROR',
        message: body['message']?.toString() ?? '请求失败，请稍后重试',
        statusCode: error.response?.statusCode,
        requestId: body['request_id']?.toString(),
        details: body['details'],
      );
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return ApiException(
        code: 'TIMEOUT',
        message: '网络超时，请稍后重试',
        statusCode: error.response?.statusCode,
      );
    }
    if (error.type == DioExceptionType.connectionError) {
      return const ApiException(
        code: 'CONNECTION_ERROR',
        message: '无法连接服务器，请检查网络后重试',
      );
    }
    return ApiException(
      code: 'NETWORK_ERROR',
      message: '网络异常，请稍后重试',
      statusCode: error.response?.statusCode,
    );
  }

  static Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const ApiException(code: 'BAD_RESPONSE', message: '服务器响应格式不正确');
  }
}

/// 提取后端稳定错误码；网络异常或普通异常返回 null。
String? apiErrorCode(Object error) {
  if (error is ApiException) return error.code;
  if (error is DioException && error.error is ApiException) {
    return (error.error as ApiException).code;
  }
  return null;
}

/// 把任意异常转成可展示文案
String apiErrorMessage(Object error) {
  if (error is DioException && error.error is ApiException) {
    return (error.error as ApiException).message;
  }
  if (error is ApiException) return error.message;
  return error.toString().replaceFirst('Exception: ', '');
}
