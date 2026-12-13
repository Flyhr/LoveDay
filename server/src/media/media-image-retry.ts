import { sql, type Kysely, type Transaction } from 'kysely';
import type { Database, JobStatus, MediaTable } from '../database/schema';
import { imageCleanupMode } from './media-image-cleanup';
import {
  imageJobAttemptLimit,
  lockImageJob,
  type ImageJobClaim,
  type ImageJobKind,
} from './media-image-queue';
import {
  failImageThumbnail,
  failImageValidation,
  failQuarantineCleanup,
} from './media-image-result';

// 每轮只恢复一小批过期租约，避免单轮处理过多记录和长时间占用连接。
const BATCH_SIZE = 20;

// 这些值只写入 jobs.last_error_code，不对外暴露；与现有邮件、删除 worker
// 的租约恢复标记保持一致，便于运维按同一口径告警。
const LEASE_EXPIRED_ERROR = 'LEASE_EXPIRED';
const MAX_ATTEMPTS_ERROR = 'MAX_ATTEMPTS_EXCEEDED';

// 每次失败后的重试等待时间。校验与隔离清理最多 5 次，缩略图最多 3 次；
// attempts 是领取时已加一的当前尝试序号。
const RETRY_DELAYS_SECONDS: Record<ImageJobKind, readonly number[]> = {
  VALIDATE_MEDIA: [30, 120, 600, 1800],
  THUMBNAIL_MEDIA: [30, 120],
  CLEANUP_QUARANTINE: [30, 120, 600, 1800],
};

const SAFE_FAILURE_CODE = /^[A-Za-z][A-Za-z0-9_]{0,63}$/;

// 调用方分类缺失或携带异常文本时退回固定安全码；与 media-image-result.ts
// 的终态写回使用同一组固定错误码。
const FALLBACK_FAILURE_CODE: Record<ImageJobKind, string> = {
  VALIDATE_MEDIA: 'MEDIA_PROCESSING_FAILED',
  THUMBNAIL_MEDIA: 'THUMBNAIL_PROCESSING_FAILED',
  CLEANUP_QUARANTINE: 'QUARANTINE_CLEANUP_FAILED',
};

export type MediaImageTerminalReason =
  | 'LEASE_EXPIRED'
  | 'PERMANENT_FAILURE'
  | 'ATTEMPTS_EXHAUSTED';

export interface MediaImageTerminalAlert {
  jobId: string;
  mediaId: string;
  kind: ImageJobKind;
  attempts: number;
  failureCode: string;
  reason: MediaImageTerminalReason;
}

export type MediaImageFailureResult =
  | { outcome: 'RETRY_SCHEDULED' }
  | { outcome: 'TERMINAL_FAILED'; alert: MediaImageTerminalAlert }
  | { outcome: 'LEASE_LOST' }
  | { outcome: 'STATE_CONFLICT' };

export interface MediaImageRecoveryResult {
  requeued: number;
  alerts: MediaImageTerminalAlert[];
}

interface RecoveryCandidate {
  job_id: string;
  media_id: string;
  kind: ImageJobKind;
  attempts: number;
}

interface LockedImageJob {
  id: string;
  media_id: string;
  kind: ImageJobKind;
  status: JobStatus;
  attempts: number;
}

type RecoveryOutcome =
  | { outcome: 'REQUEUED' }
  | { outcome: 'TERMINAL_FAILED'; alert: MediaImageTerminalAlert }
  | { outcome: 'SKIPPED' };

// 处理一次已领取图片任务的失败。正常失败先在事务内调用 lockImageJob 按
// “媒体 → 任务”顺序复核归属、状态、次数、租约、到期时间与回收站；旧 worker
// 失去租约或被重新领取后不会覆盖新尝试。永久失败或达到该任务类型的总次数
// 上限时，必须通过 media-image-result.ts 的终态方法在同一事务内写回媒体并
// 入队隔离清理；清理入队失败会回滚整个事务，媒体保持原状态等待租约恢复。
export async function failImageAttempt(
  database: Kysely<Database>,
  claim: ImageJobClaim,
  failureCode: string,
  permanent: boolean,
): Promise<MediaImageFailureResult> {
  const code = safeFailureCode(claim.kind, failureCode);
  const terminal =
    permanent || claim.attempts >= imageJobAttemptLimit(claim.kind);

  return database.transaction().execute(async (transaction) => {
    const media = await lockImageJob(transaction, claim);
    if (!media) {
      // lockImageJob 合并返回失租、任务被重新领取、状态变化或进入回收站；
      // 这些情况都不允许写回。
      return { outcome: 'LEASE_LOST' };
    }
    if (!mediaAllowsAttempt(claim.kind, media)) {
      // 媒体已被取消、过期清理或进入其他终态时，不复活旧任务。
      return { outcome: 'STATE_CONFLICT' };
    }

    if (terminal) {
      const applied = await failTerminally(transaction, claim, media, code);
      if (!applied) {
        return { outcome: 'STATE_CONFLICT' };
      }
      return {
        outcome: 'TERMINAL_FAILED',
        alert: {
          jobId: claim.jobId,
          mediaId: claim.mediaId,
          kind: claim.kind,
          attempts: claim.attempts,
          failureCode: code,
          reason: permanent ? 'PERMANENT_FAILURE' : 'ATTEMPTS_EXHAUSTED',
        },
      };
    }

    const retryScheduled = await scheduleRetry(transaction, claim, code);
    return retryScheduled
      ? { outcome: 'RETRY_SCHEDULED' }
      : { outcome: 'LEASE_LOST' };
  });
}

