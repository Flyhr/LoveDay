import { sql, type Kysely, type Transaction } from 'kysely';
import { mediaInUse, mediaStateConflict } from '../common/api-error';
import type { Database } from '../database/schema';
import { mediaHasNoEntryReferencesCondition } from '../entries/entry-access';
import { enqueueMediaJob } from './media-jobs';
import { toMedia } from './media.mapper';
import {
  lockMediaMutation,
  saveMediaMutationResult,
} from './media-mutation';
import type { Media } from './media.dto';

// 取消上传与后续 DELETE /media/:id 共用。单个事务内先按已提交的
// lockMediaMutation(action DELETE) 复核上传人、可写本、幂等键和版本；
// 同键同请求直接返回原 202 快照，不改状态、不重复释放配额。
export async function cancelMediaUpload(
  database: Kysely<Database>,
  userId: string,
  mediaId: string,
  version: number,
  key: string,
): Promise<Media> {
  return database.transaction().execute(async (transaction) => {
    const lock = await lockMediaMutation(transaction, {
      userId,
      key,
      mediaId,
      version,
      action: 'DELETE',
    });
    if (lock.replayed) {
      return lock.media;
    }

    const { media } = lock;
    // 新键携带当前版本且已在删除流程中，不重复清理，也不再报版本冲突。
    if (media.status === 'DELETING' || media.status === 'DELETED') {
      throw mediaStateConflict();
    }

    // 其余 RESERVED、PROCESSING、READY、FAILED 仅允许未引用媒体；
    // 任一 entry_media 引用都算已绑定，包括只由墓碑日记留下的引用。
    const reference = await transaction
      .selectFrom('media')
      .select(
        sql<boolean>`${mediaHasNoEntryReferencesCondition(
          sql<string>`${media.id}`,
          sql<string>`${media.notebook_id}`,
        )}`.as('no_references'),
      )
      .where('id', '=', media.id)
      .executeTakeFirstOrThrow();
    if (!reference.no_references) {
      throw mediaInUse();
    }

    // DELETING 不在日常配额统计范围内，因此转为该状态即退出配额，
    // 不在这里另做字节扣减；后台任务只清理对象，不再重复释放。
    const updated = await transaction
      .updateTable('media')
      .set({
        status: 'DELETING',
        version: sql<number>`version + 1`,
        updated_at: sql<Date>`clock_timestamp()`,
      })
      .where('id', '=', media.id)
      .where('notebook_id', '=', media.notebook_id)
      .where('uploader_user_id', '=', userId)
      .where('status', '=', media.status)
      .where('version', '=', media.version)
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

    // 待执行或运行中的校验都要终止并清空租约，避免迟到的校验结果再改状态。
    // 复用已有 FAILED 状态，不新增任务状态枚举。
    await transaction
      .updateTable('jobs')
      .set({
        status: 'FAILED',
        locked_until: null,
        last_error_code: 'MEDIA_CANCELLED',
      })
      .where('media_id', '=', media.id)
      .where('kind', '=', 'VALIDATE_MEDIA')
      .where('status', 'in', ['PENDING', 'RUNNING'])
      .execute();

    // 物理删除最早在「取消时刻 + 15 分钟」与「预留创建 + 24 小时」中
    // 较早的时刻再加 15 分钟执行；已是过去时间则任务可立即领取。
    const runAfter = await readDeleteRunAfter(transaction, media.id);
    await enqueueMediaJob(transaction, media.id, {
      kind: 'DELETE_MEDIA',
      runAfter,
    });

    return saveMediaMutationResult(
      transaction,
      userId,
      key,
      lock.requestHash,
      toMedia(updated),
    );
  });
}

// 取消时刻取本次写入的 updated_at。全部在数据库内计算，并把 epoch
// 向上取整到毫秒后再转为 Date，避免驱动截断微秒导致执行时间提前。
async function readDeleteRunAfter(
  transaction: Transaction<Database>,
  mediaId: string,
): Promise<Date> {
  const timing = await transaction
    .selectFrom('media')
    .select(
      sql<string>`ceil(extract(epoch from (
        least(
          updated_at + interval '15 minutes',
          created_at + interval '24 hours'
        ) + interval '15 minutes'
      )) * 1000)::bigint`.as('run_after_ms'),
    )
    .where('id', '=', mediaId)
    .executeTakeFirstOrThrow();
  return new Date(Number(timing.run_after_ms));
}
