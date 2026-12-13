import type { Transaction } from 'kysely';
import type { Database } from '../database/schema';

// 媒体进入删除流程后，同一事务内终止仍活跃的校验、缩略图和隔离清理任务，
// 并清空租约。复用已有 FAILED 任务状态和 MEDIA_CANCELLED 标记，防止迟到的
// worker 结果覆盖 DELETING 或 DELETED。取消上传与未绑定图片满 7 天共用。
export async function stopMediaProcessingJobs(
  transaction: Transaction<Database>,
  mediaId: string,
): Promise<void> {
  await transaction
    .updateTable('jobs')
    .set({
      status: 'FAILED',
      locked_until: null,
      last_error_code: 'MEDIA_CANCELLED',
    })
    .where('media_id', '=', mediaId)
    .where('kind', 'in', [
      'VALIDATE_MEDIA',
      'THUMBNAIL_MEDIA',
      'CLEANUP_QUARANTINE',
    ])
    .where('status', 'in', ['PENDING', 'RUNNING'])
    .execute();
}
