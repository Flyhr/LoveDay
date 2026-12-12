import { createZodDto } from 'nestjs-zod';
import { z } from 'zod';

export type NotebookKind = 'PERSONAL' | 'COUPLE';
export type NotebookStatus = 'ACTIVE' | 'ARCHIVED';

export interface Notebook {
  id: string;
  kind: NotebookKind;
  status: NotebookStatus;
  version: number;
  createdAt: string;
  archivedAt: string | null;
}

export interface NotebookPage {
  items: Notebook[];
  nextCursor: string | null;
}

export const listNotebooksQuerySchema = z.object({
  cursor: z.string().max(1024).optional(),
  limit: z.coerce.number().int().min(1).max(100).default(20),
});

export class ListNotebooksQueryDto extends createZodDto(
  listNotebooksQuerySchema,
) {}

export const notebookIdParamSchema = z.object({
  id: z.uuid(),
});

export class NotebookIdParamDto extends createZodDto(
  notebookIdParamSchema,
) {}

export const archiveNotebookQuerySchema = z
  .object({
    version: z.coerce.number().int().min(1),
  })
  .strict();

export class ArchiveNotebookQueryDto extends createZodDto(
  archiveNotebookQuerySchema,
) {}
