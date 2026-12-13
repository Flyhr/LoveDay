import { sql, type Kysely, type Transaction } from 'kysely';
import { ApiError } from '../common/api-error';
import type {
  Database,
  JobKind,
  JobStatus,
  MediaTable,
} from '../database/schema';
import { mediaHasNoEntryReferencesCondition } from '../entries/entry-access';
import {
  failMediaDeleteAttempt,
  type MediaDeleteClaim,
  type MediaDeleteFailureResult,
} from './media-delete-queue';
import {
  deleteImageObject,
  deleteImageThumbnailObject,
  deleteQuarantineObject,
} from './media-quarantine-delete';

export type MediaDeleteExecutionResult =
  | { outcome: 'DELETED' }
  | MediaDeleteFailureResult;

interface LockedMedia {
  id: string;
  notebook_id: string;
  kind: MediaTable['kind'];
  status: MediaTable['status'];
}

interface LockedJob {
  id: string;
  media_id: string;
  kind: JobKind;
  status: JobStatus;
  attempts: number;
}

type LockedTarget =
  | { outcome: 'READY'; media: LockedMedia }
  | { outcome: 'BLOCKED' }
  | { outcome: 'LEASE_LOST' };

type FinalizeResult =
  | { outcome: 'DELETED' }
  | { outcome: 'BLOCKED' }
  | { outcome: 'LEASE_LOST' };

class MediaDeleteWriteBackBlocked extends Error {}

// 锁顺序固定为媒体再任务。所有时间条件在数据库内比较，事务内不发起
// 对象存储请求，避免删除等待期间长时间持有行锁。
async function lockAndVerifyMediaDelete(
  transaction: Transaction<Database>,
  claim: MediaDeleteClaim,
): Promise<LockedTarget> {
  const mediaResult = await sql<LockedMedia>`
    SELECT id, notebook_id, kind, status
    FROM media
    WHERE id = ${claim.mediaId}
    FOR UPDATE
  `.execute(transaction);
  const media = mediaResult.rows[0];
  if (!media) {
    return { outcome: 'BLOCKED' };
  }

  const jobResult = await sql<LockedJob>`
    SELECT id, media_id, kind, status, attempts
    FROM jobs
    WHERE id = ${claim.jobId}
    FOR UPDATE
  `.execute(transaction);
  const job = jobResult.rows[0];
  if (!job) {
    return { outcome: 'BLOCKED' };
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
    return { outcome: 'BLOCKED' };
  }
  if (!timing.lease_active) {
    return { outcome: 'LEASE_LOST' };
  }
  if (
    job.kind !== 'DELETE_MEDIA' ||
    job.status !== 'RUNNING' ||
    job.attempts !== claim.attempts ||
    job.media_id !== media.id ||
    media.status !== 'DELETING' ||
    !timing.run_after_reached
  ) {
    return { outcome: 'BLOCKED' };
  }

  const referenceResult = await sql<{
    no_references: boolean;
    in_recycle_bin: boolean;
  }>`
    SELECT
      ${mediaHasNoEntryReferencesCondition(
        sql`${media.id}`,
        sql`${media.notebook_id}`,
      )} AS no_references,
      EXISTS (
        SELECT 1
        FROM media_recycle_bin
        WHERE media_recycle_bin.media_id = ${media.id}
      ) AS in_recycle_bin
  `.execute(transaction);
  const reference = referenceResult.rows[0];
  if (!reference || reference.in_recycle_bin || !reference.no_references) {
    return { outcome: 'BLOCKED' };
  }

  return { outcome: 'READY', media };
}

async function finalizeMediaDelete(
  transaction: Transaction<Database>,
  claim: MediaDeleteClaim,
): Promise<FinalizeResult> {
  const target = await lockAndVerifyMediaDelete(transaction, claim);
  if (target.outcome !== 'READY') {
    return target;
  }

  // 先完成任务的租约条件更新。若租约已失效则本事务不产生任何写入。
  const jobResult = await sql<{ id: string }>`
    UPDATE jobs
    SET status = 'DONE',
        locked_until = NULL,
        last_error_code = NULL
    WHERE id = ${claim.jobId}
      AND kind = 'DELETE_MEDIA'
      AND status = 'RUNNING'
      AND attempts = ${claim.attempts}
      AND locked_until IS NOT NULL
      AND locked_until > clock_timestamp()
      AND run_after <= clock_timestamp()
    RETURNING id
  `.execute(transaction);
  if (!jobResult.rows[0]) {
    return { outcome: 'LEASE_LOST' };
  }

  // 媒体行已在本事务内锁定，且任务已通过同一组条件；这里再次以同一
  // 引用条件保护，任何零行结果都抛出以回滚任务更新。
  const mediaResult = await sql<{ id: string }>`
    UPDATE media
    SET status = 'DELETED',
        version = version + 1,
        updated_at = clock_timestamp()
    WHERE id = ${target.media.id}
      AND status = 'DELETING'
      AND NOT EXISTS (
        SELECT 1
        FROM media_recycle_bin
        WHERE media_recycle_bin.media_id = media.id
      )
      AND ${mediaHasNoEntryReferencesCondition(
        sql`media.id`,
        sql`media.notebook_id`,
      )}
    RETURNING id
  `.execute(transaction);
  if (!mediaResult.rows[0]) {
    throw new MediaDeleteWriteBackBlocked();
  }

  return { outcome: 'DELETED' };
}

// 隔离原件使用同一数据库 UUID 的固定键。图片无论正式对象和缩略图是否已
// 写入媒体行，都按固定键一并删除，以覆盖处理取消后的残留；全部成功后才
// 允许写回删除终态。重复删除沿用对象存储的幂等 DELETE。
async function deleteMediaObjects(media: LockedMedia): Promise<void> {
  await deleteQuarantineObject(media.notebook_id, media.id);
  if (media.kind !== 'IMAGE') {
    return;
  }
  await deleteImageObject(media.notebook_id, media.id);
  await deleteImageThumbnailObject(media.notebook_id, media.id);
}

// 处理一条已领取的 DELETE_MEDIA 任务。删除对象用锁后复核到的数据库 UUID；
// 预计可重试的失败交给已有有限重试与终态告警结果，其余异常直接向上抛出。
export async function executeMediaDeleteJob(
  database: Kysely<Database>,
  claim: MediaDeleteClaim,
): Promise<MediaDeleteExecutionResult> {
  const target = await database
    .transaction()
    .execute((transaction) => lockAndVerifyMediaDelete(transaction, claim));

  if (target.outcome === 'LEASE_LOST') {
    return { outcome: 'LEASE_LOST' };
  }
  if (target.outcome === 'BLOCKED') {
    return failMediaDeleteAttempt(database, claim);
  }

  try {
    await deleteMediaObjects(target.media);
  } catch (error) {
    if (error instanceof ApiError && error.code === 'SERVICE_UNAVAILABLE') {
      return failMediaDeleteAttempt(database, claim);
    }
    throw error;
  }

  let finalized: FinalizeResult;
  try {
    finalized = await database
      .transaction()
      .execute((transaction) => finalizeMediaDelete(transaction, claim));
  } catch (error) {
    if (error instanceof MediaDeleteWriteBackBlocked) {
      return failMediaDeleteAttempt(database, claim);
    }
    throw error;
  }

  if (finalized.outcome === 'BLOCKED') {
    return failMediaDeleteAttempt(database, claim);
  }
  return finalized;
}
