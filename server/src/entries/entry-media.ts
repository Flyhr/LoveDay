import { sql, type Kysely, type Transaction } from 'kysely';
import { mediaNotReady, notFound } from '../common/api-error';
import type { Database } from '../database/schema';
import {
  imageObjectKey,
  imageThumbnailObjectKey,
  signMediaDownload,
} from '../media/media-download-signer';
import type { MediaKind, MediaStatus } from '../media/media.dto';
import type { MediaSummary } from './entries.dto';

export interface LockedMediaRow {
  id: string;
  notebook_id: string;
  uploader_user_id: string | null;
  kind: MediaKind;
  mime_type: string;
  size_bytes: string;
  display_name: string | null;
  status: MediaStatus;
  version: number;
  created_at: Date;
  first_ready_at: Date | null;
  first_bound_at: Date | null;
  in_recycle_bin: boolean;
  reserved_expired: boolean;
  unbound_ready_expired: boolean;
}

export type DatabaseOrTransaction = Kysely<Database> | Transaction<Database>;

export async function lockMediaRowsByIds(
  transaction: Transaction<Database>,
  mediaIds: readonly string[],
): Promise<Map<string, LockedMediaRow>> {
  const ids = [...new Set(mediaIds)].sort();
  if (ids.length === 0) {
    return new Map();
  }

  const rows = await transaction
    .selectFrom('media')
    .select([
      'id',
      'notebook_id',
      'uploader_user_id',
      'kind',
      'mime_type',
      'size_bytes',
      'display_name',
      'status',
      'version',
      'created_at',
      'first_ready_at',
      'first_bound_at',
      sql<boolean>`exists (
        select 1
        from "media_recycle_bin"
        where "media_recycle_bin"."media_id" = "media"."id"
      )`.as('in_recycle_bin'),
      sql<boolean>`"media"."created_at" + interval '24 hours' <= clock_timestamp()`.as(
        'reserved_expired',
      ),
      sql<boolean>`(
        "media"."status" = 'READY'
        and "media"."first_ready_at" is not null
        and "media"."first_bound_at" is null
        and "media"."first_ready_at" <= clock_timestamp() - interval '168 hours'
        and not exists (
          select 1
          from "entry_media"
          where "entry_media"."media_id" = "media"."id"
            and "entry_media"."notebook_id" = "media"."notebook_id"
        )
      )`.as('unbound_ready_expired'),
    ])
    .where('media.id', 'in', ids)
    .orderBy('media.id', 'asc')
    .forUpdate()
    .execute();

  return new Map(rows.map((row) => [row.id, row]));
}

export function assertBindableMedia(
  locked: Map<string, LockedMediaRow>,
  mediaIds: readonly string[],
  userId: string,
  notebookId: string,
): void {
  for (const mediaId of mediaIds) {
    const row = locked.get(mediaId);
    if (
      row === undefined ||
      row.notebook_id !== notebookId ||
      row.uploader_user_id !== userId ||
      row.in_recycle_bin
    ) {
      throw notFound();
    }
    if (row.status === 'READY') {
      if (row.unbound_ready_expired) {
        throw notFound();
      }
      continue;
    }
    if (row.status === 'RESERVED') {
      if (row.reserved_expired) {
        throw notFound();
      }
      throw mediaNotReady();
    }
    if (row.status === 'PROCESSING' || row.status === 'FAILED') {
      throw mediaNotReady();
    }
    // DELETING / DELETED 不属于可读可绑定的有效媒体。
    throw notFound();
  }
}

export async function readEntryMediaIds(
  transaction: Transaction<Database>,
  entryId: string,
): Promise<string[]> {
  const rows = await transaction
    .selectFrom('entry_media')
    .select('media_id')
    .where('entry_id', '=', entryId)
    .orderBy('position', 'asc')
    .execute();
  return rows.map((row) => row.media_id);
}

