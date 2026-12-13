import { sql, type Expression } from 'kysely';
import {
  coupleNotebookMemberCondition,
  coupleNotebookMemberPredicate,
  personalNotebookOwnedCondition,
  personalNotebookOwnedPredicate,
} from '../notebooks/notebook-access';

// 读取调用方已联结的未别名 entries 与 notebooks 表。个人本要求本所有者
// 同时是日记作者；情侣本以成员资格为准，归档后成员仍可读取。
export function readableEntryPredicate(userId: string): Expression<boolean> {
  return sql<boolean>`(
    (${personalNotebookOwnedPredicate(userId)}
      and "entries"."author_user_id" = ${userId})
    or ${coupleNotebookMemberPredicate(userId)}
  )`;
}

// 任一 entry_media 引用都算已绑定，包括只由墓碑日记留下的引用。
export function mediaHasNoEntryReferencesCondition(
  mediaId: Expression<string>,
  notebookId: Expression<string>,
): Expression<boolean> {
  return sql<boolean>`not exists (
    select 1
    from "entry_media"
    where "entry_media"."media_id" = ${mediaId}
      and "entry_media"."notebook_id" = ${notebookId}
  )`;
}

// 已绑定条件：同一日记本内至少有一篇引用该媒体且仍可读的非墓碑日记。
// 只有墓碑引用时不满足，不能回退为未绑定。
export function readableEntryReferencingMediaCondition(
  userId: string,
  mediaId: Expression<string>,
  notebookId: Expression<string>,
): Expression<boolean> {
  return sql<boolean>`exists (
    select 1
    from "entry_media"
    inner join "entries"
      on "entries"."id" = "entry_media"."entry_id"
      and "entries"."notebook_id" = "entry_media"."notebook_id"
    where "entry_media"."media_id" = ${mediaId}
      and "entry_media"."notebook_id" = ${notebookId}
      and "entries"."deleted_at" is null
      and (
        (${personalNotebookOwnedCondition(
          userId,
          sql.ref<string>('entries.notebook_id'),
        )}
          and "entries"."author_user_id" = ${userId})
        or ${coupleNotebookMemberCondition(
          userId,
          sql.ref<string>('entries.notebook_id'),
        )}
      )
  )`;
}
