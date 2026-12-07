export type PublicErrorCode =
  | 'VALIDATION_ERROR'
  | 'INVALID_CODE'
  | 'EMAIL_TAKEN'
  | 'INVALID_CREDENTIALS'
  | 'INVALID_REFRESH_TOKEN'
  | 'UNAUTHENTICATED'
  | 'NOT_FOUND'
  | 'INVALID_CURSOR'
  | 'IDEMPOTENCY_CONFLICT'
  | 'RATE_LIMITED'
  | 'INTERNAL_ERROR'
  | 'SERVICE_UNAVAILABLE';

export class ApiError extends Error {
  constructor(
    readonly code: PublicErrorCode,
    readonly status: number,
    message: string,
    readonly retryAfterSeconds?: number,
    readonly details?: unknown,
  ) {
    super(message);
    this.name = 'ApiError';
  }
}

export function serviceUnavailable(): ApiError {
  return new ApiError(
    'SERVICE_UNAVAILABLE',
    503,
    '服务暂时不可用，请稍后重试',
    1,
  );
}

export function rateLimited(retryAfterSeconds: number): ApiError {
  return new ApiError(
    'RATE_LIMITED',
    429,
    '请求过于频繁，请稍后重试',
    Math.max(1, Math.ceil(retryAfterSeconds)),
  );
}

export function invalidCode(): ApiError {
  return new ApiError('INVALID_CODE', 400, '验证码错误、已过期或已使用');
}

export function emailTaken(): ApiError {
  return new ApiError('EMAIL_TAKEN', 409, '邮箱已注册');
}

export function invalidCredentials(): ApiError {
  return new ApiError('INVALID_CREDENTIALS', 401, '邮箱或密码错误');
}

export function invalidRefreshToken(): ApiError {
  return new ApiError('INVALID_REFRESH_TOKEN', 401, '登录状态已失效，请重新登录');
}

export function unauthenticated(): ApiError {
  return new ApiError('UNAUTHENTICATED', 401, '登录状态已失效');
}

export function invalidCursor(): ApiError {
  return new ApiError(
    'INVALID_CURSOR',
    400,
    '分页游标无效，请从第一页重新加载',
  );
}

export function idempotencyConflict(): ApiError {
  return new ApiError(
    'IDEMPOTENCY_CONFLICT',
    409,
    '相同幂等键对应了不同的请求',
  );
}
