import 'dart:io';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'api_exception.dart';

typedef AccessTokenReader = String? Function();
typedef AccessTokenRefresher = Future<String> Function(String staleAccessToken);
typedef SessionRejectedHandler = void Function(String failedAccessToken);
typedef TransportUnavailableHandler = void Function(String failedAccessToken);

/// 仅确认连接建立阶段就失败；响应头收全前断开等结果不明一律返回 false。
bool isDioTransportDefinitelyNotSent(DioException error) {
  if (error.type == DioExceptionType.connectionTimeout) {
    return true;
  }
  return error.type == DioExceptionType.connectionError &&
      error.error is SocketException;
}

class ApiClient {
  ApiClient({
    required AppConfig config,
    required this.readAccessToken,
    required this.refreshAccessToken,
    required this.onSessionRejected,
    required this.onTransportUnavailable,
  }) : _dio = Dio(
         BaseOptions(
           baseUrl: config.apiOrigin.replace(path: '/api/v1/').toString(),
           connectTimeout: const Duration(seconds: 10),
           sendTimeout: const Duration(seconds: 20),
           receiveTimeout: const Duration(seconds: 20),
           contentType: Headers.jsonContentType,
           responseType: ResponseType.json,
           headers: const {'Accept': Headers.jsonContentType},
         ),
       );

  final Dio _dio;
  final AccessTokenReader readAccessToken;
  final AccessTokenRefresher refreshAccessToken;
  final SessionRejectedHandler onSessionRejected;
  final TransportUnavailableHandler onTransportUnavailable;

  /// 无鉴权的轻量可达性探测；超时或非 200 均视为不可达。
  Future<bool> probeHealth() async {
    try {
      final response = await _dio
          .get<dynamic>(
            'health',
            options: Options(
              method: 'GET',
              sendTimeout: const Duration(seconds: 3),
              receiveTimeout: const Duration(seconds: 3),
              headers: const {'Accept': Headers.jsonContentType},
            ),
          )
          .timeout(const Duration(seconds: 3));
      final data = response.data;
      return response.statusCode == 200 &&
          data is Map &&
          data['status'] == 'ok';
    } on Object {
      return false;
    }
  }

  Future<Map<String, Object?>> getJson(
    String path, {
    Map<String, String>? queryParameters,
    bool authenticated = true,
    Map<String, String>? headers,
  }) async {
    final data = await _request(
      'GET',
      path,
      queryParameters: queryParameters,
      authenticated: authenticated,
      headers: headers,
    );
    return _asJsonMap(data);
  }