// 恢复 IMAGE 媒体三类处理任务的过期或空租约 RUNNING。候选只在锁外读取，
// 每个候选单独开启事务，按“媒体 → 任务”顺序加锁后复核；任务已被重新领取、
// 媒体状态不再允许该任务类型、进入回收站或数据库时间尚未到期时直接跳过。
// 清理任务在 DELETING/DELETED 仍可恢复，避免迟到交接任务以旧状态长期占据
// 每批候选的头部。达到总次数上限的任务复用结果模块写为终态，其余按旧租约
// 到期时间（空租约以当前数据库时间）计算退避后回到 PENDING，恢复本身不改写
// attempts。
export async function recoverExpiredImageJobs(
  database: Kysely<Database>,
): Promise<MediaImageRecoveryResult> {
  const candidates = await sql<RecoveryCandidate>`
    SELECT jobs.id AS job_id,
           jobs.media_id,
           jobs.kind,
           jobs.attempts
    FROM jobs
    JOIN media ON media.id = jobs.media_id
    WHERE jobs.kind IN (
      'VALIDATE_MEDIA',
      'THUMBNAIL_MEDIA',
      'CLEANUP_QUARANTINE'
    )
      AND jobs.status = 'RUNNING'
      AND (jobs.locked_until IS NULL OR jobs.locked_until <= clock_timestamp())
      AND media.kind = 'IMAGE'
      AND NOT EXISTS (
        SELECT 1
        FROM media_recycle_bin
        WHERE media_recycle_bin.media_id = media.id
      )
    ORDER BY jobs.locked_until NULLS FIRST, jobs.id
    LIMIT ${BATCH_SIZE}
  `.execute(database);

  const alerts: MediaImageTerminalAlert[] = [];
  let requeued = 0;

  for (const candidate of candidates.rows) {
    const recovery = await database
      .transaction()
      .execute((transaction) => recoverCandidate(transaction, candidate));

    if (recovery.outcome === 'REQUEUED') {
      requeued += 1;
    } else if (recovery.outcome === 'TERMINAL_FAILED') {
      alerts.push(recovery.alert);
    }
  }

  return { requeued, alerts };
}

async function recoverCandidate(
  transaction: Transaction<Database>,
  candidate: RecoveryCandidate,
): Promise<RecoveryOutcome> {
  // 恢复对象是已过期或空租约，不能复用要求有效租约的 lockImageJob；
  // 这里按同一“媒体 → 任务”顺序加锁，并在锁后用数据库时间重新复核。
  const mediaResult = await sql<MediaTable>`
    SELECT *
    FROM media
    WHERE id = ${candidate.media_id}
      AND kind = 'IMAGE'
    FOR UPDATE
  `.execute(transaction);
  const media = mediaResult.rows[0];
  if (!media) {
    return { outcome: 'SKIPPED' };
  }

  const jobResult = await sql<LockedImageJob>`
    SELECT id, media_id, kind, status, attempts
    FROM jobs
    WHERE id = ${candidate.job_id}
    FOR UPDATE
  `.execute(transaction);
  const job = jobResult.rows[0];
  if (!job) {
    return { outcome: 'SKIPPED' };
  }

  const timingResult = await sql<{
    lease_expired: boolean;
    run_after_reached: boolean;
  }>`
    SELECT
      locked_until IS NULL OR locked_until <= clock_timestamp() AS lease_expired,
      run_after <= clock_timestamp() AS run_after_reached
    FROM jobs
    WHERE id = ${job.id}
  `.execute(transaction);
  const timing = timingResult.rows[0];
  if (!timing) {
    return { outcome: 'SKIPPED' };
  }

  const recycleResult = await sql<{ in_recycle_bin: boolean }>`
    SELECT EXISTS (
      SELECT 1
      FROM media_recycle_bin
      WHERE media_recycle_bin.media_id = ${media.id}
    ) AS in_recycle_bin
  `.execute(transaction);
  const recycle = recycleResult.rows[0];
  if (!recycle) {
    return { outcome: 'SKIPPED' };
  }

  if (
    job.media_id !== media.id ||
    job.kind !== candidate.kind ||
    job.status !== 'RUNNING' ||
    job.attempts !== candidate.attempts ||
    !timing.lease_expired ||
    !timing.run_after_reached ||
    recycle.in_recycle_bin ||
    !mediaAllowsAttempt(job.kind, media)
  ) {
    return { outcome: 'SKIPPED' };
  }

  const claim: ImageJobClaim = {
    jobId: job.id,
    mediaId: job.media_id,
    kind: job.kind,
    attempts: job.attempts,
  };

  if (job.attempts >= imageJobAttemptLimit(job.kind)) {
    const applied = await failTerminally(
      transaction,
      claim,
      media,
      MAX_ATTEMPTS_ERROR,
    );
    if (!applied) {
      return { outcome: 'SKIPPED' };
    }
    return {
      outcome: 'TERMINAL_FAILED',
      alert: {
        jobId: job.id,
        mediaId: job.media_id,
        kind: job.kind,
        attempts: job.attempts,
        failureCode: MAX_ATTEMPTS_ERROR,
        reason: 'LEASE_EXPIRED',
      },
    };
  }

  const delaySeconds = retryDelaySeconds(job.kind, job.attempts);
  const updated = await sql<{ id: string }>`
    UPDATE jobs
    SET status = 'PENDING',
        locked_until = NULL,
        run_after = coalesce(locked_until, clock_timestamp())
          + make_interval(secs => ${delaySeconds}::int),
        last_error_code = ${LEASE_EXPIRED_ERROR}
    WHERE id = ${job.id}
      AND media_id = ${media.id}
      AND kind = ${job.kind}
      AND status = 'RUNNING'
      AND attempts = ${job.attempts}
      AND (locked_until IS NULL OR locked_until <= clock_timestamp())
    RETURNING id
  `.execute(transaction);

  return updated.rows[0]
    ? { outcome: 'REQUEUED' }
    : { outcome: 'SKIPPED' };
}

