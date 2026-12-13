import { createZodDto } from 'nestjs-zod';
import { z } from 'zod';

export { parseIdempotencyKey as parseMediaIdempotencyKey } from '../common/idempotency-key';

const displayNameSchema = z
  .string()
  .refine((name) => {
    if (
      [...name].length > 255 ||
      name !== name.trim() ||
      /[\\/:\p{Cc}\p{Cs}\p{Zl}\p{Zp}\p{Bidi_Control}]/u.test(name)
    ) {
      return false;
    }
    const dot = name.lastIndexOf('.');
    return dot > 0 && dot < name.length - 1 && /[^.\s]/u.test(name.slice(0, dot));
  }, { message: 'invalid file name' });

export const mediaInitSchema = z
  .object({
    notebookId: z.uuid(),
    checksumSha256: z.string().regex(/^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$/),
    kind: z.enum(['IMAGE', 'AUDIO', 'VIDEO', 'FILE']),
    mimeType: z.string().refine((value) => [...value].length <= 100),
    sizeBytes: z.number().min(1).refine(Number.isInteger),
    displayName: displayNameSchema.optional(),
  })
  .strict()
  .refine(
    (value) =>
      value.kind === 'FILE'
        ? value.displayName !== undefined
        : !('displayName' in value),
    { path: ['displayName'], message: 'displayName is required only for FILE' },
  );

export class MediaInitDto extends createZodDto(mediaInitSchema) {}

export type MediaKind = 'IMAGE' | 'AUDIO' | 'VIDEO' | 'FILE';
export type MediaStatus =
  | 'RESERVED'
  | 'PROCESSING'
  | 'READY'
  | 'FAILED'
  | 'DELETING'
  | 'DELETED';
export type MediaThumbStatus = 'PENDING' | 'READY' | 'FAILED' | 'NOT_APPLICABLE';

// GET 与后续 202 响应用同一显式字段集，禁止直接展开数据库行。
export interface Media {
  notebookId: string;
  id: string;
  kind: MediaKind;
  mimeType: string;
  sizeBytes: number;
  displayName: string | null;
  status: MediaStatus;
  version: number;
  failureCode: string | null;
  width: number | null;
  height: number | null;
  durationMs: number | null;
  thumbnailUrl: string | null;
  thumbStatus: MediaThumbStatus;
  thumbFailureCode: string | null;
  createdAt: string;
}

export const mediaIdParamSchema = z.object({
  id: z.uuid(),
});

export class MediaIdParamDto extends createZodDto(mediaIdParamSchema) {}

const mediaVersionValueSchema = z
  .string()
  .refine(
    (value) => /^[1-9][0-9]*$/.test(value) && String(Number(value)) === value,
  )
  .transform(Number)
  .refine(Number.isSafeInteger);

export const mediaVersionQuerySchema = z
  .object({
    version: mediaVersionValueSchema,
  })
  .strict();

export class MediaVersionQueryDto extends createZodDto(
  mediaVersionQuerySchema,
) {}
