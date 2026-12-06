import { Injectable } from '@nestjs/common';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import type { Transaction } from 'kysely';
import { DatabaseService } from '../database/database.service';
import type { Database, SessionsTable } from '../database/schema';

const REFRESH_TOKEN_BYTES = 32;
const REFRESH_TOKEN_TTL_MS = 30 * 24 * 60 * 60 * 1_000;

export interface CreatedSession {
  id: string;
  familyId: string;
  refreshToken: string;
  expiresAt: Date;
  absoluteExpiresAt: Date;
}

@Injectable()
export class SessionService {
  constructor(private readonly database: DatabaseService) {}

  private newAbsoluteExpiry(now: Date): Date {
    return new Date(now.getTime() + REFRESH_TOKEN_TTL_MS);
  }

  private generateRefreshToken(): string {
    return randomBytes(REFRESH_TOKEN_BYTES).toString('base64url');
  }

  hashRefreshToken(token: string): string {
    return createHash('sha256').update(token, 'utf8').digest('base64url');
  }

  async createInitial(
    transaction: Transaction<Database>,
    userId: string,
    now: Date,
  ): Promise<CreatedSession> {
    const id = randomUUID();
    const familyId = randomUUID();
    const refreshToken = this.generateRefreshToken();
    const absoluteExpiresAt = this.newAbsoluteExpiry(now);

    await transaction
      .insertInto('sessions')
      .values({
        id,
        user_id: userId,
        family_id: familyId,
        refresh_hash: this.hashRefreshToken(refreshToken),
        expires_at: absoluteExpiresAt,
        absolute_expires_at: absoluteExpiresAt,
        revoked_at: null,
        rotated_at: null,
        created_at: now,
      })
      .execute();

    return {
      id,
      familyId,
      refreshToken,
      expiresAt: absoluteExpiresAt,
      absoluteExpiresAt,
    };
  }

  async rotate(
    transaction: Transaction<Database>,
    session: SessionsTable,
    now: Date,
  ): Promise<CreatedSession> {
    const id = randomUUID();
    const refreshToken = this.generateRefreshToken();
    const expiresAt = session.absolute_expires_at;

    const updated = await transaction
      .updateTable('sessions')
      .set({ revoked_at: now, rotated_at: now })
      .where('id', '=', session.id)
      .where('revoked_at', 'is', null)
      .where('rotated_at', 'is', null)
      .executeTakeFirst();
    if (Number(updated.numUpdatedRows) !== 1) {
      throw new Error('session rotation did not update the source session');
    }

    await transaction
      .insertInto('sessions')
      .values({
        id,
        user_id: session.user_id,
        family_id: session.family_id,
        refresh_hash: this.hashRefreshToken(refreshToken),
        expires_at: expiresAt,
        absolute_expires_at: session.absolute_expires_at,
        revoked_at: null,
        rotated_at: null,
        created_at: now,
      })
      .execute();

    return {
      id,
      familyId: session.family_id,
      refreshToken,
      expiresAt,
      absoluteExpiresAt: session.absolute_expires_at,
    };
  }

  async findActiveById(
    sessionId: string,
    userId: string,
  ): Promise<{ id: string; userId: string } | undefined> {
    const now = new Date();
    const row = await this.database.db
      .selectFrom('sessions')
      .innerJoin('users', 'users.id', 'sessions.user_id')
      .select(['sessions.id', 'sessions.user_id'])
      .where('sessions.id', '=', sessionId)
      .where('sessions.user_id', '=', userId)
      .where('sessions.revoked_at', 'is', null)
      .where('sessions.rotated_at', 'is', null)
      .where('sessions.expires_at', '>', now)
      .where('sessions.absolute_expires_at', '>', now)
      .where('users.deletion_requested_at', 'is', null)
      .executeTakeFirst();

    return row ? { id: row.id, userId: row.user_id } : undefined;
  }

  async findByRefreshHash(
    refreshHash: string,
  ): Promise<SessionsTable | undefined> {
    return this.database.db
      .selectFrom('sessions')
      .selectAll()
      .where('refresh_hash', '=', refreshHash)
      .executeTakeFirst();
  }

  async lockById(
    transaction: Transaction<Database>,
    sessionId: string,
  ): Promise<SessionsTable | undefined> {
    return transaction
      .selectFrom('sessions')
      .selectAll()
      .where('id', '=', sessionId)
      .forUpdate()
      .executeTakeFirst();
  }

  async revokeById(
    sessionId: string,
    userId: string,
    now: Date,
  ): Promise<boolean> {
    const result = await this.database.db
      .updateTable('sessions')
      .set({ revoked_at: now })
      .where('id', '=', sessionId)
      .where('user_id', '=', userId)
      .where('revoked_at', 'is', null)
      .where('rotated_at', 'is', null)
      .where('expires_at', '>', now)
      .where('absolute_expires_at', '>', now)
      .executeTakeFirst();

    return Number(result.numUpdatedRows) === 1;
  }

  async revokeFamily(
    transaction: Transaction<Database>,
    familyId: string,
    now: Date,
  ): Promise<void> {
    await transaction
      .updateTable('sessions')
      .set({ revoked_at: now })
      .where('family_id', '=', familyId)
      .where('revoked_at', 'is', null)
      .execute();
  }

  async revokeAllForUser(
    transaction: Transaction<Database>,
    userId: string,
    now: Date,
  ): Promise<void> {
    await transaction
      .updateTable('sessions')
      .set({ revoked_at: now })
      .where('user_id', '=', userId)
      .where('revoked_at', 'is', null)
      .execute();
  }
}
