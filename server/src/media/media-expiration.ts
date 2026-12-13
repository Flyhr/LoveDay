import { sql, type Kysely, type Transaction } from 'kysely';
import type { Database } from '../database/schema';
import { mediaHasNoEntryReferencesCondition } from '../entries/entry-access';
import { enqueueMediaJob } from './media-jobs';

// 每轮最多处理一小批，避免单个事务长时间持有大量媒体行锁。
const BATCH_SIZE = 20;

export interface MediaExpirationResult {
  expired: number;
}

interface ReservedMediaCandidate {
  id: string;
  notebook_id: string;
}

interface ExpiredMediaRow {
  run_after_ms: string;
}

// 只处理满 24 小时仍为 RESERVED 且无任何 entry_media 引用（含墓碑）的预留，
// 回收站条目除外。转入 DELETING 即退出日常配额计算，这里不扣减也不释放额度，
// 也不再访问对象存储；物理删除交给 DELETE_MEDIA 任务。任务最早在预留截止后
// 再等 15 分钟执行，给在途 PUT 留出时间。
export async function expireReservedMedia(
  database: Kysely<Database>,
): Promise<MediaExpirationResult> {
  return database.transaction().execute(async (transaction) => {
    const candidates = await sql<ReservedMediaCandidate>`
      SELECT id, notebook_id
      FROM media
      WHERE status = 'RESERVED'
        AND created_at <= clock_timestamp() - interval '24 hours'
        AND NOT EXISTS (
          SELECT 1
          FROM media_recycle_bin
          WHERE media_recycle_bin.media_id = media.id
        )
        AND ${mediaHasNoEntryReferencesCondition(
          sql.ref<string>('media.id'),
          sql.ref<string>('media.notebook_id'),
        )}
      ORDER BY created_at, id
      FOR UPDATE SKIP LOCKED
      LIMIT ${BATCH_SIZE}
    `.execute(transaction);

    let expired = 0;
    for (const candidate of candidates.rows) {
      const updated = await markDeleting(transaction, candidate);
      if (!updated) {
        continue;
      }
      await enqueueMediaJob(transaction, candidate.id, {
        kind: 'DELETE_MEDIA',
        // 数据库内向上取整到毫秒，避免 Date 截断微秒导致执行时间提前。
        runAfter: new Date(Number(updated.run_after_ms)),
      });
      expired += 1;
    }
    return { expired };
  });
}

// 候选行已由 SELECT ... FOR UPDATE 锁定；写入前仍按同一组条件复核，
// 条件不成立时跳过并保持原状态。
async function markDeleting(
  transaction: Transaction<Database>,
  candidate: ReservedMediaCandidate,
): Promise<ExpiredMediaRow | undefined> {
  const result = await sql<ExpiredMediaRow>`
    UPDATE media
    SET status = 'DELETING',
        version = version + 1,
        updated_at = clock_timestamp()
    WHERE id = ${candidate.id}
      AND notebook_id = ${candidate.notebook_id}
      AND status = 'RESERVED'
      AND created_at <= clock_timestamp() - interval '24 hours'
      AND NOT EXISTS (
        SELECT 1
        FROM media_recycle_bin
        WHERE media_recycle_bin.media_id = media.id
      )
      AND ${mediaHasNoEntryReferencesCondition(
        sql.ref<string>('media.id'),
        sql.ref<string>('media.notebook_id'),
      )}
    RETURNING ceil(
      extract(epoch from (created_at + interval '24 hours 15 minutes')) * 1000
    )::bigint AS run_after_ms
  `.execute(transaction);

  return result.rows[0];
}
