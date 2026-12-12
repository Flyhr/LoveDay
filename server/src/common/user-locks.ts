import { Transaction } from 'kysely';
import { notFound } from './api-error';
import { Database } from '../database/schema';

export interface LockedUser {
  id: string;
  deletion_requested_at: Date | null;
}

export async function lockActiveUserForMediaUpload(
  transaction: Transaction<Database>,
  uploaderUserId: string,
): Promise<void> {
  const uploader = await transaction
    .selectFrom('users')
    .select('id')
    .where('id', '=', uploaderUserId)
    .where('deletion_requested_at', 'is', null)
    .forNoKeyUpdate()
    .executeTakeFirst();
  if (!uploader) {
    throw notFound();
  }
}

export async function lockUsersInIdOrder(
  transaction: Transaction<Database>,
  userIds: readonly string[],
): Promise<Map<string, LockedUser>> {
  const sortedIds = [...new Set(userIds)].sort(compareUuid);
  const locked = new Map<string, LockedUser>();

  for (const userId of sortedIds) {
    const user = await transaction
      .selectFrom('users')
      .select(['id', 'deletion_requested_at'])
      .where('id', '=', userId)
      .forUpdate()
      .executeTakeFirst();
    if (!user) {
      throw notFound();
    }
    locked.set(user.id, user);
  }

  return locked;
}

function compareUuid(left: string, right: string): number {
  if (left < right) {
    return -1;
  }
  if (left > right) {
    return 1;
  }
  return 0;
}
