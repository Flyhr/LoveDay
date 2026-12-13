import { randomUUID } from 'node:crypto';
import { sql, type Transaction } from 'kysely';
import type { Database } from '../database/schema';

type MediaJobToEnqueue =
  | { kind: 'VALIDATE_MEDIA' }
  | { kind: 'DELETE_MEDIA'; runAfter: Date }
  | { kind: 'THUMBNAIL_MEDIA' }
  | { kind: 'CLEANUP_QUARANTINE'; runAfter: Date };

export async function enqueueMediaJob(
  transaction: Transaction<Database>,
  mediaId: string,
  job: MediaJobToEnqueue,
): Promise<void> {
  await transaction
    .insertInto('jobs')
    .values({
      id: randomUUID(),
      user_id: null,
      media_id: mediaId,
      export_id: null,
      email_outbox_id: null,
      kind: job.kind,
      status: 'PENDING',
      attempts: 0,
      run_after:
        job.kind === 'DELETE_MEDIA' || job.kind === 'CLEANUP_QUARANTINE'
          ? job.runAfter
          : sql<Date>`statement_timestamp()`,
      locked_until: null,
      last_error_code: null,
      created_at: sql<Date>`statement_timestamp()`,
    })
    .onConflict((conflict) =>
      conflict
        .columns(['media_id', 'kind'])
        // 与 jobs_media_active_unique 的部分索引谓词保持一致。
        .where(
          sql<boolean>`media_id is not null and status in ('PENDING','RUNNING')`,
        )
        .doNothing(),
    )
    .execute();
}
