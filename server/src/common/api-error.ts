export type PublicErrorCode =
  | 'VALIDATION_ERROR'
  | 'INVALID_CODE'
  | 'EMAIL_TAKEN'
  | 'INVALID_CREDENTIALS'
  | 'INVALID_REFRESH_TOKEN'
  | 'UNAUTHENTICATED'
  | 'NOT_FOUND'
  | 'INVALID_CURSOR'
  | 'VERSION_CONFLICT'
  | 'ORIGINAL_ENTRY_UNAVAILABLE'
  | 'ATTACHMENT_LIMIT_EXCEEDED'
  | 'MEDIA_NOT_READY'
  | 'MEDIA_IN_USE'
  | 'MEDIA_STATE_CONFLICT'
  | 'FILE_TOO_LARGE'
  | 'QUOTA_EXCEEDED'
  | 'RECYCLE_BIN_QUOTA_EXCEEDED'
  | 'UNSUPPORTED_MEDIA_TYPE'
  | 'ENTRY_NOT_DELETED'
  | 'PURGE_EXPIRED'
  | 'CONFIRMATION_INVALID'
  | 'ACTIVE_COUPLE_NOTEBOOK_EXISTS'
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

export function notFound(): ApiError {
  return new ApiError('NOT_FOUND', 404, '资源不存在');
}

export function versionConflict(): ApiError {
  return new ApiError('VERSION_CONFLICT', 409, '版本冲突，请重新加载后再提交');
}

export function mediaNotReady(): ApiError {
  return new ApiError('MEDIA_NOT_READY', 409, '附件尚未就绪，暂不能引用');
}

export function mediaInUse(): ApiError {
  return new ApiError(
    'MEDIA_IN_USE',
    409,
    '附件仍被日记使用（含最近删除），暂不能删除',
  );
}

export function mediaStateConflict(): ApiError {
  return new ApiError('MEDIA_STATE_CONFLICT', 409, '附件状态已变化，请刷新后重试');
}

export function fileTooLarge(): ApiError {
  return new ApiError('FILE_TOO_LARGE', 413, '附件过大，请压缩或更换文件');
}

export function quotaExceeded(): ApiError {
  return new ApiError('QUOTA_EXCEEDED', 413, '日常存储空间不足，请清理后重试');
}

export function recycleBinQuotaExceeded(details: unknown): ApiError {
  return new ApiError(
    'RECYCLE_BIN_QUOTA_EXCEEDED',
    413,
    '回收站空间不足，请确认永久删除放不下的附件',
    undefined,
    details,
  );
}

export function originalEntryUnavailable(): ApiError {
  return new ApiError(
    'ORIGINAL_ENTRY_UNAVAILABLE',
    409,
    '原日记当前不可写入，无法恢复附件',
  );
}

export function attachmentLimitExceeded(): ApiError {
  return new ApiError(
    'ATTACHMENT_LIMIT_EXCEEDED',
    409,
    '原日记附件数量已达上限',
  );
}

export function unsupportedMediaType(): ApiError {
  return new ApiError('UNSUPPORTED_MEDIA_TYPE', 415, '附件格式不支持，请更换文件');
}

export function entryNotDeleted(): ApiError {
  return new ApiError('ENTRY_NOT_DELETED', 409, '日记不在最近删除中');
}

export function purgeExpired(): ApiError {
  return new ApiError('PURGE_EXPIRED', 410, '日记已超过可恢复期限');
}

export function confirmationInvalid(): ApiError {
  return new ApiError('CONFIRMATION_INVALID', 409, '确认信息无效或已过期');
}

export function invalidCursor(): ApiError {
  return new ApiError(
    'INVALID_CURSOR',
    400,
    '分页游标无效，请从第一页重新加载',
  );
}

export function activeCoupleNotebookExists(): ApiError {
  return new ApiError(
    'ACTIVE_COUPLE_NOTEBOOK_EXISTS',
    409,
    '已有活跃情侣日记本，暂不能接受邀请',
  );
}

export function idempotencyConflict(): ApiError {
  return new ApiError(
    'IDEMPOTENCY_CONFLICT',
    409,
    '相同幂等键对应了不同的请求',
  );
}
