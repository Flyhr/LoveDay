import { sql, type Expression } from 'kysely';

// 这些谓词读取调用方已联结的未别名 notebooks 表。不限制 archived_at：
// 归档情侣本仍保留成员读取资格。
export function personalNotebookOwnedPredicate(
  userId: string,
): Expression<boolean> {
  return sql<boolean>`(
    "notebooks"."kind" = 'PERSONAL'
    and "notebooks"."owner_user_id" = ${userId}
  )`;
}

export function coupleNotebookMemberPredicate(
  userId: string,
): Expression<boolean> {
  return sql<boolean>`(
    "notebooks"."kind" = 'COUPLE'
    and exists (
      select 1
      from "notebook_members"
      where "notebook_members"."notebook_id" = "notebooks"."id"
        and "notebook_members"."user_id" = ${userId}
    )
  )`;
}

export function readableNotebookPredicate(
  userId: string,
): Expression<boolean> {
  return sql<boolean>`(
    ${personalNotebookOwnedPredicate(userId)}
    or ${coupleNotebookMemberPredicate(userId)}
  )`;
}

export function personalNotebookOwnedCondition(
  userId: string,
  notebookId: Expression<string>,
): Expression<boolean> {
  return sql<boolean>`exists (
    select 1
    from "notebooks"
    where "notebooks"."id" = ${notebookId}
      and ${personalNotebookOwnedPredicate(userId)}
  )`;
}

export function coupleNotebookMemberCondition(
  userId: string,
  notebookId: Expression<string>,
): Expression<boolean> {
  return sql<boolean>`exists (
    select 1
    from "notebooks"
    where "notebooks"."id" = ${notebookId}
      and ${coupleNotebookMemberPredicate(userId)}
  )`;
}

export function readableNotebookCondition(
  userId: string,
  notebookId: Expression<string>,
): Expression<boolean> {
  return sql<boolean>`exists (
    select 1
    from "notebooks"
    where "notebooks"."id" = ${notebookId}
      and ${readableNotebookPredicate(userId)}
  )`;
}
