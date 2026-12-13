import { sql, type Kysely, type Transaction } from 'kysely';
import { mediaStateConflict } from '../common/api-error';
import type { Database } from '../database/schema';
import { verifyMediaObject } from './media-declaration';
import { enqueueMediaJob } from './media-jobs';
import { toMedia } from './media.mapper';
import {
  lockMediaMutation,
  saveMediaMutationResult,
  type MediaMutationLock,
  type MediaMutationRequest,
} from './media-mutation';
import { headQuarantineObject } from './media-quarantine-head';
import type { Media } from './media.dto';

// 预检事务先复核权限、幂等、版本和预留期限。对象 HEAD 只在事务提交后发起，
// 第二事务再取锁并重复同一组检查，避免网络等待期间持有任何行锁。
export async function completeMediaUpload(
  database: Kysely<Database>,
  userId: string,
  mediaId: string,
  version: number,
  key: string,
): Promise<Media> {
  const request: MediaMutationRequest = {
    userId,
    key,
    mediaId,
    version,
    action: 'COMPLETE',
  };

  const preflight = await database
    .transaction()
    .execute((transaction) => lockOpenCompleteRequest(transaction, request));
  if (preflight.replayed) {
    return preflight.media;
  }

  // 对象键只用锁后读到的数据库 UUID，不使用路径参数重新拼装。
  const object = await headQuarantineObject(
    preflight.media.notebook_id,
    preflight.media.id,
  );

  return database.transaction().execute(async (transaction) => {
    const lock = await lockOpenCompleteRequest(transaction, request);
    if (lock.replayed) {
      return lock.media;
    }

    verifyMediaObject(lock.media, object);

    const updated = await transaction
      .updateTable('media')
      .set({
        status: 'PROCESSING',
        version: sql<number>`version + 1`,
        updated_at: sql<Date>`clock_timestamp()`,
      })
      .where('id', '=', lock.media.id)
      .where('status', '=', 'RESERVED')
      .where('version', '=', lock.media.version)
      .where(sql<boolean>`created_at + interval '24 hours' > clock_timestamp()`)
      .returning([
        'id',
        'notebook_id',
        'kind',
        'mime_type',
        'size_bytes',
        'display_name',
        'status',
        'version',
        'failure_code',
        'width',
        'height',
        'duration_ms',
        'thumb_status',
        'thumb_failure_code',
        'created_at',
      ])
      .executeTakeFirst();
    if (!updated) {
      throw mediaStateConflict();
    }

    const media = toMedia(updated);
    // 状态、唯一活动校验任务和幂等快照必须一起提交，任一失败整体回滚。
    await enqueueMediaJob(transaction, lock.media.id, {
      kind: 'VALIDATE_MEDIA',
    });
    return saveMediaMutationResult(
      transaction,
      request.userId,
      request.key,
      lock.requestHash,
      media,
    );
  });
}

async function lockOpenCompleteRequest(
  transaction: Transaction<Database>,
  request: MediaMutationRequest,
): Promise<MediaMutationLock> {
  const lock = await lockMediaMutation(transaction, request);
  if (lock.replayed) {
    return lock;
  }
  await assertReservationOpen(transaction, lock.media.id);
  return lock;
}

// 截止判断在数据库内用锁后的 clock_timestamp() 完成，避免 JS Date 的毫秒截断
// 把仍有效的预留提前判为过期。
async function assertReservationOpen(
  transaction: Transaction<Database>,
  mediaId: string,
): Promise<void> {
  const state = await transaction
    .selectFrom('media')
    .select(
      sql<boolean>`created_at + interval '24 hours' > clock_timestamp()`.as(
        'open',
      ),
    )
    .where('id', '=', mediaId)
    .where('status', '=', 'RESERVED')
    .executeTakeFirst();
  if (!state?.open) {
    throw mediaStateConflict();
  }
}
