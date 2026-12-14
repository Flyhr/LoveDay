import { randomBytes, randomUUID } from 'node:crypto';
import { INestApplication } from '@nestjs/common';
import { Client } from 'pg';
import { AccessTokenService } from '../../../server/src/auth/access-token.service';
import { hmacVerificationCode } from '../../../server/src/auth/verification-code.crypto';
import { DatabaseService } from '../../../server/src/database/database.service';

export interface SeededUser {
  userId: string;
  notebookId: string;
  sessionId: string;
  accessToken: string;
}

export interface SeedUserOptions {
  email?: string;
  displayName?: string;
}

export async function seedUserWithSession(
  app: INestApplication,
  options: SeedUserOptions = {},
): Promise<SeededUser> {
  const database = app.get(DatabaseService).db;
  const userId = randomUUID();
  const notebookId = randomUUID();
  const sessionId = randomUUID();
  const familyId = randomUUID();
  const now = new Date();
  const expiresAt = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1_000);

  await database.transaction().execute(async (transaction) => {
    await transaction
      .insertInto('users')
      .values({
        id: userId,
        email_normalized:
          options.email ?? `fixture-${userId}@example.invalid`,
        password_hash: 'test-only-password-hash',
        display_name: options.displayName ?? 'Fixture User',
        version: 1,
        deletion_requested_at: null,
        created_at: now,
        updated_at: now,
      })
      .execute();
    await transaction
      .insertInto('notebooks')
      .values({
        id: notebookId,
        kind: 'PERSONAL',
        owner_user_id: userId,
        version: 1,
        created_at: now,
        archived_at: null,
      })
      .execute();
    await transaction
      .insertInto('sessions')
      .values({
        id: sessionId,
        user_id: userId,
        family_id: familyId,
        refresh_hash: randomBytes(32).toString('base64url'),
        expires_at: expiresAt,
        absolute_expires_at: expiresAt,
        revoked_at: null,
        rotated_at: null,
        created_at: now,
      })
      .execute();
  });

  const accessToken = await app
    .get(AccessTokenService)
    .sign(userId, sessionId);
  return { userId, notebookId, sessionId, accessToken };
}

export interface SeedVerificationCodeOptions {
  email: string;
  purpose: 'REGISTER' | 'RESET_PASSWORD';
  code: string;
}

export async function seedVerificationCode(
  client: Client,
  options: SeedVerificationCodeOptions,
): Promise<string> {
  const challengeId = randomUUID();
  await client.query(
    `INSERT INTO verification_codes
       (id, email_normalized, purpose, code_hmac, attempts, expires_at, consumed_at, created_at)
     VALUES ($1, $2, $3, $4, 0, now() + interval '10 minutes', NULL, now())`,
    [
      challengeId,
      options.email.trim().toLowerCase(),
      options.purpose,
      hmacVerificationCode(challengeId, options.code),
    ],
  );
  return challengeId;
}
