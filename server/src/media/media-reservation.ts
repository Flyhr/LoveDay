import { randomUUID } from 'node:crypto';
import { sql, Transaction } from 'kysely';
import type { Database } from '../database/schema';
import { assertDailyMediaQuota } from './media-quota';
import { quarantineObjectKey } from './media-upload-signer';
import type { MediaInitDto } from './media.dto';

// 仅在同一事务已通过 lockMediaUploadAccess 且确认需要新建时调用。
export async function insertMediaReservation(
  transaction: Transaction<Database>,
  uploaderUserId: string,
  input: MediaInitDto,
) {
  const { notebookId, kind, sizeBytes, mimeType, checksumSha256 } = input;
  await assertDailyMediaQuota(transaction, uploaderUserId, sizeBytes);

  const mediaId = randomUUID();
  const row = await transaction
    .insertInto('media')
    .values({
      id: mediaId,
      notebook_id: notebookId,
      uploader_user_id: uploaderUserId,
      kind,
      mime_type: mimeType,
      size_bytes: String(sizeBytes),
      display_name: kind === 'FILE' ? input.displayName! : null,
      object_key: quarantineObjectKey(notebookId, mediaId),
      checksum_sha256: Buffer.from(checksumSha256, 'base64'),
      thumb_status: kind === 'FILE' ? 'NOT_APPLICABLE' : 'PENDING',
      status: 'RESERVED',
      version: 1,
      created_at: sql<Date>`statement_timestamp()`,
      updated_at: sql<Date>`statement_timestamp()`,
      first_ready_at: null,
      first_bound_at: null,
    })
    .returning([
      'id as mediaId',
      'notebook_id as notebookId',
      'version',
      sql<Date>`created_at + interval '24 hours'`.as('reservedUntil'),
    ])
    .executeTakeFirstOrThrow();

  return { ...row, mimeType, sizeBytes, checksumSha256 };
}
