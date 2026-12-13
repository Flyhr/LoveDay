import { sql, type Kysely } from 'kysely';
import { ApiError } from '../common/api-error';
import type { Database, MediaTable } from '../database/schema';
import {
  processMediaImage,
  type MediaImageCodecRejection,
  type MediaImageCodecRetryReason,
} from './media-image-codec';
import {
  lockImageJob,
  type ImageJobClaim,
  type ImageJobKind,
} from './media-image-queue';
import {
  completeImageThumbnail,
  completeImageValidation,
  type MediaImageValidationOutput,
} from './media-image-result';
import {
  putProcessedImage,
  putProcessedImageThumbnail,
  readQuarantineImage,
  type MediaImageReadResult,
} from './media-image-storage';
import { enqueueMediaJob } from './media-jobs';

const LATE_RESIDUE_CLEANUP_DELAY_MINUTES = 15;

// 处理失败码只使用固定短标识符。异常文本、路径、对象键和堆栈不能进入媒体
// 或任务记录；媒体查询对外仍按既有 safeFailureCode 规则过滤。
const FAILURE_CODE = {
  CONTENT_MISMATCH: 'CONTENT_MISMATCH',
  UNSUPPORTED_FORMAT: 'UNSUPPORTED_FORMAT',
  ANIMATED_IMAGE: 'ANIMATED_IMAGE',
  MALFORMED_IMAGE: 'MALFORMED_IMAGE',
  PIXEL_LIMIT_EXCEEDED: 'PIXEL_LIMIT_EXCEEDED',
  DECODE_FAILED: 'DECODE_FAILED',
  OUTPUT_TOO_LARGE: 'OUTPUT_TOO_LARGE',
  OUTPUT_INVALID: 'OUTPUT_INVALID',
  QUARANTINE_READ_FAILED: 'QUARANTINE_READ_FAILED',
  PROCESSOR_UNAVAILABLE: 'PROCESSOR_UNAVAILABLE',
  PROCESSOR_TIMEOUT: 'PROCESSOR_TIMEOUT',
  PROCESSOR_SIGNALED: 'PROCESSOR_SIGNALED',
  IMAGE_WRITE_FAILED: 'IMAGE_WRITE_FAILED',
  THUMBNAIL_WRITE_FAILED: 'THUMBNAIL_WRITE_FAILED',
} as const;

export type MediaImageFailureCode =
  (typeof FAILURE_CODE)[keyof typeof FAILURE_CODE];

// worker 按四类结果决定后续动作；永久失败与可重试失败由 worker 外层统一
// 交给 failImageAttempt。失败码只用于日志和任务记录，不含异常文本。
// LEASE_LOST 同时覆盖任务被重新领取、租约过期与媒体已进入删除流程。
export type MediaImageExecutionResult =
  | { outcome: 'SUCCEEDED' }
  | { outcome: 'LEASE_LOST' }
  | { outcome: 'PERMANENT_FAILURE'; failureCode: MediaImageFailureCode }
  | { outcome: 'RETRYABLE_FAILURE'; failureCode: MediaImageFailureCode };

// 本执行器只处理校验和缩略图两类任务；隔离清理由 media-image-cleanup.ts
// 的独立执行器处理，不能把清理任务传进来。
export async function executeMediaImageJob(
  database: Kysely<Database>,
  claim: ImageJobClaim,
): Promise<MediaImageExecutionResult> {
  if (claim.kind === 'VALIDATE_MEDIA') {
    return executeValidation(database, claim);
  }
  if (claim.kind === 'THUMBNAIL_MEDIA') {
    return executeThumbnail(database, claim);
  }
  throw new Error('media image execution received a non-image job kind');
}

