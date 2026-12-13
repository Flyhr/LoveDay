import { sql, type Transaction } from 'kysely';
import type { Database, MediaTable } from '../database/schema';
import {
  imageObjectKey,
  imageThumbnailObjectKey,
} from './media-download-signer';
import type { ImageJobClaim, ImageJobKind } from './media-image-queue';
import type { ProcessedImageMimeType } from './media-image-storage';
import { enqueueMediaJob } from './media-jobs';

export interface MediaImageValidationOutput {
  mimeType: ProcessedImageMimeType;
  width: number;
  height: number;
}

export type MediaImageWriteBackResult =
  | { outcome: 'APPLIED'; media: MediaTable }
  | { outcome: 'STATE_CONFLICT' };

export type MediaImageJobWriteBackResult =
  | { outcome: 'APPLIED' }
  | { outcome: 'STATE_CONFLICT' };

const SAFE_FAILURE_CODE = /^[A-Za-z][A-Za-z0-9_]{0,63}$/;

// 处理分类缺失或携带异常文本时退回固定安全码，不把路径或堆栈写入数据库。
const FALLBACK_FAILURE_CODE: Record<ImageJobKind, string> = {
  VALIDATE_MEDIA: 'MEDIA_PROCESSING_FAILED',
  THUMBNAIL_MEDIA: 'THUMBNAIL_PROCESSING_FAILED',
  CLEANUP_QUARANTINE: 'QUARANTINE_CLEANUP_FAILED',
};

// 调用方必须已在同一事务中按“媒体 → 任务”顺序锁定并确认 claim 仍有效。
// 本文件不重新加锁、不检查租约，只在写回处按当前业务状态限制变更；媒体行
// 与任务行必须在同一事务提交。所有时间都取数据库时钟。
export async function completeImageValidation(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
  media: MediaTable,
  output: MediaImageValidationOutput,
): Promise<MediaImageWriteBackResult> {
  const jobFinished = await finishImageJob(
    transaction,
    claim,
    'VALIDATE_MEDIA',
    'DONE',
    null,
  );
  if (!jobFinished) {
    return { outcome: 'STATE_CONFLICT' };
  }

  // 正式对象键由日记本与媒体 UUID 固定生成，不能接受调用方传入任意键。
  // size_bytes 与 checksum_sha256 保留原始上传值；正式图片大小变化不改变
  // 日常配额计量。first_ready_at 只在第一次进入 READY 时写入。
  const updated = await sql<MediaTable>`
    UPDATE media
    SET status = 'READY',
        object_key = ${imageObjectKey(media.notebook_id, media.id)},
        mime_type = ${output.mimeType},
        width = ${output.width},
        height = ${output.height},
        first_ready_at = coalesce(first_ready_at, clock_timestamp()),
        thumb_status = 'PENDING',
        version = version + 1,
        updated_at = clock_timestamp()
    WHERE id = ${media.id}
      AND kind = 'IMAGE'
      AND status = 'PROCESSING'
    RETURNING *
  `.execute(transaction);

  const row = updated.rows[0];
  if (!row) {
    throw new Error('media image validation finished without a PROCESSING media row');
  }

  // 缩略图独立入队；唯一活动任务约束由 enqueueMediaJob 处理。
  await enqueueMediaJob(transaction, media.id, { kind: 'THUMBNAIL_MEDIA' });
  return { outcome: 'APPLIED', media: row };
}

// 实际内容校验最终失败：状态转 FAILED 即退出日常配额统计，不需要也不重复
// 扣减字节。保留原始 object_key、大小与摘要，后台只清理隔离区原件。
export async function failImageValidation(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
  media: MediaTable,
  failureCode: string,
): Promise<MediaImageWriteBackResult> {
  const code = safeFailureCode('VALIDATE_MEDIA', failureCode);
  const jobFinished = await finishImageJob(
    transaction,
    claim,
    'VALIDATE_MEDIA',
    'FAILED',
    code,
  );
  if (!jobFinished) {
    return { outcome: 'STATE_CONFLICT' };
  }

  const updated = await sql<MediaTable>`
    UPDATE media
    SET status = 'FAILED',
        failure_code = ${code},
        version = version + 1,
        updated_at = clock_timestamp()
    WHERE id = ${media.id}
      AND kind = 'IMAGE'
      AND status = 'PROCESSING'
    RETURNING *
  `.execute(transaction);

  const row = updated.rows[0];
  if (!row) {
    throw new Error('media image validation failed without a PROCESSING media row');
  }

  await enqueueQuarantineCleanup(transaction, media.id);
  return { outcome: 'APPLIED', media: row };
}

