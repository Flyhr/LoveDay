import { ZodValidationException } from 'nestjs-zod';
import { z } from 'zod';

const idempotencyKeySchema = z.string().min(16).max(128);

export function parseIdempotencyKey(value: unknown): string {
  const result = idempotencyKeySchema.safeParse(value);
  if (!result.success) {
    throw new ZodValidationException(result.error);
  }
  return result.data;
}
