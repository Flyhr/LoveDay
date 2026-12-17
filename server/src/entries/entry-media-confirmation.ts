import {
  createHmac,
  hkdfSync,
  randomUUID,
  timingSafeEqual,
} from 'node:crypto';
import { sql, type Transaction } from 'kysely';
import { confirmationInvalid } from '../common/api-error';
import { readBase64Key } from '../common/keys';
import type {
  Database,
  EntryMediaRecycleConfirmationsTable,
} from '../database/schema';
import type { MediaKind } from '../media/media.dto';

export const RECYCLE_BIN_LIMIT_BYTES = 10_737_418_240;

const QUOTA_LOCK_PREFIX = 'media-recycle-quota:v1:';
const CONFIRMATION_KEY_INFO = 'loveday-entry-media-confirmation:v1';
const CONFIRMATION_TOKEN_DOMAIN = 'entry-media-recycle-confirmation:v1:';
const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SIGNATURE_PATTERN = /^[A-Za-z0-9_-]{43}$/;
const MEDIA_KINDS = new Set<MediaKind>(['IMAGE', 'AUDIO', 'VIDEO', 'FILE']);

export interface BlockedAttachment {
  mediaId: string;
  kind: MediaKind;
  sizeBytes: number;
  displayName: string | null;
}

export interface RecycleBinQuotaDetails {
  entryVersion: number;
  limitBytes: number;
  usedBytes: number;
  remainingBytes: number;
  confirmationToken: string;
  confirmationExpiresAt: string;
  attachments: BlockedAttachment[];
}

export type ConfirmationRow = Pick<
  EntryMediaRecycleConfirmationsTable,
  | 'id'
  | 'user_id'
  | 'notebook_id'
  | 'entry_id'
  | 'entry_version'
  | 'edit_hash'
  | 'request_hash'
  | 'idempotency_key'
  | 'blocked_attachments'
  | 'used_bytes'
  | 'remaining_bytes'
  | 'created_at'
  | 'expires_at'
  | 'retain_until'
  | 'used_at'
> & {
  token_active: boolean;
};

export async function lockRecycleQuota(
  transaction: Transaction<Database>,
  userId: string,
): Promise<void> {
  await sql`select pg_advisory_xact_lock(hashtextextended(${`${QUOTA_LOCK_PREFIX}${userId}`}, 0))`.execute(
    transaction,
  );
}

export async function readRecycleBinUsedBytes(
  transaction: Transaction<Database>,
  uploaderUserId: string,
): Promise<number> {
  const row = await transaction
    .selectFrom('media_recycle_bin')
    .innerJoin('media', (join) =>
      join
        .onRef('media.id', '=', 'media_recycle_bin.media_id')
        .onRef('media.notebook_id', '=', 'media_recycle_bin.notebook_id'),
    )
    .select(sql<string>`coalesce(sum("media"."size_bytes"), 0)::bigint`.as('used'))
    .where('media.uploader_user_id', '=', uploaderUserId)
    .where(
      sql<boolean>`"media_recycle_bin"."removed_at" > clock_timestamp() - interval '720 hours'`,
    )
    .executeTakeFirstOrThrow();
  return Number(row.used);
}

export function confirmationTokenForId(id: string): string {
  const signature = createHmac('sha256', confirmationKey())
    .update(`${CONFIRMATION_TOKEN_DOMAIN}${id}`)
    .digest('base64url');
  return `${id}.${signature}`;
}

export function parseConfirmationTokenId(token: string): string | undefined {
  const separator = token.indexOf('.');
  if (separator <= 0 || separator !== token.length - 44) {
    return undefined;
  }
  const id = token.slice(0, separator);
  const signature = token.slice(separator + 1);
  if (!UUID_PATTERN.test(id) || !SIGNATURE_PATTERN.test(signature)) {
    return undefined;
  }
  const expected = Buffer.from(confirmationTokenForId(id).slice(separator + 1));
  const actual = Buffer.from(signature);
  if (expected.length !== actual.length || !timingSafeEqual(expected, actual)) {
    return undefined;
  }
  return id;
}

export function parseBlockedAttachments(value: unknown): BlockedAttachment[] {
  if (!Array.isArray(value) || value.length < 1 || value.length > 20) {
    throw confirmationInvalid();
  }
  const attachments: BlockedAttachment[] = [];
  for (const item of value) {
    if (item === null || typeof item !== 'object') {
      throw confirmationInvalid();
    }
    const candidate = item as Record<string, unknown>;
    const mediaId = candidate.mediaId;
    const kind = candidate.kind;
    const sizeBytes = candidate.sizeBytes;
    const displayName = candidate.displayName;
    if (
      typeof mediaId !== 'string' ||
      mediaId.length === 0 ||
      typeof kind !== 'string' ||
      !MEDIA_KINDS.has(kind as MediaKind) ||
      typeof sizeBytes !== 'number' ||
      !Number.isSafeInteger(sizeBytes) ||
      sizeBytes <= 0 ||
      (displayName !== null && typeof displayName !== 'string')
    ) {
      throw confirmationInvalid();
    }
    attachments.push({
      mediaId,
      kind: kind as MediaKind,
      sizeBytes,
      displayName: displayName as string | null,
    });
  }
  return attachments;
}

