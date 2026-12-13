import { sql, type Kysely } from 'kysely';
import type { Database } from '../database/schema';
import { readableNotebookCondition } from '../notebooks/notebook-access';
import { readableMediaCondition } from './media-query-access';

// 单条参数化查询。可读条件已排除回收站与只有墓碑引用的媒体；
// DELETED 在这里显式过滤，DELETING 仅允许仍有日记本读权限的上传人查看。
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
      'status',
      'version',
      'failure_code',
      'width',
      'height',
      'duration_ms',
      'thumb_status',
      'thumb_failure_code',
      'created_at',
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