async function scheduleRetry(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
  failureCode: string,
): Promise<boolean> {
  const delaySeconds = retryDelaySeconds(claim.kind, claim.attempts);
  const updated = await sql<{ id: string }>`
    UPDATE jobs
    SET status = 'PENDING',
        locked_until = NULL,
        run_after = clock_timestamp()
          + make_interval(secs => ${delaySeconds}::int),
        last_error_code = ${failureCode}
    WHERE id = ${claim.jobId}
      AND media_id = ${claim.mediaId}
      AND kind = ${claim.kind}
      AND status = 'RUNNING'
      AND attempts = ${claim.attempts}
      AND locked_until IS NOT NULL
      AND locked_until > clock_timestamp()
    RETURNING id
  `.execute(transaction);

  return updated.rows.length > 0;
}

// 终态写回全部复用并行结果模块的同一事务方法：校验失败改媒体为 FAILED 并
// 入队隔离清理，缩略图失败只改缩略图并清理原件，隔离清理失败只改任务本身。
async function failTerminally(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
  media: MediaTable,
  failureCode: string,
): Promise<boolean> {
  if (claim.kind === 'VALIDATE_MEDIA') {
    const result = await failImageValidation(
      transaction,
      claim,
      media,
      failureCode,
    );
    return result.outcome === 'APPLIED';
  }
  if (claim.kind === 'THUMBNAIL_MEDIA') {
    const result = await failImageThumbnail(
      transaction,
      claim,
      media,
      failureCode,
    );
    return result.outcome === 'APPLIED';
  }
  const result = await failQuarantineCleanup(
    transaction,
    claim,
    failureCode,
  );
  return result.outcome === 'APPLIED';
}

// 只有媒体仍处于该任务可以安全处理的业务状态时才允许重试或终态写回。
// 清理任务与执行器共用 imageCleanupMode：除 READY、FAILED 外，取消或过期
// 后迟到 PUT 交接产生的 DELETING/DELETED 媒体也只清理正式图片和缩略图残留；
// READY 且缩略图仍 PENDING 时隔离原件还要供缩略图重试读取，不能提前清理。
function mediaAllowsAttempt(
  kind: ImageJobKind,
  media: MediaTable,
): boolean {
  if (kind === 'VALIDATE_MEDIA') {
    return media.status === 'PROCESSING';
  }
  if (kind === 'THUMBNAIL_MEDIA') {
    return media.status === 'READY' && media.thumb_status === 'PENDING';
  }
  return imageCleanupMode(media) !== undefined;
}

function retryDelaySeconds(kind: ImageJobKind, attempts: number): number {
  const delay = RETRY_DELAYS_SECONDS[kind][attempts - 1];
  if (delay === undefined) {
    throw new Error('image job retry delay is not configured');
  }
  return delay;
}

function safeFailureCode(kind: ImageJobKind, value: string): string {
  return SAFE_FAILURE_CODE.test(value) ? value : FALLBACK_FAILURE_CODE[kind];
}
