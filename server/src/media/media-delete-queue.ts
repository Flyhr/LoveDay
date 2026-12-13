import { sql, type Kysely } from 'kysely';
import type { Database, JobStatus } from '../database/schema';

const MAX_ATTEMPTS = 5;
const LEASE_SECONDS = 120;
const BACKOFF_SECONDS = [30, 120, 600, 1800] as const;
const LEASE_EXPIRED_ERROR = 'LEASE_EXPIRED';
const DELETE_FAILED_ERROR = 'MEDIA_DELETE_FAILED';
const MAX_ATTEMPTS_ERROR = 'MAX_ATTEMPTS_EXCEEDED';

interface JobRow {
  id: string;
  media_id: string;
  attempts: number;
  status: JobStatus;
}

export interface MediaDeleteClaim {
  jobId: string;
  mediaId: string;
  attempts: number;
}

export interface MediaDeleteAlert {
  jobId: string;
  mediaId: string;
  attempts: number;
  reason: 'LEASE_EXPIRED' | 'DELETE_FAILED';
}

export interface MediaDeleteRecoveryResult {
  requeued: number;
  alerts: MediaDeleteAlert[];
}

export type MediaDeleteFailureResult =
  | { outcome: 'RETRY_SCHEDULED' }
  | { outcome: 'EXHAUSTED'; alert: MediaDeleteAlert }
  | { outcome: 'LEASE_LOST' };

export async function claimMediaDeleteJob(
  database: Kysely<Database>,
): Promise<MediaDeleteClaim | null> {
  return database.transaction().execute(async (transaction) => {
    const candidate = await sql<{ id: string; media_id: string; attempts: number }>`
      SELECT id, media_id, attempts
      FROM jobs
      WHERE kind = 'DELETE_MEDIA'
        AND status = 'PENDING'
        AND run_after <= now()
        AND attempts < ${MAX_ATTEMPTS}
      ORDER BY run_after, id
      FOR UPDATE SKIP LOCKED
      LIMIT 1
    `.execute(transaction);

    const job = candidate.rows[0];
    if (!job) {
      return null;
    }

    const claimed = await sql<{ id: string; media_id: string; attempts: number }>`
      UPDATE jobs
      SET status = 'RUNNING',
          attempts = attempts + 1,
          locked_until = now() + make_interval(secs => ${LEASE_SECONDS}::int),
          last_error_code = NULL
      WHERE id = ${job.id}
        AND kind = 'DELETE_MEDIA'
        AND status = 'PENDING'
        AND attempts = ${job.attempts}
      RETURNING id, media_id, attempts
    `.execute(transaction);

    const row = claimed.rows[0];
    if (!row) {
      return null;
    }
    return {
      jobId: row.id,
      mediaId: row.media_id,
      attempts: row.attempts,
    };
  });
}

export async function recoverExpiredMediaDeleteJobs(
  database: Kysely<Database>,
): Promise<MediaDeleteRecoveryResult> {
  const result = await sql<JobRow>`
    UPDATE jobs
    SET status = CASE
          WHEN attempts >= ${MAX_ATTEMPTS} THEN 'FAILED'
          ELSE 'PENDING'
        END,
        locked_until = NULL,
        run_after = CASE
          WHEN attempts >= ${MAX_ATTEMPTS} THEN run_after
          ELSE COALESCE(locked_until, now()) + make_interval(secs => CASE
            WHEN attempts <= 1 THEN ${BACKOFF_SECONDS[0]}::int
            WHEN attempts = 2 THEN ${BACKOFF_SECONDS[1]}::int
            WHEN attempts = 3 THEN ${BACKOFF_SECONDS[2]}::int
            ELSE ${BACKOFF_SECONDS[3]}::int
          END)
        END,
        last_error_code = CASE
          WHEN attempts >= ${MAX_ATTEMPTS} THEN ${MAX_ATTEMPTS_ERROR}
          ELSE ${LEASE_EXPIRED_ERROR}
        END
    WHERE kind = 'DELETE_MEDIA'
      AND status = 'RUNNING'
      AND (locked_until IS NULL OR locked_until <= now())
    RETURNING id, media_id, attempts, status
  `.execute(database);

  const alerts: MediaDeleteAlert[] = [];
  let requeued = 0;
  for (const row of result.rows) {
    if (row.status === 'FAILED') {
      alerts.push({
        jobId: row.id,
        mediaId: row.media_id,
        attempts: row.attempts,
        reason: 'LEASE_EXPIRED',
      });
    } else {
      requeued += 1;
    }
  }

  return { requeued, alerts };
}

export async function failMediaDeleteAttempt(
  database: Kysely<Database>,
  job: MediaDeleteClaim,
): Promise<MediaDeleteFailureResult> {
  const result = await sql<JobRow>`
    UPDATE jobs
    SET status = CASE
          WHEN attempts >= ${MAX_ATTEMPTS} THEN 'FAILED'
          ELSE 'PENDING'
        END,
        locked_until = NULL,
        run_after = CASE
          WHEN attempts >= ${MAX_ATTEMPTS} THEN run_after
          ELSE now() + make_interval(secs => CASE
            WHEN attempts <= 1 THEN ${BACKOFF_SECONDS[0]}::int
            WHEN attempts = 2 THEN ${BACKOFF_SECONDS[1]}::int
            WHEN attempts = 3 THEN ${BACKOFF_SECONDS[2]}::int
            ELSE ${BACKOFF_SECONDS[3]}::int
          END)
        END,
        last_error_code = CASE
          WHEN attempts >= ${MAX_ATTEMPTS} THEN ${MAX_ATTEMPTS_ERROR}
          ELSE ${DELETE_FAILED_ERROR}
        END
    WHERE id = ${job.jobId}
      AND kind = 'DELETE_MEDIA'
      AND status = 'RUNNING'
      AND attempts = ${job.attempts}
      AND locked_until IS NOT NULL
      AND locked_until > now()
    RETURNING id, media_id, attempts, status
  `.execute(database);

  const row = result.rows[0];
  if (!row) {
    return { outcome: 'LEASE_LOST' };
  }
  if (row.status === 'PENDING') {
    return { outcome: 'RETRY_SCHEDULED' };
  }
  return {
    outcome: 'EXHAUSTED',
    alert: {
      jobId: row.id,
      mediaId: row.media_id,
      attempts: row.attempts,
      reason: 'DELETE_FAILED',
    },
  };
}
