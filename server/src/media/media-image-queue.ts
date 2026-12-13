import { sql, type Kysely, type Transaction } from 'kysely';
import type {
  Database,
  JobKind,
  JobStatus,
  MediaTable,
} from '../database/schema';

const LEASE_SECONDS = 120;

const IMAGE_JOB_ATTEMPT_LIMITS = {
  VALIDATE_MEDIA: 5,
  THUMBNAIL_MEDIA: 3,
  CLEANUP_QUARANTINE: 5,
} as const;

export type ImageJobKind = keyof typeof IMAGE_JOB_ATTEMPT_LIMITS;

export interface ImageJobClaim {
  jobId: string;
  mediaId: string;
  kind: ImageJobKind;
  attempts: number;
}

// 任务类型与可重试上限共用一份定义，后续失败写回也应调用该函数。
export function imageJobAttemptLimit(kind: ImageJobKind): number {
  return IMAGE_JOB_ATTEMPT_LIMITS[kind];
}

const ATTEMPT_LIMIT_CASE = sql`
  CASE jobs.kind
    WHEN 'VALIDATE_MEDIA' THEN ${imageJobAttemptLimit('VALIDATE_MEDIA')}::int
    WHEN 'THUMBNAIL_MEDIA' THEN ${imageJobAttemptLimit('THUMBNAIL_MEDIA')}::int
    WHEN 'CLEANUP_QUARANTINE' THEN ${imageJobAttemptLimit('CLEANUP_QUARANTINE')}::int
  END
`;

// 单条 UPDATE 同时完成候选选择、任务行锁定和领取写入。只联结媒体表筛选
// IMAGE 媒体；FOR UPDATE OF jobs 只锁任务，不反向锁媒体。按 run_after、id
// 取一条到期任务，租约与到期都用数据库时钟，领取时 attempts 加一。
export async function claimImageJob(
  database: Kysely<Database>,
): Promise<ImageJobClaim | null> {
  const result = await sql<{
    id: string;
    media_id: string;
    kind: ImageJobKind;
    attempts: number;
  }>`
    UPDATE jobs
    SET status = 'RUNNING',
        attempts = attempts + 1,
        locked_until = clock_timestamp() + make_interval(secs => ${LEASE_SECONDS}::int),
        last_error_code = NULL
    WHERE id = (
      SELECT jobs.id
      FROM jobs
      JOIN media ON media.id = jobs.media_id
      WHERE jobs.kind IN (
        'VALIDATE_MEDIA',
        'THUMBNAIL_MEDIA',
        'CLEANUP_QUARANTINE'
      )
        AND jobs.status = 'PENDING'
        AND jobs.run_after <= clock_timestamp()
        AND jobs.attempts < ${ATTEMPT_LIMIT_CASE}
        AND media.kind = 'IMAGE'
      ORDER BY jobs.run_after, jobs.id
      FOR UPDATE OF jobs SKIP LOCKED
      LIMIT 1
    )
    RETURNING id, media_id, kind, attempts
  `.execute(database);

  const row = result.rows[0];
  if (!row) {
    return null;
  }
  return {
    jobId: row.id,
    mediaId: row.media_id,
    kind: row.kind,
    attempts: row.attempts,
  };
}

// 执行前在调用方事务内按“媒体 → 任务”顺序加锁，并复核任务归属、状态、
// 次数、数据库时钟下的租约与到期时间，以及媒体不在回收站。媒体业务状态
// 由调用方判断；这里原样返回数据库媒体行，供执行和写回使用。任一条件
// 不成立返回 undefined，调用方不得执行或写回该任务。
export async function lockImageJob(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
): Promise<MediaTable | undefined> {
  const mediaResult = await sql<MediaTable>`
    SELECT *
    FROM media
    WHERE id = ${claim.mediaId}
      AND kind = 'IMAGE'
    FOR UPDATE
  `.execute(transaction);
  const media = mediaResult.rows[0];
  if (!media) {
    return undefined;
  }

  const jobResult = await sql<{
    id: string;
    media_id: string;
    kind: JobKind;
    status: JobStatus;
    attempts: number;
  }>`
    SELECT id, media_id, kind, status, attempts
    FROM jobs
    WHERE id = ${claim.jobId}
    FOR UPDATE
  `.execute(transaction);
  const job = jobResult.rows[0];
  if (!job) {
    return undefined;
  }

  const timingResult = await sql<{
    lease_active: boolean;
    run_after_reached: boolean;
  }>`
    SELECT
      locked_until IS NOT NULL AND locked_until > clock_timestamp() AS lease_active,
      run_after <= clock_timestamp() AS run_after_reached
    FROM jobs
    WHERE id = ${job.id}
  `.execute(transaction);
  const timing = timingResult.rows[0];
  if (!timing) {
    return undefined;
  }

  const recycleResult = await sql<{ in_recycle_bin: boolean }>`
    SELECT EXISTS (
      SELECT 1
      FROM media_recycle_bin
      WHERE media_recycle_bin.media_id = ${media.id}
    ) AS in_recycle_bin
  `.execute(transaction);
  const recycle = recycleResult.rows[0];

  if (
    job.kind !== claim.kind ||
    job.media_id !== claim.mediaId ||
    job.status !== 'RUNNING' ||
    job.attempts !== claim.attempts ||
    !timing.lease_active ||
    !timing.run_after_reached ||
    !recycle ||
    recycle.in_recycle_bin
  ) {
    return undefined;
  }

  return media;
}