  Future<Map<String, Object?>> postJson(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    bool authenticated = true,
    bool allowRefresh = true,
    Map<String, String>? headers,
  }) async {
    final data = await _request(
      'POST',
      path,
      body: body,
      queryParameters: queryParameters,
      authenticated: authenticated,
      allowRefresh: allowRefresh,
      headers: headers,
    );
    return _asJsonMap(data);
  }

  Future<Map<String, Object?>> putJson(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    bool authenticated = true,
    bool allowRefresh = true,
    Map<String, String>? headers,
  }) async {
    final data = await _request(
      'PUT',
      path,
      body: body,
      queryParameters: queryParameters,
      authenticated: authenticated,
      allowRefresh: allowRefresh,
      headers: headers,
    );
    return _asJsonMap(data);
  }

  Future<void> deleteNoContent(
    String path, {
    Map<String, String>? queryParameters,
    bool authenticated = true,
    bool allowRefresh = true,
    Map<String, String>? headers,
  }) async {
    await _request(
      'DELETE',
      path,
      queryParameters: queryParameters,
      authenticated: authenticated,
      allowRefresh: allowRefresh,
      headers: headers,
    );
  }

  Future<void> postNoContent(
    String path, {
    Object? body,
    bool authenticated = true,
    bool allowRefresh = true,
    Map<String, String>? headers,
  }) async {
    await _request(
      'POST',
      path,
      body: body,
      authenticated: authenticated,
      allowRefresh: allowRefresh,
      headers: headers,
    );
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    bool authenticated = true,
    bool allowRefresh = true,
    Map<String, String>? headers,
  }) async {
    String? usedAccess = authenticated ? readAccessToken() : null;
    if (authenticated && usedAccess == null) {
      throw const ApiException.unauthenticated();
    }
    var replayed = false;

    while (true) {
      try {
        final response = await _dio.request<dynamic>(
          path,
          data: body,
          queryParameters: queryParameters,
          options: Options(
            method: method,
            headers: {
              ...?headers,
              if (usedAccess != null) 'Authorization': 'Bearer $usedAccess',
            },
          ),
        );
        return response.data;
      } on DioException catch (error) {
        final apiError = _toApiException(error);
        if (apiError.isNetwork &&
            apiError.isDefinitelyNotSent &&
            authenticated &&
            usedAccess != null) {
          onTransportUnavailable(usedAccess);
        }
        if (!authenticated || !allowRefresh || apiError.statusCode != 401) {
          throw apiError;
        }

        if (replayed) {
          if (usedAccess != null) {
            onSessionRejected(usedAccess);
          }
          throw apiError;
        }

        final currentAccess = readAccessToken();
        if (currentAccess == null) {
          if (usedAccess != null) {
            onSessionRejected(usedAccess);
          }
          throw apiError;
        }

        if (currentAccess != usedAccess) {
          usedAccess = currentAccess;
          replayed = true;
          continue;
        }

        usedAccess = await refreshAccessToken(currentAccess);
        replayed = true;
      }
    }
  }

  ApiException _toApiException(DioException error) {
    final response = error.response;
    if (response == null) {
      return ApiException(
        code: ApiErrorCode.network,
        message: '网络不可用，请检查连接后重试',
        isNetwork: true,
        isDefinitelyNotSent: isDioTransportDefinitelyNotSent(error),
      );
    }

    final status = response.statusCode;
    String? code;
    final data = response.data;
    if (data is Map) {
      final value = data['code'];
      if (value is String && value.isNotEmpty) {
        code = value;
      }
    }

    final retryAfterSeconds = _readRetryAfter(response.headers, status: status);
    final resolvedCode = code ?? ApiErrorCode.invalidResponse;
    return ApiException(
      code: resolvedCode,
      message: _messageFor(resolvedCode, retryAfterSeconds),
      statusCode: status,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  int? _readRetryAfter(Headers headers, {int? status}) {
    final raw = headers.value('retry-after');
    final parsed = raw == null ? null : int.tryParse(raw.trim());
    if (parsed != null && parsed > 0) {
      return parsed;
    }
    if (status == 429 || status == 503) {
      return 1;
    }
    return null;
  }

  String _messageFor(String code, int? retryAfterSeconds) {
    switch (code) {
      case ApiErrorCode.validation:
        return '请检查输入内容';
      case ApiErrorCode.invalidCode:
        return '验证码错误或已过期';
      case ApiErrorCode.emailTaken:
        return '邮箱已注册，请直接登录';
      case ApiErrorCode.invalidCredentials:
        return '邮箱或密码错误';
      case ApiErrorCode.invalidRefreshToken:
      case ApiErrorCode.unauthenticated:
        return '登录已失效，请重新登录';
      case ApiErrorCode.notFound:
        return '内容不存在';
      case ApiErrorCode.invalidCursor:
        return '列表已变化，请重新加载';
      case ApiErrorCode.versionConflict:
        return '内容已更新，请重新加载后再试';
      case ApiErrorCode.entryNotDeleted:
        return '日记未删除，无需恢复';
      case ApiErrorCode.purgeExpired:
        return '日记已超过可恢复期限';
      case ApiErrorCode.idempotencyConflict:
        return '请求状态已变化，请重新获取验证码';
      case ApiErrorCode.activeCoupleNotebookExists:
        return '已有情侣本，请先解绑';
      case ApiErrorCode.rateLimited:
        return '请求过于频繁，${_waitSuffix(retryAfterSeconds)}';
      case ApiErrorCode.serviceUnavailable:
        return '服务暂时不可用，${_waitSuffix(retryAfterSeconds)}';
      case ApiErrorCode.internalError:
        return '服务出现异常，请稍后重试';
      case ApiErrorCode.network:
        return '网络不可用，请检查连接后重试';
      default:
        return '请求失败，请重试';
    }
  }

  String _waitSuffix(int? seconds) {
    if (seconds == null) {
      return '请稍后重试';
    }
    if (seconds >= 60) {
      return '请在 ${(seconds / 60).ceil()} 分钟后重试';
    }
    return '请在 $seconds 秒后重试';
  }

  Map<String, Object?> _asJsonMap(dynamic data) {
    if (data is Map) {
      return data.map((key, value) => MapEntry(key.toString(), value));
    }
    throw const ApiException(
      code: ApiErrorCode.invalidResponse,
      message: '服务返回异常，请稍后重试',
    );
  }
}
