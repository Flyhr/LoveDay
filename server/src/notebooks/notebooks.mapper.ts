import type { Selectable } from 'kysely';
import type { NotebooksTable } from '../database/schema';
import type { Notebook } from './notebooks.dto';

export type NotebookRow = Pick<
  Selectable<NotebooksTable>,
  'id' | 'kind' | 'version' | 'created_at' | 'archived_at'
>;

export function toNotebook(row: NotebookRow): Notebook {
  return {
    id: row.id,
    kind: row.kind,
    status: row.archived_at === null ? 'ACTIVE' : 'ARCHIVED',
    version: row.version,
    createdAt: row.created_at.toISOString(),
    archivedAt: row.archived_at === null ? null : row.archived_at.toISOString(),
  };
}
