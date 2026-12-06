import { createZodDto, ZodValidationException } from 'nestjs-zod';
import { z } from 'zod';
import { normalizedEmailSchema } from './auth-codes.dto';

const passwordSchema = z.string().min(10).max(128);
const loginPasswordSchema = z.string().min(1).max(128);
const verificationCodeSchema = z.string().regex(/^[0-9]{6}$/);
const challengeIdSchema = z.uuid();

export const registerSchema = z
  .object({
    email: normalizedEmailSchema,
    password: passwordSchema,
    challengeId: challengeIdSchema,
    code: verificationCodeSchema,
  })
  .strict();

export class RegisterDto extends createZodDto(registerSchema) {}

export const loginSchema = z
  .object({
    email: normalizedEmailSchema,
    password: loginPasswordSchema,
  })
  .strict();

export class LoginDto extends createZodDto(loginSchema) {}

export const refreshSchema = z
  .object({
    refreshToken: z.string().min(32).max(512),
  })
  .strict();

export class RefreshDto extends createZodDto(refreshSchema) {}

export const resetPasswordSchema = z
  .object({
    email: normalizedEmailSchema,
    newPassword: passwordSchema,
    challengeId: challengeIdSchema,
    code: verificationCodeSchema,
  })
  .strict();

export class ResetPasswordDto extends createZodDto(resetPasswordSchema) {}

export const tokenPairSchema = z
  .object({
    accessToken: z.string().min(1),
    refreshToken: z.string().min(1),
    tokenType: z.literal('Bearer'),
    expiresIn: z.literal(900),
  })
  .strict();

export type TokenPair = z.infer<typeof tokenPairSchema>;

export interface UserProfile {
  id: string;
  email: string;
  displayName: string;
  version: number;
  createdAt: string;
}

export const registrationIdempotencyKeySchema = z.string().min(16).max(128);

export function parseRegistrationIdempotencyKey(value: unknown): string {
  const result = registrationIdempotencyKeySchema.safeParse(value);
  if (!result.success) {
    throw new ZodValidationException(result.error);
  }
  return result.data;
}
