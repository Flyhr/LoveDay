import { sql, Transaction } from 'kysely';
import { Database } from '../database/schema';

// Entry writes, couple invitations and notebook archive share the same
// idempotency_keys primary key, so their first-write lock must be identical.
const IDEMPOTENCY_LOCK_PREFIX = 'entry-write:v1';

export async function lockIdempotencyKey(
  transaction: Transaction<Database>,
  userId: string,
  key: string,
): Promise<void> {
  await sql`select pg_advisory_xact_lock(hashtextextended(${`${IDEMPOTENCY_LOCK_PREFIX}:${userId}:${key}`}, 0))`.execute(
    transaction,
  );
}