export async function insertRecycleQuotaChallenge(
  transaction: Transaction<Database>,
  params: {
    userId: string;
    notebookId: string;
    entryId: string;
    entryVersion: number;
    editHash: string;
    requestHash: string;
    idempotencyKey: string;
    attachments: BlockedAttachment[];
    usedBytes: number;
    remainingBytes: number;
  },
): Promise<RecycleBinQuotaDetails> {
  const id = randomUUID();
  const inserted = await transaction
    .insertInto('entry_media_recycle_confirmations')
    .values({
      id,
      user_id: params.userId,
      notebook_id: params.notebookId,
      entry_id: params.entryId,
      entry_version: params.entryVersion,
      edit_hash: params.editHash,
      request_hash: params.requestHash,
      idempotency_key: params.idempotencyKey,
      blocked_attachments: sql<unknown>`${JSON.stringify(params.attachments)}::jsonb`,
      used_bytes: String(params.usedBytes),
      remaining_bytes: String(params.remainingBytes),
      created_at: sql<Date>`clock_timestamp()`,
      expires_at: sql<Date>`clock_timestamp() + interval '15 minutes'`,
      retain_until: sql<Date>`clock_timestamp() + interval '24 hours'`,
      used_at: null,
    })
    .returning(['id', 'entry_version', 'blocked_attachments', 'expires_at'])
    .executeTakeFirstOrThrow();
  return detailsFromChallenge({
    id: inserted.id,
    entry_version: inserted.entry_version,
    blocked_attachments: inserted.blocked_attachments,
    expires_at: inserted.expires_at,
    used_bytes: String(params.usedBytes),
    remaining_bytes: String(params.remainingBytes),
  });
}

export function detailsFromChallenge(
  challenge: Pick<
    ConfirmationRow,
    | 'id'
    | 'entry_version'
    | 'blocked_attachments'
    | 'expires_at'
    | 'used_bytes'
    | 'remaining_bytes'
  >,
): RecycleBinQuotaDetails {
  return {
    entryVersion: challenge.entry_version,
    limitBytes: RECYCLE_BIN_LIMIT_BYTES,
    usedBytes: Number(challenge.used_bytes),
    remainingBytes: Number(challenge.remaining_bytes),
    confirmationToken: confirmationTokenForId(challenge.id),
    confirmationExpiresAt: challenge.expires_at.toISOString(),
    attachments: parseBlockedAttachments(challenge.blocked_attachments),
  };
}

export async function loadChallengeByKeyForUpdate(
  transaction: Transaction<Database>,
  userId: string,
  idempotencyKey: string,
): Promise<ConfirmationRow | undefined> {
  return transaction
    .selectFrom('entry_media_recycle_confirmations')
    .select([
      'id',
      'user_id',
      'notebook_id',
      'entry_id',
      'entry_version',
      'edit_hash',
      'request_hash',
      'idempotency_key',
      'blocked_attachments',
      'used_bytes',
      'remaining_bytes',
      'created_at',
      'expires_at',
      'retain_until',
      'used_at',
      sql<boolean>`"expires_at" > clock_timestamp()`.as('token_active'),
    ])
    .where('user_id', '=', userId)
    .where('idempotency_key', '=', idempotencyKey)
    .where(sql<boolean>`"retain_until" > clock_timestamp()`)
    .orderBy('created_at', 'desc')
    .orderBy('id', 'desc')
    .limit(1)
    .forUpdate()
    .executeTakeFirst();
}

export async function loadChallengeByIdForUpdate(
  transaction: Transaction<Database>,
  id: string,
): Promise<ConfirmationRow | undefined> {
  return transaction
    .selectFrom('entry_media_recycle_confirmations')
    .select([
      'id',
      'user_id',
      'notebook_id',
      'entry_id',
      'entry_version',
      'edit_hash',
      'request_hash',
      'idempotency_key',
      'blocked_attachments',
      'used_bytes',
      'remaining_bytes',
      'created_at',
      'expires_at',
      'retain_until',
      'used_at',
      sql<boolean>`"expires_at" > clock_timestamp()`.as('token_active'),
    ])
    .where('id', '=', id)
    .forUpdate()
    .executeTakeFirst();
}

export async function markChallengeUsed(
  transaction: Transaction<Database>,
  id: string,
): Promise<void> {
  const updated = await transaction
    .updateTable('entry_media_recycle_confirmations')
    .set({ used_at: sql<Date>`clock_timestamp()` })
    .where('id', '=', id)
    .where('used_at', 'is', null)
    .returning('id')
    .executeTakeFirst();
  if (updated === undefined) {
    throw confirmationInvalid();
  }
}

function confirmationKey(): Buffer {
  return Buffer.from(
    hkdfSync(
      'sha256',
      readBase64Key('ACCESS_TOKEN_KEY_BASE64', 32),
      Buffer.alloc(0),
      CONFIRMATION_KEY_INFO,
      32,
    ),
  );
}
