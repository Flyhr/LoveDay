import { ApiError, serviceUnavailable } from './api-error';
import { ConfigurationError } from './configuration-error';

const DEPENDENCY_CODES = new Set([
  '28000',
  '28P01',
  '3D000',
  '42501',
  '42703',
  '42P01',
  '53300',
  '57P01',
  '57P02',
  '57P03',
  'ECONNREFUSED',
  'ECONNRESET',
  'EHOSTUNREACH',
  'ENOTFOUND',
  'ETIMEDOUT',
]);

export function isDependencyError(error: unknown): boolean {
  if (error instanceof ConfigurationError) {
    return true;
  }
  if (error === null || typeof error !== 'object') {
    return false;
  }

  const code = (error as { code?: unknown }).code;
  if (typeof code === 'string') {
    if (code.startsWith('08') || DEPENDENCY_CODES.has(code)) {
      return true;
    }
  }

  const cause = (error as { cause?: unknown }).cause;
  return cause !== undefined && cause !== error && isDependencyError(cause);
}

export function isUniqueViolation(error: unknown): boolean {
  if (error === null || typeof error !== 'object') {
    return false;
  }
  if ((error as { code?: unknown }).code === '23505') {
    return true;
  }

  const cause = (error as { cause?: unknown }).cause;
  return cause !== undefined && cause !== error && isUniqueViolation(cause);
}

export function rethrowDependencyError(error: unknown): never {
  if (error instanceof ApiError) {
    throw error;
  }
  if (isDependencyError(error)) {
    throw serviceUnavailable();
  }
  throw error;
}