async function executeValidation(
  database: Kysely<Database>,
  claim: ImageJobClaim,
): Promise<MediaImageExecutionResult> {
  // 读取前复核租约与业务状态，确保旧 worker 不会读取已经取消或过期的媒体。
  const source = await lockEligibleMedia(database, claim);
  if (!source) {
    return { outcome: 'LEASE_LOST' };
  }

  // 存储读取在事务外完成，并严格使用 readQuarantineImage 返回的原始隔离
  // MIME；数据库 mime_type 在缩略图阶段可能已经是正式格式。
  let read: MediaImageReadResult;
  try {
    read = await readQuarantineImage('VALIDATE_MEDIA', source);
  } catch (error) {
    if (isServiceUnavailable(error)) {
      return {
        outcome: 'RETRYABLE_FAILURE',
        failureCode: FAILURE_CODE.QUARANTINE_READ_FAILED,
      };
    }
    throw error;
  }
  if (read.outcome === 'CONTENT_MISMATCH') {
    return {
      outcome: 'PERMANENT_FAILURE',
      failureCode: FAILURE_CODE.CONTENT_MISMATCH,
    };
  }

  // 解码和编码都在事务外，且只接收文件头检查后的字节和实际读取到的 MIME。
  const processed = await processMediaImage(
    read.bytes,
    read.mimeType,
    'FULL',
  );
  if (processed.outcome === 'REJECTED') {
    return {
      outcome: 'PERMANENT_FAILURE',
      failureCode: codecRejectionCode(processed.reason),
    };
  }
  if (processed.outcome === 'RETRYABLE') {
    return {
      outcome: 'RETRYABLE_FAILURE',
      failureCode: codecRetryCode(processed.reason),
    };
  }

  // PUT 前再次复核。此时若媒体已删除或任务已失租，仍未写出任何对象，直接
  // 放弃；不进入失败写回，避免把取消状态误改成 FAILED 或重新排队。
  const target = await lockEligibleMedia(database, claim);
  if (!target) {
    return { outcome: 'LEASE_LOST' };
  }

  try {
    await putProcessedImage(target, processed.mimeType, processed.bytes);
  } catch (error) {
    if (isServiceUnavailable(error)) {
      // PUT 超时或连接中断时对象可能已经写出；交接函数只在媒体进入删除
      // 流程时入队，仍在处理或等待重试时不删除，避免误删同键新对象。
      await handOffLateResidue(database, claim.mediaId);
      return {
        outcome: 'RETRYABLE_FAILURE',
        failureCode: FAILURE_CODE.IMAGE_WRITE_FAILED,
      };
    }
    throw error;
  }

  // 成功写回前在同一短事务内重新锁定媒体和任务，确认租约、状态与次数都
  // 未变化后才改 READY。对象存储调用已在上方事务外完成。
  const output: MediaImageValidationOutput = {
    mimeType: processed.mimeType,
    width: processed.width,
    height: processed.height,
  };
  const applied = await database.transaction().execute(async (transaction) => {
    const media = await lockImageJob(transaction, claim);
    if (!media || !mediaAllowsAttempt('VALIDATE_MEDIA', media)) {
      return false;
    }
    const completed = await completeImageValidation(
      transaction,
      claim,
      media,
      output,
    );
    return completed.outcome === 'APPLIED';
  });

  if (applied) {
    return { outcome: 'SUCCEEDED' };
  }

  // PUT 已发出但写回前媒体被取消/过期或任务被重新领取。不能复活媒体；
  // 只在媒体已进入删除流程时把固定键残留交给独立清理任务。
  await handOffLateResidue(database, claim.mediaId);
  return { outcome: 'LEASE_LOST' };
}

async function executeThumbnail(
  database: Kysely<Database>,
  claim: ImageJobClaim,
): Promise<MediaImageExecutionResult> {
  const source = await lockEligibleMedia(database, claim);
  if (!source) {
    return { outcome: 'LEASE_LOST' };
  }

  let read: MediaImageReadResult;
  try {
    read = await readQuarantineImage('THUMBNAIL_MEDIA', source);
  } catch (error) {
    if (isServiceUnavailable(error)) {
      return {
        outcome: 'RETRYABLE_FAILURE',
        failureCode: FAILURE_CODE.QUARANTINE_READ_FAILED,
      };
    }
    throw error;
  }
  if (read.outcome === 'CONTENT_MISMATCH') {
    return {
      outcome: 'PERMANENT_FAILURE',
      failureCode: FAILURE_CODE.CONTENT_MISMATCH,
    };
  }

  // 缩略图同样使用隔离区实际 MIME 解码，不把 READY 后的正式 MIME 当成
  // 原件 MIME；HEIC/HEIF 原件转 PNG/JPEG 后仍是同一份隔离文件。
  const processed = await processMediaImage(
    read.bytes,
    read.mimeType,
    'THUMBNAIL',
  );
  if (processed.outcome === 'REJECTED') {
    return {
      outcome: 'PERMANENT_FAILURE',
      failureCode: codecRejectionCode(processed.reason),
    };
  }
  if (processed.outcome === 'RETRYABLE') {
    return {
      outcome: 'RETRYABLE_FAILURE',
      failureCode: codecRetryCode(processed.reason),
    };
  }

  const target = await lockEligibleMedia(database, claim);
  if (!target) {
    return { outcome: 'LEASE_LOST' };
  }

  try {
    await putProcessedImageThumbnail(target, processed.bytes);
  } catch (error) {
    if (isServiceUnavailable(error)) {
      // 与正式图片相同，PUT 结果不确定时也可能留下固定键对象；仅在媒体
      // 已进入删除流程时交接清理，仍在处理或等待重试时不删除。
      await handOffLateResidue(database, claim.mediaId);
      return {
        outcome: 'RETRYABLE_FAILURE',
        failureCode: FAILURE_CODE.THUMBNAIL_WRITE_FAILED,
      };
    }
    throw error;
  }

  const applied = await database.transaction().execute(async (transaction) => {
    const media = await lockImageJob(transaction, claim);
    if (!media || !mediaAllowsAttempt('THUMBNAIL_MEDIA', media)) {
      return false;
    }
    const completed = await completeImageThumbnail(transaction, claim, media);
    return completed.outcome === 'APPLIED';
  });

  if (applied) {
    return { outcome: 'SUCCEEDED' };
  }

  // 缩略图 PUT 成功但写回前媒体被取消/过期：正式图片和缩略图都可能成为
  // 固定键残留，交由独立清理任务处理，处理身份不直接删除任何对象。
  await handOffLateResidue(database, claim.mediaId);
  return { outcome: 'LEASE_LOST' };
}

