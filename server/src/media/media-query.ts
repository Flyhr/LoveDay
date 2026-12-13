import { sql, type Kysely } from 'kysely';
import type { Database } from '../database/schema';
import { mediaHasNoEntryReferencesCondition } from '../entries/entry-access';
import { readableNotebookCondition } from '../notebooks/notebook-access';
import { readableMediaCondition } from './media-query-access';

// 单条参数化查询。可读条件已排除回收站与只有墓碑引用的媒体；
// DELETED 在这里显式过滤，DELETING 仅允许仍有日记本读权限的上传人查看。
// object_key/thumbnail_key 与 unbound_expired 只供后续签发路由内部核对，
// 公开详情仍由 toMedia 的显式字段映射，不展开数据库行。
export function readableMediaQuery(
  database: Kysely<Database>,
  userId: string,
  mediaId: string,
) {
  return database
    .selectFrom('media')
    .select([
      'id',
      'notebook_id',
      'kind',
      'mime_type',
      'size_bytes',
      'display_name',
      'object_key',
      'thumbnail_key',
      'status',
      'version',
      'failure_code',
      'width',
      'height',
      'duration_ms',
      'thumb_status',
      'thumb_failure_code',
      'created_at',
      sql<boolean>`(
        "media"."first_ready_at" is not null
        and "media"."first_bound_at" is null
        and "media"."first_ready_at"
          <= statement_timestamp() - interval '168 hours'
        and ${mediaHasNoEntryReferencesCondition(
          sql.ref<string>('media.id'),
          sql.ref<string>('media.notebook_id'),
        )}
      )`.as('unbound_expired'),
    ])
    .where('media.id', '=', mediaId)
    .where('media.status', '<>', 'DELETED')
    .where(
      sql<boolean>`(
        "media"."status" <> 'DELETING'
        or (
          "media"."uploader_user_id" = ${userId}
          and ${readableNotebookCondition(
            userId,
            sql.ref<string>('media.notebook_id'),
          )}
        )
      )`,
    )
    .where(readableMediaCondition(userId));
}
