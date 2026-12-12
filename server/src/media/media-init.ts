import { createHmac, hkdfSync } from 'node:crypto';
import { sql, type Transaction } from 'kysely';
import { idempotencyConflict, mediaStateConflict } from '../common/api-error';
import { lockIdempotencyKey } from '../common/idempotency-lock';
import { readBase64Key } from '../common/keys';
import type { Database } from '../database/schema';
import { lockMediaUploadAccess } from '../notebooks/media-upload-access';
import { insertMediaReservation } from './media-reservation';
import { signMediaUpload } from './media-upload-signer';
import type { MediaInitDto } from './media.dto';

function fingerprint(input: MediaInitDto): string {
  const key = hkdfSync(
    'sha256',
    readBase64Key('ACCESS_TOKEN_KEY_BASE64', 32),
    Buffer.alloc(0),
    'loveday-media-init-idempotency:v1',
    32,
  );
  return createHmac('sha256', Buffer.from(key))
    .update(JSON.stringify([
      input.notebookId.toLowerCase(),
      input.kind,
      input.mimeType,
      input.sizeBytes,
      input.checksumSha256,
      input.displayName ?? null,
    ]))
    .digest('base64url');
}

export async function initMediaUpload(
  transaction: Transaction<Database>,
  uploaderUserId: string,
  key: string,
  input: MediaInitDto,
) {
  await lockIdempotencyKey(transaction, uploaderUserId, key);
  await lockMediaUploadAccess(transaction, uploaderUserId, input.notebookId);

  const requestHash = fingerprint(input);
  const existing = await lockUploadKey(transaction, uploaderUserId, key);

  let reservation;
  if (existing && !existing.expired) {
    if (existing.request_hash !== requestHash || existing.response_status !== 201) {
      throw idempotencyConflict();
    }
    if (!existing.mediaId) {
      throw mediaStateConflict();
    }
    reservation = await lockReservation(
      transaction,
      uploaderUserId,
      input.notebookId,
      existing.mediaId,
    );
  } else {
    reservation = await insertMediaReservation(transaction, uploaderUserId, input);
    const record = {
      request_hash: requestHash,
      response_status: 201,
      response_body: sql`jsonb_build_object('mediaId', ${reservation.mediaId}::uuid)`,
      expires_at: sql<Date>`clock_timestamp() + interval '720 hours'`,
    };
    if (existing) {
      await transaction
        .updateTable('idempotency_keys')
        .set(record)
        .where('user_id', '=', uploaderUserId)
        .where('key', '=', key)
        .execute();
    } else {
      await transaction
        .insertInto('idempotency_keys')
        .values({ user_id: uploaderUserId, key, ...record })
        .execute();
    }
  }

  const { now } = await transaction
    .selectNoFrom(sql<Date>`clock_timestamp()`.as('now'))
    .executeTakeFirstOrThrow();
  const signed = await signMediaUpload(reservation, now);
  return {
    id: reservation.mediaId,
    status: 'RESERVED' as const,
    version: reservation.version,
    ...signed,
  };
}

async function lockUploadKey(
  transaction: Transaction<Database>,
  uploaderUserId: string,
  key: string,
) {
  return transaction
    .with('locked_key', (db) =>
      db.selectFrom('idempotency_keys')
        .select(['request_hash', 'response_status', 'response_body', 'expires_at'])
        .where('user_id', '=', uploaderUserId)
        .where('key', '=', key)
        .forUpdate(),
    )
    .selectFrom('locked_key')
    .select([
      'request_hash',
      'response_status',
      sql<string | null>`response_body ->> 'mediaId'`.as('mediaId'),
      sql<boolean>`expires_at <= clock_timestamp()`.as('expired'),
    ])
    .executeTakeFirst();
}

async function lockReservation(
  transaction: Transaction<Database>,
  uploaderUserId: string,
  notebookId: string,
  mediaId: string,
) {
  const row = await transaction
    .selectFrom('media')
    .select([
      'version',
      'mime_type',
      'size_bytes',
      'checksum_sha256',
      sql<Date>`created_at + interval '24 hours'`.as('reservedUntil'),
    ])
    .where('id', '=', mediaId)
    .where('uploader_user_id', '=', uploaderUserId)
    .where('notebook_id', '=', notebookId)
    .where('status', '=', 'RESERVED')
    .forUpdate()
    .executeTakeFirst();
  if (!row) {
    throw mediaStateConflict();
  }
  return {
    mediaId,
    notebookId,
    version: row.version,
    reservedUntil: row.reservedUntil,
    mimeType: row.mime_type,
    sizeBytes: Number(row.size_bytes),
    checksumSha256: row.checksum_sha256.toString('base64'),
  };
}
