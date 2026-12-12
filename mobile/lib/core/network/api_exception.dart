abstract final class ApiErrorCode {
  static const validation = 'VALIDATION_ERROR';
  static const invalidCode = 'INVALID_CODE';
  static const emailTaken = 'EMAIL_TAKEN';
  static const invalidCredentials = 'INVALID_CREDENTIALS';
  static const invalidRefreshToken = 'INVALID_REFRESH_TOKEN';
  static const unauthenticated = 'UNAUTHENTICATED';
  static const notFound = 'NOT_FOUND';
  static const invalidCursor = 'INVALID_CURSOR';
  static const versionConflict = 'VERSION_CONFLICT';
  static const entryNotDeleted = 'ENTRY_NOT_DELETED';
  static const purgeExpired = 'PURGE_EXPIRED';
  static const idempotencyConflict = 'IDEMPOTENCY_CONFLICT';
  static const activeCoupleNotebookExists = 'ACTIVE_COUPLE_NOTEBOOK_EXISTS';
  static const rateLimited = 'RATE_LIMITED';
  static const internalError = 'INTERNAL_ERROR';
  static const serviceUnavailable = 'SERVICE_UNAVAILABLE';
  static const network = 'NETWORK_ERROR';
  static const invalidResponse = 'INVALID_RESPONSE';
}

class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.retryAfterSeconds,
    this.isNetwork = false,
    this.isDefinitelyNotSent = false,
  });

  const ApiException.unauthenticated()
    : code = ApiErrorCode.unauthenticated,
      message = '登录已失效，请重新登录',
      statusCode = 401,
      retryAfterSeconds = null,
      isNetwork = false,
      isDefinitelyNotSent = false;

  final String code;
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;
  final bool isNetwork;

  /// 连接尚未建立就失败，可确认请求未发出。超时或未知结果不置此标记。
  final bool isDefinitelyNotSent;
}