export async function insertEntryMediaRows(
  transaction: Transaction<Database>,
  notebookId: string,
  entryId: string,
  mediaIds: readonly string[],
): Promise<void> {
  if (mediaIds.length === 0) {
    return;
  }
  await transaction
    .insertInto('entry_media')
    .values(
      mediaIds.map((mediaId, position) => ({
        notebook_id: notebookId,
        entry_id: entryId,
        media_id: mediaId,
        position,
      })),
    )
    .execute();
}

// 仅在此媒体尚无任何 entry_media 引用且 first_bound_at 仍为空时写入首次绑定时间；
// 旧行或已绑定媒体不按本次请求时间回填或改写。
export async function markFirstBoundIfNeeded(
  transaction: Transaction<Database>,
  notebookId: string,
  mediaId: string,
): Promise<void> {
  await transaction
    .updateTable('media')
    .set({ first_bound_at: sql<Date>`clock_timestamp()` })
    .where('id', '=', mediaId)
    .where('notebook_id', '=', notebookId)
    .where('first_bound_at', 'is', null)
    .where(({ not, exists, selectFrom }) =>
      not(
        exists(
          selectFrom('entry_media')
            .select('entry_media.media_id')
            .whereRef('entry_media.media_id', '=', 'media.id')
            .whereRef('entry_media.notebook_id', '=', 'media.notebook_id'),
        ),
      ),
    )
    .execute();
}

export async function loadEntryMediaSummaries(
  database: DatabaseOrTransaction,
  entryIds: readonly string[],
  signThumbnails: boolean,
): Promise<Map<string, MediaSummary[]>> {
  const grouped = new Map<string, MediaSummary[]>();
  const uniqueEntryIds = [...new Set(entryIds)];
  if (uniqueEntryIds.length === 0) {
    return grouped;
  }

  const rows = await database
    .selectFrom('entry_media')
    .innerJoin('media', (join) =>
      join
        .onRef('media.id', '=', 'entry_media.media_id')
        .onRef('media.notebook_id', '=', 'entry_media.notebook_id'),
    )
    .select([
      'entry_media.entry_id',
      'media.id',
      'media.notebook_id',
      'media.kind',
      'media.mime_type',
      'media.size_bytes',
      'media.display_name',
      'media.width',
      'media.height',
      'media.duration_ms',
      'media.thumb_status',
      'media.status',
      'media.object_key',
      'media.thumbnail_key',
    ])
    .where('entry_media.entry_id', 'in', uniqueEntryIds)
    .orderBy('entry_media.entry_id', 'asc')
    .orderBy('entry_media.position', 'asc')
    .execute();

  const now = new Date();
  const summaries = await Promise.all(
    rows.map(async (row): Promise<{ entryId: string; summary: MediaSummary }> => {
      let thumbnailUrl: string | null = null;
      if (
        signThumbnails &&
        row.kind === 'IMAGE' &&
        row.status === 'READY' &&
        row.thumb_status === 'READY' &&
        row.object_key === imageObjectKey(row.notebook_id, row.id) &&
        row.thumbnail_key === imageThumbnailObjectKey(row.notebook_id, row.id)
      ) {
        const signed = await signMediaDownload(
          {
            notebookId: row.notebook_id,
            mediaId: row.id,
            kind: 'thumbnail',
          },
          now,
        );
        thumbnailUrl = signed.downloadUrl;
      }

      return {
        entryId: row.entry_id,
        summary: {
          id: row.id,
          kind: row.kind,
          mimeType: row.mime_type,
          sizeBytes: Number(row.size_bytes),
          displayName: row.display_name,
          width: row.width,
          height: row.height,
          durationMs: row.duration_ms,
          thumbnailUrl,
          thumbStatus: row.thumb_status,
        },
      };
    }),
  );

  for (const { entryId, summary } of summaries) {
    const list = grouped.get(entryId);
    if (list === undefined) {
      grouped.set(entryId, [summary]);
    } else {
      list.push(summary);
    }
  }
  return grouped;
}

export function stripEntryMediaThumbnailUrls<T extends { media: MediaSummary[] }>(
  entry: T,
): T {
  return {
    ...entry,
    media: entry.media.map((item) => ({ ...item, thumbnailUrl: null })),
  };
}
