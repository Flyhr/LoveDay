import { Injectable } from '@nestjs/common';
import {
  createCipheriv,
  createDecipheriv,
  createHmac,
  hkdfSync,
  randomBytes,
  timingSafeEqual,
} from 'node:crypto';
import type { Transaction, Selectable } from 'kysely';
import { PinoLogger } from 'nestjs-pino';
import { readBase64Key } from '../common/keys';
import { DatabaseService } from '../database/database.service';
import type {
  Database,
  RegistrationIdempotencyTable,
} from '../database/schema';
import { tokenPairSchema, TokenPair } from './auth.dto';

const KEY_ENV = 'REGISTRATION_REPLAY_KEY_BASE64';
const ENVELOPE_VERSION = 1;
const IV_BYTES = 12;
const TAG_BYTES = 16;
const ENVELOPE_HEADER_BYTES = 1 + IV_BYTES + TAG_BYTES;

export interface RegistrationRequest {
  email: string;
  password: string;
  challengeId: string;
  code: string;
}

export type RegistrationIdempotencyRow =
  Selectable<RegistrationIdempotencyTable>;

export type ReplayResolution =
  | { kind: 'REPLAY'; tokenPair: TokenPair }
  | { kind: 'EMAIL_TAKEN' }
  | { kind: 'IDEMPOTENCY_CONFLICT' };

@Injectable()
export class RegistrationReplayService {
  constructor(
    private readonly database: DatabaseService,
    private readonly logger: PinoLogger,
  ) {
    this.logger.setContext(RegistrationReplayService.name);
  }

  buildRequestHmac(input: RegistrationRequest): Buffer {
    const key = this.deriveKey('request-hmac');
    return createHmac('sha256', key)
      .update(
        JSON.stringify([
          input.email,
          input.password,
          input.challengeId,
          input.code,
        ]),
        'utf8',
      )
      .digest();
  }

  encryptTokenPair(
    tokenPair: TokenPair,
    challengeId: string,
    idempotencyKey: string,
  ): Buffer {
    const key = this.deriveKey('response-encryption');
    const iv = randomBytes(IV_BYTES);
    const cipher = createCipheriv('aes-256-gcm', key, iv);
    cipher.setAAD(this.additionalData(challengeId, idempotencyKey));
    const ciphertext = Buffer.concat([
      cipher.update(JSON.stringify(tokenPair), 'utf8'),
      cipher.final(),
    ]);
    const tag = cipher.getAuthTag();

    return Buffer.concat([
      Buffer.from([ENVELOPE_VERSION]),
      iv,
      tag,
      ciphertext,
    ]);
  }

  async find(
    challengeId: string,
    idempotencyKey: string,
  ): Promise<RegistrationIdempotencyRow | undefined> {
    return this.database.db
      .selectFrom('registration_idempotency')
      .selectAll()
      .where('challenge_id', '=', challengeId)
      .where('key', '=', idempotencyKey)
      .executeTakeFirst();
  }

  async create(
    transaction: Transaction<Database>,
    input: {
      challengeId: string;
      idempotencyKey: string;
      requestHmac: Buffer;
      sessionId: string;
      responseCiphertext: Buffer;
      expiresAt: Date;
      createdAt: Date;
    },
  ): Promise<void> {
    await transaction
      .insertInto('registration_idempotency')
      .values({
        challenge_id: input.challengeId,
        key: input.idempotencyKey,
        request_hmac: input.requestHmac,
        session_id: input.sessionId,
        response_ciphertext: input.responseCiphertext,
        expires_at: input.expiresAt,
        created_at: input.createdAt,
      })
      .execute();
  }

  async resolve(
    record: RegistrationIdempotencyRow,
    requestHmac: Buffer,
    now: Date,
  ): Promise<ReplayResolution> {
    const storedHmac = Buffer.isBuffer(record.request_hmac)
      ? record.request_hmac
      : Buffer.from(record.request_hmac);
    if (
      storedHmac.length !== requestHmac.length ||
      !timingSafeEqual(storedHmac, requestHmac)
    ) {
      return { kind: 'IDEMPOTENCY_CONFLICT' };
    }

    if (record.expires_at.getTime() <= now.getTime()) {
      return { kind: 'EMAIL_TAKEN' };
    }

    const challenge = await this.database.db
      .selectFrom('verification_codes')
      .select('expires_at')
      .where('id', '=', record.challenge_id)
      .executeTakeFirst();
    if (!challenge || challenge.expires_at.getTime() <= now.getTime()) {
      return { kind: 'EMAIL_TAKEN' };
    }

    const session = await this.database.db
      .selectFrom('sessions')
      .innerJoin('users', 'users.id', 'sessions.user_id')
      .select([
        'sessions.id',
        'sessions.revoked_at',
        'sessions.rotated_at',
        'sessions.expires_at',
        'sessions.absolute_expires_at',
      ])
      .where('sessions.id', '=', record.session_id)
      .where('users.deletion_requested_at', 'is', null)
      .executeTakeFirst();
    if (
      !session ||
      session.revoked_at !== null ||
      session.rotated_at !== null ||
      session.expires_at.getTime() <= now.getTime() ||
      session.absolute_expires_at.getTime() <= now.getTime()
    ) {
      return { kind: 'EMAIL_TAKEN' };
    }

    try {
      return {
        kind: 'REPLAY',
        tokenPair: this.decryptTokenPair(
          record.response_ciphertext,
          record.challenge_id,
          record.key,
        ),
      };
    } catch (error) {
      this.logger.warn(
        {
          challengeId: record.challenge_id,
          errorName: error instanceof Error ? error.name : typeof error,
        },
        'registration replay response could not be decrypted',
      );
      return { kind: 'EMAIL_TAKEN' };
    }
  }

  private decryptTokenPair(
    envelope: Buffer,
    challengeId: string,
    idempotencyKey: string,
  ): TokenPair {
    if (envelope.length <= ENVELOPE_HEADER_BYTES) {
      throw new Error('registration replay envelope is too short');
    }
    if (envelope[0] !== ENVELOPE_VERSION) {
      throw new Error('unsupported registration replay envelope version');
    }

    const ivStart = 1;
    const tagStart = ivStart + IV_BYTES;
    const ciphertextStart = tagStart + TAG_BYTES;
    const iv = envelope.subarray(ivStart, tagStart);
    const tag = envelope.subarray(tagStart, ciphertextStart);
    const ciphertext = envelope.subarray(ciphertextStart);

    const key = this.deriveKey('response-encryption');
    const decipher = createDecipheriv('aes-256-gcm', key, iv);
    decipher.setAAD(this.additionalData(challengeId, idempotencyKey));
    decipher.setAuthTag(tag);
    const plaintext = Buffer.concat([
      decipher.update(ciphertext),
      decipher.final(),
    ]).toString('utf8');

    return tokenPairSchema.parse(JSON.parse(plaintext));
  }

  private deriveKey(purpose: 'request-hmac' | 'response-encryption'): Buffer {
    const masterKey = readBase64Key(KEY_ENV, 32);
    return Buffer.from(
      hkdfSync(
        'sha256',
        masterKey,
        Buffer.alloc(0),
        Buffer.from(`loveday-registration-replay:${purpose}:v1`, 'utf8'),
        32,
      ),
    );
  }

  private additionalData(
    challengeId: string,
    idempotencyKey: string,
  ): Buffer {
    return Buffer.from(
      `registration_idempotency:v1:${challengeId}:${idempotencyKey}`,
      'utf8',
    );
  }
}
