export type PublicErrorCode =
  | 'VALIDATION_ERROR'
  | 'UNAUTHENTICATED'
  | 'NOT_FOUND'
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