async function lockEligibleMedia(
  database: Kysely<Database>,
  claim: ImageJobClaim,
): Promise<MediaTable | undefined> {
  return database.transaction().execute(async (transaction) => {
    const media = await lockImageJob(transaction, claim);
    if (
      !media ||
      media.kind !== 'IMAGE' ||
      !mediaAllowsAttempt(claim.kind, media)
    ) {
      return undefined;
    }
    return media;
  });
}

// 校验只允许 PROCESSING；缩略图只允许正式图 READY 且缩略图 PENDING。
// 其他状态包括 DELETING/DELETED、FAILED 和已经 READY 的缩略图，均不执行。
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
  return false;
}

// PUT 成功但写回失败时，只有媒体已经进入删除流程、不会再有新任务写入同一
// 固定键，才允许交接清理。处理身份不删除对象；任务只按 media_id 入队，由
// 清理身份在真正删除前再次锁定媒体并复核状态，避免误删新任务写入的同键对象。
async function handOffLateResidue(
  database: Kysely<Database>,
  mediaId: string,
): Promise<void> {
  await database.transaction().execute(async (transaction) => {
    const media = await transaction
      .selectFrom('media')
      .select(['id', 'kind', 'status'])
      .where('id', '=', mediaId)
      .forUpdate()
      .executeTakeFirst();

    if (
      !media ||
      media.kind !== 'IMAGE' ||
      (media.status !== 'DELETING' && media.status !== 'DELETED')
    ) {
      return;
    }

    // 清理不得早于原取消宽限：取「当前时刻 + 15 分钟」与取消/过期流程的
    // 「min(状态变更 + 15 分钟, 创建 + 24 小时) + 15 分钟」中较晚者。
    const timing = await sql<{ run_after_ms: string }>`
      SELECT ceil(extract(epoch from greatest(
        clock_timestamp()
        + make_interval(mins => ${LATE_RESIDUE_CLEANUP_DELAY_MINUTES}::int),
        least(
          updated_at
          + make_interval(mins => ${LATE_RESIDUE_CLEANUP_DELAY_MINUTES}::int),
          created_at + interval '24 hours'
        )
        + make_interval(mins => ${LATE_RESIDUE_CLEANUP_DELAY_MINUTES}::int)
      )) * 1000)::bigint AS run_after_ms
      FROM media
      WHERE id = ${media.id}
    `.execute(transaction);

    // 只入队 CLEANUP_QUARANTINE，不再次排 DELETE_MEDIA，也不使用处理身份
    // 删除。媒体处于 DELETING/DELETED 时，清理执行器需扩展删除固定键残留；
    // 该扩展由协调方另行派发，不在本文件越界实现。
    await enqueueMediaJob(transaction, media.id, {
      kind: 'CLEANUP_QUARANTINE',
      runAfter: new Date(Number(timing.rows[0].run_after_ms)),
    });
  });
}

function codecRejectionCode(
  reason: MediaImageCodecRejection,
): MediaImageFailureCode {
  switch (reason) {
    case 'UNSUPPORTED_FORMAT':
      return FAILURE_CODE.UNSUPPORTED_FORMAT;
    case 'CONTENT_MISMATCH':
      return FAILURE_CODE.CONTENT_MISMATCH;
    case 'ANIMATED':
      return FAILURE_CODE.ANIMATED_IMAGE;
    case 'MALFORMED_IMAGE':
      return FAILURE_CODE.MALFORMED_IMAGE;
    case 'PIXEL_LIMIT_EXCEEDED':
      return FAILURE_CODE.PIXEL_LIMIT_EXCEEDED;
    case 'DECODE_FAILED':
      return FAILURE_CODE.DECODE_FAILED;
    case 'OUTPUT_TOO_LARGE':
      return FAILURE_CODE.OUTPUT_TOO_LARGE;
    case 'OUTPUT_INVALID':
      return FAILURE_CODE.OUTPUT_INVALID;
  }
}

function codecRetryCode(
  reason: MediaImageCodecRetryReason,
): MediaImageFailureCode {
  switch (reason) {
    case 'DEPENDENCY_UNAVAILABLE':
      return FAILURE_CODE.PROCESSOR_UNAVAILABLE;
    case 'TIMED_OUT':
      return FAILURE_CODE.PROCESSOR_TIMEOUT;
    case 'SIGNALED':
      return FAILURE_CODE.PROCESSOR_SIGNALED;
  }
}

// 存储适配器只把依赖或网络故障转成 503；其他异常保持原样向上抛出，不能
// 被误分类为可重试失败或被吞掉。
function isServiceUnavailable(error: unknown): boolean {
  return error instanceof ApiError && error.code === 'SERVICE_UNAVAILABLE';
}
