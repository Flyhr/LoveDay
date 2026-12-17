import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
  Injectable,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { ZodValidationException } from 'nestjs-zod';
import { ApiError, PublicErrorCode } from './api-error';

interface HttpResponse {
  headersSent: boolean;
  setHeader: (name: string, value: string) => void;
  status: (statusCode: number) => HttpResponse;
  json: (body: unknown) => void;
}

interface RequestWithLog {
  id?: string;
  log?: {
    warn: (context: object, message: string) => void;
    error: (context: object, message: string) => void;
  };
}

interface ZodIssueLike {
  path?: Array<string | number>;
  message?: string;
}

const SAFE_MESSAGES: Record<PublicErrorCode, string> = {
  VALIDATION_ERROR: '请求参数不合法',
  INVALID_CODE: '验证码错误、已过期或已使用',
  EMAIL_TAKEN: '邮箱已注册',
  INVALID_CREDENTIALS: '邮箱或密码错误',
  INVALID_REFRESH_TOKEN: '登录状态已失效，请重新登录',
  UNAUTHENTICATED: '登录状态已失效',
  NOT_FOUND: '资源不存在',
  INVALID_CURSOR: '分页游标无效，请从第一页重新加载',
  VERSION_CONFLICT: '版本冲突，请重新加载后再提交',
  ORIGINAL_ENTRY_UNAVAILABLE: '原日记当前不可写入，无法恢复附件',
  ATTACHMENT_LIMIT_EXCEEDED: '原日记附件数量已达上限',
  MEDIA_NOT_READY: '附件尚未就绪，暂不能引用',
  MEDIA_IN_USE: '附件仍被日记使用（含最近删除），暂不能删除',
  MEDIA_STATE_CONFLICT: '附件状态已变化，请刷新后重试',
  FILE_TOO_LARGE: '附件过大，请压缩或更换文件',
  QUOTA_EXCEEDED: '日常存储空间不足，请清理后重试',
  RECYCLE_BIN_QUOTA_EXCEEDED: '回收站空间不足，请确认永久删除放不下的附件',
  UNSUPPORTED_MEDIA_TYPE: '附件格式不支持，请更换文件',
  ENTRY_NOT_DELETED: '日记不在最近删除中',
  PURGE_EXPIRED: '日记已超过可恢复期限',
  CONFIRMATION_INVALID: '确认信息无效或已过期',
  ACTIVE_COUPLE_NOTEBOOK_EXISTS: '已有活跃情侣日记本，暂不能接受邀请',
  IDEMPOTENCY_CONFLICT: '相同幂等键对应了不同的请求',
  RATE_LIMITED: '请求过于频繁，请稍后重试',
  INTERNAL_ERROR: '服务器内部错误，请稍后重试',
  SERVICE_UNAVAILABLE: '服务暂时不可用，请稍后重试',
};

@Catch()
@Injectable()
export class ApiExceptionFilter implements ExceptionFilter {
  catch(exception: unknown, host: ArgumentsHost): void {
    const context = host.switchToHttp();
    const response = context.getResponse<HttpResponse>();
    const request = context.getRequest<RequestWithLog>();
    if (response.headersSent) {
      return;
    }

    const requestId =
      typeof request.id === 'string' && request.id.length > 0
        ? request.id
        : randomUUID();

    let status = 500;
    let code: PublicErrorCode = 'INTERNAL_ERROR';
    let details: unknown;
    let retryAfterSeconds: number | undefined;

    if (exception instanceof ApiError) {
      status = exception.status;
      code = exception.code;
      details = exception.details;
      retryAfterSeconds = exception.retryAfterSeconds;
    } else if (exception instanceof ZodValidationException) {
      status = 400;
      code = 'VALIDATION_ERROR';
      details = validationDetails(exception);
    } else if (exception instanceof HttpException) {
      const mapped = mapHttpStatus(exception.getStatus());
      status = mapped.status;
      code = mapped.code;
      if (status === 429 || status === 503) {
        retryAfterSeconds = 1;
      }
    } else {
      const clientStatus = httpStatusOf(exception);
      if (clientStatus !== undefined && clientStatus >= 400 && clientStatus < 500) {
        const mapped = mapHttpStatus(clientStatus);
        status = mapped.status;
        code = mapped.code;
      }
    }

    if ((status === 429 || status === 503) && retryAfterSeconds === undefined) {
      retryAfterSeconds = 1;
    }

    const message = SAFE_MESSAGES[code];
    if (status >= 500 && status !== 503) {
      request.log?.error(
        {
          status,
          code,
          errorName: errorName(exception),
          errorCode: errorCode(exception),
        },
        'request failed with server error',
      );
    } else if (status === 503) {
      request.log?.warn(
        { status, code, errorName: errorName(exception) },
        'request dependency unavailable',
      );
    } else if (status === 429) {
      request.log?.warn(
        { status, code, retryAfterSeconds },
        'request rate limited',
      );
    }

    if (retryAfterSeconds !== undefined) {
      response.setHeader(
        'Retry-After',
        String(Math.max(1, Math.ceil(retryAfterSeconds))),
      );
    }

    response.status(status).json({
      code,
      message,
      requestId,
      ...(details === undefined ? {} : { details }),
    });
  }
}

function validationDetails(exception: ZodValidationException): unknown {
  const error = exception.getZodError() as { issues?: ZodIssueLike[] };
  const issues = error.issues ?? [];
  return {
    issues: issues.map((issue) => ({
      path: (issue.path ?? []).map(String).join('.'),
      message: issue.message ?? 'invalid value',
    })),
  };
}

function httpStatusOf(exception: unknown): number | undefined {
  if (exception === null || typeof exception !== 'object') {
    return undefined;
  }
  const candidate =
    (exception as { status?: unknown }).status ??
    (exception as { statusCode?: unknown }).statusCode;
  return typeof candidate === 'number' ? candidate : undefined;
}

function mapHttpStatus(status: number): {
  status: number;
  code: PublicErrorCode;
} {
  switch (status) {
    case 400:
      return { status: 400, code: 'VALIDATION_ERROR' };
    case 401:
      return { status: 401, code: 'UNAUTHENTICATED' };
    case 403:
      return { status: 404, code: 'NOT_FOUND' };
    case 404:
      return { status: 404, code: 'NOT_FOUND' };
    case 413:
    case 415:
      return { status: 400, code: 'VALIDATION_ERROR' };
    case 429:
      return { status: 429, code: 'RATE_LIMITED' };
    case 503:
      return { status: 503, code: 'SERVICE_UNAVAILABLE' };
    default:
      return status >= 400 && status < 500
        ? { status: 400, code: 'VALIDATION_ERROR' }
        : { status: 500, code: 'INTERNAL_ERROR' };
  }
}

function errorName(exception: unknown): string {
  return exception instanceof Error ? exception.name : typeof exception;
}

function errorCode(exception: unknown): string | undefined {
  if (
    exception !== null &&
    typeof exception === 'object' &&
    'code' in exception &&
    typeof (exception as { code?: unknown }).code === 'string'
  ) {
    return (exception as { code: string }).code;
  }
  return undefined;
}
