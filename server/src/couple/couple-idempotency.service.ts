import { Injectable } from '@nestjs/common';
import {
  createCipheriv,
  createDecipheriv,
  createHmac,
  hkdfSync,
  randomBytes,
} from 'node:crypto';
import { sql, Transaction } from 'kysely';
import { idempotencyConflict } from '../common/api-error';
import { lockIdempotencyKey } from '../common/idempotency-lock';
import { readBase64Key } from '../common/keys';
import { Database } from '../database/schema';

const REQUEST_HASH_INFO = 'loveday-couple-idempotency:v1';
const RESPONSE_KEY_INFO = 'loveday-couple-idempotency-response:v1';
const SNAPSHOT_VERSION = 1;
const SNAPSHOT_IV_BYTES = 12;
const SNAPSHOT_TAG_BYTES = 16;

interface SnapshotEnvelope {
  v: number;
  iv: string;
  tag: string;
  data: string;
}

interface IdempotentWriteParams {
  userId: string;
  key: string;
  requestHash: string;
}

export interface IdempotentWriteResult<T> {
  value: T;
  replayed: boolean;
}

@Injectable()
export class CoupleIdempotencyService {
  async execute<T>(
    transaction: Transaction<Database>,
    params: IdempotentWriteParams,
    write: () => Promise<{ status: number; body: T }>,
  ): Promise<IdempotentWriteResult<T>> {
    await lockIdempotencyKey(transaction, params.userId, params.key);

    const existing = await transaction
      .selectFrom('idempotency_keys')
      .selectAll()
      .select(sql<boolean>`"expires_at" <= now()`.as('expired'))
      .where('user_id', '=', params.userId)
      .where('key', '=', params.key)
      .forUpdate()
      .executeTakeFirst();

    if (existing !== undefined && !existing.expired) {
      if (
        existing.request_hash !== params.requestHash ||
        existing.response_status === null
      ) {
        throw idempotencyConflict();
      }
      return {
        value: this.decodeSnapshot(existing.response_body, params),
        replayed: true,
      };
    }

    const result = await write();
    const responseBody = sql<unknown>`${JSON.stringify(
      this.encodeSnapshot(result.body, params),
    )}::jsonb`;
    const expiresAt = sql<Date>`now() + interval '30 days'`;

    if (existing === undefined) {
      await transaction
        .insertInto('idempotency_keys')
        .values({
          user_id: params.userId,
          key: params.key,
          request_hash: params.requestHash,
          response_status: result.status,
          response_body: responseBody,
          expires_at: expiresAt,
        })
        .execute();
    } else {
      await transaction
        .updateTable('idempotency_keys')
        .set({
          request_hash: params.requestHash,
          response_status: result.status,
          response_body: responseBody,
          expires_at: expiresAt,
        })
        .where('user_id', '=', params.userId)
        .where('key', '=', params.key)
        .execute();
    }

    return { value: result.body, replayed: false };
  }

  requestHash(
    operation: string,
    target: string | null,
    version: number | null,
    content: readonly unknown[],
  ): string {
    return createHmac('sha256', this.derivedKey(REQUEST_HASH_INFO))
      .update(JSON.stringify([operation, target, version, content]), 'utf8')
      .digest('base64url');
  }

  private encodeSnapshot(
    value: unknown,
    params: IdempotentWriteParams,
  ): SnapshotEnvelope {
    const iv = randomBytes(SNAPSHOT_IV_BYTES);
    const cipher = createCipheriv(
      'aes-256-gcm',
      this.derivedKey(RESPONSE_KEY_INFO),
      iv,
    );
    cipher.setAAD(this.snapshotAad(params));
    const data = Buffer.concat([
      cipher.update(JSON.stringify(value), 'utf8'),
      cipher.final(),
    ]);
    return {
      v: SNAPSHOT_VERSION,
      iv: iv.toString('base64url'),
      tag: cipher.getAuthTag().toString('base64url'),
      data: data.toString('base64url'),
    };
  }

  private decodeSnapshot<T>(
    stored: unknown,
    params: IdempotentWriteParams,
  ): T {
    if (
      stored === null ||
      typeof stored !== 'object' ||
      Array.isArray(stored)
    ) {
      throw new Error('invalid idempotency snapshot');
    }
    const envelope = stored as Partial<SnapshotEnvelope>;
    if (
      envelope.v !== SNAPSHOT_VERSION ||
      typeof envelope.iv !== 'string' ||
      typeof envelope.tag !== 'string' ||
      typeof envelope.data !== 'string'
    ) {
      throw new Error('invalid idempotency snapshot');
    }

    const tag = Buffer.from(envelope.tag, 'base64url');
    if (tag.length !== SNAPSHOT_TAG_BYTES) {
      throw new Error('invalid idempotency snapshot');
    }
    const decipher = createDecipheriv(
      'aes-256-gcm',
      this.derivedKey(RESPONSE_KEY_INFO),
      Buffer.from(envelope.iv, 'base64url'),
    );
    decipher.setAAD(this.snapshotAad(params));
    decipher.setAuthTag(tag);
    const plaintext = Buffer.concat([
      decipher.update(Buffer.from(envelope.data, 'base64url')),
      decipher.final(),
    ]).toString('utf8');

    return JSON.parse(plaintext) as T;
  }

  private snapshotAad(params: IdempotentWriteParams): Buffer {
    return Buffer.from(
      `v${SNAPSHOT_VERSION}:${params.userId}:${params.key}:${params.requestHash}`,
      'utf8',
    );
  }

  private derivedKey(info: string): Buffer {
    const masterKey = readBase64Key('ACCESS_TOKEN_KEY_BASE64', 32);
    return Buffer.from(
      hkdfSync('sha256', masterKey, Buffer.alloc(0), Buffer.from(info, 'utf8'), 32),
    );
  }
}
