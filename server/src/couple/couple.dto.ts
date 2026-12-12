import { createZodDto } from 'nestjs-zod';
import { z } from 'zod';

export interface CoupleInvitation {
  inviteCode: string;
  expiresAt: string;
}

export const acceptCoupleInvitationSchema = z
  .object({
    inviteCode: z
      .string()
      .min(16)
      .max(128)
      .regex(/^[A-Za-z0-9_-]+$/),
  })
  .strict();

export class AcceptCoupleInvitationDto extends createZodDto(
  acceptCoupleInvitationSchema,
) {}
