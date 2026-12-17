import { createZodDto } from 'nestjs-zod';
import { z } from 'zod';
import { parseIdempotencyKey } from '../common/idempotency-key';

const notebookIdSchema = z.uuid();
const sqlDateSchema = z.iso
  .date()
  .refine((value) => value >= '0001-01-01', { message: 'invalid date' });
const monthSchema = z
  .string()
  .regex(/^\d{4}-(0[1-9]|1[0-2])$/)
  .refine((value) => value >= '0001-01', { message: 'invalid month' });
const cursorSchema = z.string().max(1024);
const searchTextSchema = z
  .string()
  .max(100)
  .refine((value) => !value.includes('\u0000'), { message: 'invalid text' });
const limitSchema = z.coerce.number().int().min(1).max(100).default(20);

export const listEntriesQuerySchema = z
  .object({
    notebookId: notebookIdSchema,
    from: sqlDateSchema.optional(),
    to: sqlDateSchema.optional(),
    q: searchTextSchema.optional(),
    cursor: cursorSchema.optional(),
    limit: limitSchema,
  })
  .superRefine((value, context) => {
    if (
      value.from !== undefined &&
      value.to !== undefined &&
      value.from > value.to
    ) {
      context.addIssue({
        code: 'custom',
        path: ['from'],
        message: 'from must not be after to',
      });
    }
  });

export class ListEntriesQueryDto extends createZodDto(
  listEntriesQuerySchema,
) {}

export const listDeletedEntriesQuerySchema = z.object({
  notebookId: notebookIdSchema,
  cursor: cursorSchema.optional(),
  limit: limitSchema,
});

export class ListDeletedEntriesQueryDto extends createZodDto(
  listDeletedEntriesQuerySchema,
) {}

export const listOfflineEntriesQuerySchema = z.object({
  notebookId: notebookIdSchema,
  cursor: cursorSchema.optional(),
  limit: z.coerce.number().int().min(1).max(50).default(25),
});

export class ListOfflineEntriesQueryDto extends createZodDto(
  listOfflineEntriesQuerySchema,
) {}

export const entryIdParamSchema = z.object({
  id: z.uuid(),
});

export class EntryIdParamDto extends createZodDto(entryIdParamSchema) {}

export const calendarQuerySchema = z.object({
  notebookId: notebookIdSchema,
  month: monthSchema,
});

export class CalendarQueryDto extends createZodDto(calendarQuerySchema) {}

const noNul = (value: string) => !value.includes('\u0000');
const titleSchema = z
  .string()
  .max(120)
  .refine(noNul, { message: 'invalid text' });
const bodySchema = z
  .string()
  .max(20000)
  .refine(noNul, { message: 'invalid text' })
  .refine((value) => value.trim().length > 0, {
    message: 'body must contain non-whitespace text',
  });
const mediaIdsSchema = z
  .array(z.uuid())
  .max(20)
  .refine((ids) => new Set(ids).size === ids.length, {
    message: 'mediaIds must be unique',
  });

export const createEntrySchema = z
  .object({
    notebookId: notebookIdSchema,
    recordDate: sqlDateSchema,
    title: titleSchema,
    body: bodySchema,
    mediaIds: mediaIdsSchema,
  })
  .strict();

export class CreateEntryDto extends createZodDto(createEntrySchema) {}

export const updateEntrySchema = z
  .object({
    recordDate: sqlDateSchema,
    title: titleSchema,
    body: bodySchema,
    mediaIds: mediaIdsSchema,
    replaceMedia: z.boolean().optional(),
    permanentDeleteMediaIds: mediaIdsSchema.optional(),
    confirmationToken: z.string().min(32).max(512).optional(),
    version: z.number().int().min(1),
  })
  .strict()
  .superRefine((value, context) => {
    if (value.replaceMedia !== true && value.mediaIds.length > 0) {
      context.addIssue({
        code: 'custom',
        path: ['replaceMedia'],
        message: 'replaceMedia must be true when mediaIds is not empty',
      });
    }
    if (
      value.permanentDeleteMediaIds !== undefined &&
      value.permanentDeleteMediaIds.length > 0 &&
      value.confirmationToken === undefined
    ) {
      context.addIssue({
        code: 'custom',
        path: ['confirmationToken'],
        message: 'confirmationToken is required for permanent deletion',
      });
    }
  });

export class UpdateEntryDto extends createZodDto(updateEntrySchema) {}

export const entryVersionQuerySchema = z
  .object({
    version: z.coerce.number().int().min(1),
  })
  .strict();

export class EntryVersionQueryDto extends createZodDto(
  entryVersionQuerySchema,
) {}

export function parseEntryIdempotencyKey(value: unknown): string {
  return parseIdempotencyKey(value);
}

export interface MediaSummary {
  id: string;
  kind: 'IMAGE' | 'AUDIO' | 'VIDEO' | 'FILE';
  mimeType: string;
  sizeBytes: number;
  displayName: string | null;
  width: number | null;
  height: number | null;
  durationMs: number | null;
  thumbnailUrl: string | null;
  thumbStatus: 'PENDING' | 'READY' | 'FAILED' | 'NOT_APPLICABLE';
}

export interface EntrySummary {
  notebookId: string;
  isAuthor: boolean;
  authorDisplayName: string | null;
  id: string;
  recordDate: string;
  title: string;
  bodyPreview: string;
  media: MediaSummary[];
  version: number;
  createdAt: string;
  updatedAt: string;
}

export interface EntryPage {
  items: EntrySummary[];
  nextCursor: string | null;
}

export interface Entry {
  notebookId: string;
  isAuthor: boolean;
  authorDisplayName: string | null;
  id: string;
  recordDate: string;
  title: string;
  body: string;
  media: MediaSummary[];
  version: number;
  createdAt: string;
  updatedAt: string;
}

export interface DeletedEntrySummary extends EntrySummary {
  deletedAt: string;
  purgeAfter: string;
}

export interface DeletedEntryPage {
  items: DeletedEntrySummary[];
  nextCursor: string | null;
}

export interface OfflineEntry {
  id: string;
  notebookId: string;
  recordDate: string;
  title: string;
  body: string;
  version: number;
  createdAt: string;
  updatedAt: string;
  isAuthor: boolean;
}

export interface OfflineEntryPage {
  items: OfflineEntry[];
  nextCursor: string | null;
}

export interface CalendarDay {
  date: string;
  count: number;
}

export interface Calendar {
  month: string;
  days: CalendarDay[];
}
