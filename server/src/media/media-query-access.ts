import { sql, type Expression } from 'kysely';
import {
  mediaHasNoEntryReferencesCondition,
  readableEntryReferencingMediaCondition,
} from '../entries/entry-access';
import { readableNotebookCondition } from '../notebooks/notebook-access';

// 条件用于未别名的 media 查询，只判定授权，不选择列，也不决定
// DELETING/DELETED 等媒体状态的可见性。
// 回收站条目一律排除。未绑定要求上传人本人、没有任何日记引用且仍可读
// 该本；已绑定要求存在同本可读的非墓碑日记。只有墓碑引用时两段都不成立，
// 不会回退为未绑定。
export function readableMediaCondition(userId: string): Expression<boolean> {
  return sql<boolean>`(
    not exists (
      select 1
      from "media_recycle_bin"
      where "media_recycle_bin"."media_id" = "media"."id"
    )
    and (
      (
        "media"."uploader_user_id" = ${userId}
        and ${mediaHasNoEntryReferencesCondition(
          sql.ref<string>('media.id'),
          sql.ref<string>('media.notebook_id'),
        )}
        and ${readableNotebookCondition(
          userId,
          sql.ref<string>('media.notebook_id'),
        )}
      )
      or ${readableEntryReferencingMediaCondition(
        userId,
        sql.ref<string>('media.id'),
        sql.ref<string>('media.notebook_id'),
      )}
    )
  )`;
}