// 缩略图只允许在正式图片 READY 且缩略图 PENDING 时写回。成功时记录固定
// 缩略图键并转 READY，不改变正式图片状态、MIME、大小或配额。
export async function completeImageThumbnail(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
  media: MediaTable,
): Promise<MediaImageWriteBackResult> {
  const jobFinished = await finishImageJob(
    transaction,
    claim,
    'THUMBNAIL_MEDIA',
    'DONE',
    null,
  );
  if (!jobFinished) {
    return { outcome: 'STATE_CONFLICT' };
  }

  const updated = await sql<MediaTable>`
    UPDATE media
    SET thumbnail_key = ${imageThumbnailObjectKey(media.notebook_id, media.id)},
        thumb_status = 'READY',
        thumb_failure_code = NULL,
        version = version + 1,
        updated_at = clock_timestamp()
    WHERE id = ${media.id}
      AND kind = 'IMAGE'
      AND status = 'READY'
      AND thumb_status = 'PENDING'
    RETURNING *
  `.execute(transaction);

  const row = updated.rows[0];
  if (!row) {
    throw new Error('media image thumbnail finished without a PENDING thumbnail row');
  }

  // 缩略图已有终态，隔离原件不再需要；任务自身不删除对象。
  await enqueueQuarantineCleanup(transaction, media.id);
  return { outcome: 'APPLIED', media: row };
}

// 缩略图最终失败只影响缩略图字段：正式图片仍 READY，仍可下载和计入配额。
// 缩略图任务独立有限重试，耗尽后才调用本方法。
export async function failImageThumbnail(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
  media: MediaTable,
  failureCode: string,
): Promise<MediaImageWriteBackResult> {
  const code = safeFailureCode('THUMBNAIL_MEDIA', failureCode);
  const jobFinished = await finishImageJob(
    transaction,
    claim,
    'THUMBNAIL_MEDIA',
    'FAILED',
    code,
  );
  if (!jobFinished) {
    return { outcome: 'STATE_CONFLICT' };
  }

  const updated = await sql<MediaTable>`
    UPDATE media
    SET thumb_status = 'FAILED',
        thumb_failure_code = ${code},
        version = version + 1,
        updated_at = clock_timestamp()
    WHERE id = ${media.id}
      AND kind = 'IMAGE'
      AND status = 'READY'
      AND thumb_status = 'PENDING'
    RETURNING *
  `.execute(transaction);

  const row = updated.rows[0];
  if (!row) {
    throw new Error('media image thumbnail failed without a PENDING thumbnail row');
  }

  await enqueueQuarantineCleanup(transaction, media.id);
  return { outcome: 'APPLIED', media: row };
}

// 隔离原件清理完成或最终失败只写任务本身，不修改媒体状态、版本或时间。
export async function completeQuarantineCleanup(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
): Promise<MediaImageJobWriteBackResult> {
  const jobFinished = await finishImageJob(
    transaction,
    claim,
    'CLEANUP_QUARANTINE',
    'DONE',
    null,
  );
  return jobFinished ? { outcome: 'APPLIED' } : { outcome: 'STATE_CONFLICT' };
}

export async function failQuarantineCleanup(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
  failureCode: string,
): Promise<MediaImageJobWriteBackResult> {
  const code = safeFailureCode('CLEANUP_QUARANTINE', failureCode);
  const jobFinished = await finishImageJob(
    transaction,
    claim,
    'CLEANUP_QUARANTINE',
    'FAILED',
    code,
  );
  return jobFinished ? { outcome: 'APPLIED' } : { outcome: 'STATE_CONFLICT' };
}

// 任务写回同时清空租约。调用方负责确认租约仍有效；这里只防止旧 claim
// 覆盖已经重新领取的任务。
async function finishImageJob(
  transaction: Transaction<Database>,
  claim: ImageJobClaim,
  kind: ImageJobKind,
  status: 'DONE' | 'FAILED',
  lastErrorCode: string | null,
): Promise<boolean> {
  const result = await sql<{ id: string }>`
    UPDATE jobs
    SET status = ${status},
        locked_until = NULL,
        last_error_code = ${lastErrorCode}
    WHERE id = ${claim.jobId}
      AND media_id = ${claim.mediaId}
      AND kind = ${kind}
      AND status = 'RUNNING'
      AND attempts = ${claim.attempts}
    RETURNING id
  `.execute(transaction);

  return result.rows.length > 0;
}

// 清理最早在「当前时刻 + 15 分钟」与「创建时刻 + 24 小时」中较早的时刻再
// 加 15 分钟执行，给在途 PUT 与缩略图有限重试留出时间；按数据库时钟向上
// 取整到毫秒，避免 Date 截断微秒导致执行时间提前。
async function enqueueQuarantineCleanup(
  transaction: Transaction<Database>,
  mediaId: string,
): Promise<void> {
  const timing = await transaction
    .selectFrom('media')
    .select(
      sql<string>`ceil(extract(epoch from (
        least(
          clock_timestamp() + interval '15 minutes',
          created_at + interval '24 hours'
        ) + interval '15 minutes'
      )) * 1000)::bigint`.as('run_after_ms'),
    )
    .where('id', '=', mediaId)
    .executeTakeFirstOrThrow();

  await enqueueMediaJob(transaction, mediaId, {
    kind: 'CLEANUP_QUARANTINE',
    runAfter: new Date(Number(timing.run_after_ms)),
  });
}

// 失败码只接受短标识符；异常文本、路径或堆栈不能进入媒体与任务记录。
// 处理分类遗漏时写入固定的安全码，仍保留终态供查询和告警。
function safeFailureCode(kind: ImageJobKind, value: string): string {
  return SAFE_FAILURE_CODE.test(value)
    ? value
    : FALLBACK_FAILURE_CODE[kind];
}
