import { createZodDto } from 'nestjs-zod';
import { z } from 'zod';

export const codeRequestSchema = z
  .object({
    email: z.string().trim().toLowerCase().max(254).email(),
    purpose: z.enum(['REGISTER', 'RESET_PASSWORD']),
  })
  .strict();

export class CodeRequestDto extends createZodDto(codeRequestSchema) {}

export interface CodeSent {
  challengeId: string;
  expiresIn: 600;
}
