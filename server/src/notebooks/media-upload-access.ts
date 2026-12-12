import type { Transaction } from 'kysely';
import { notFound } from '../common/api-error';
import { lockActiveUserForMediaUpload } from '../common/user-locks';
import type { Database } from '../database/schema';

// 新建和重放都在取得幂等锁后调用，按归档流程先锁用户再锁日记本。
export async function lockMediaUploadAccess(
  transaction: Transaction<Database>,
  uploaderUserId: string,
  notebookId: string,
): Promise<void> {
  await lockActiveUserForMediaUpload(transaction, uploaderUserId);

  const notebook = await transaction
    .selectFrom('notebooks')
    .select('id')
    .where('id', '=', notebookId)
    .where('archived_at', 'is', null)
    .where((eb) =>
      eb.or([
        eb.and([
          eb('kind', '=', 'PERSONAL'),
          eb('owner_user_id', '=', uploaderUserId),
        ]),
        eb.and([
          eb('kind', '=', 'COUPLE'),
          eb.exists(
            eb.selectFrom('notebook_members')
              .select('notebook_id')
              .whereRef('notebook_id', '=', 'notebooks.id')
              .where('user_id', '=', uploaderUserId),
          ),
        ]),
      ]),
    )
    .forUpdate()
    .executeTakeFirst();
  if (!notebook) {
    throw notFound();
  }
}
