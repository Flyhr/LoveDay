import { sql, Transaction } from 'kysely';
import { quotaExceeded } from '../common/api-error';
import { Database } from '../database/schema';

const dailyStorageQuotaBytes = 10_737_418_240;

// 调用方须在同一事务中先锁定上传人行，再检查配额并写入预留。
export async function assertDailyMediaQuota(
  transaction: Transaction<Database>,
  uploaderUserId: string,
  sizeBytes: number,
): Promise<void> {
  const { exceeded } = await transaction
    .selectFrom('media')
    .select(({ fn }) => sql<boolean>`
      coalesce(${fn.sum('media.size_bytes')}, 0) + ${sizeBytes}::bigint
        > ${dailyStorageQuotaBytes}::bigint
    `.as('exceeded'))
    .where('media.uploader_user_id', '=', uploaderUserId)
    .where(({ not, exists, selectFrom }) =>
      not(exists(
        selectFrom('media_recycle_bin')
          .select('media_recycle_bin.media_id')
          .whereRef('media_recycle_bin.media_id', '=', 'media.id'),
      )),
    )
    .where((eb) =>
      eb.or([
        eb.and([
          eb('status', '=', 'RESERVED'),
          eb('created_at', '>', sql<Date>`statement_timestamp() - interval '24 hours'`),
        ]),
        eb('status', '=', 'PROCESSING'),
        eb.and([
          eb('status', '=', 'READY'),
          eb.or([
            eb('first_bound_at', 'is not', null),
            eb('first_ready_at', 'is', null),
            eb('first_ready_at', '>', sql<Date>`statement_timestamp() - interval '168 hours'`),
            eb.exists(
              eb.selectFrom('entry_media')
                .select('entry_media.media_id')
                .whereRef('entry_media.notebook_id', '=', 'media.notebook_id')
                .whereRef('entry_media.media_id', '=', 'media.id'),
            ),
          ]),
        ]),
      ]),
    )
    .executeTakeFirstOrThrow();

  if (exceeded) {
    throw quotaExceeded();
  }
}
