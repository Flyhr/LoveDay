import { Injectable } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { PinoLogger } from 'nestjs-pino';
import {
  emailTaken,
  idempotencyConflict,
  invalidCode,
  invalidCredentials,
  invalidRefreshToken,
  unauthenticated,
} from '../common/api-error';
import {
  isUniqueViolation,
  rethrowDependencyError,
} from '../common/database-error';
import { DatabaseService } from '../database/database.service';
import {
  LoginDto,
  RefreshDto,
  RegisterDto,
  ResetPasswordDto,
  TokenPair,
  UserProfile,
} from './auth.dto';
import {
  ACCESS_TOKEN_TTL_SECONDS,
  AccessTokenIdentity,
  AccessTokenService,
} from './access-token.service';
import { AuthRateLimitService } from './auth-rate-limit.service';
import { PasswordHasherService } from './password-hasher.service';
import {
  RegistrationIdempotencyRow,
  RegistrationReplayService,
} from './registration-replay.service';
import { SessionService } from './session.service';
import { verifyAndConsumeVerificationCode } from './verification-code.verifier';

type RegisterOutcome =
  | {
      kind: 'CREATED';
      tokenPair: TokenPair;
      userId: string;
      sessionId: string;
    }
  | { kind: 'EMAIL_TAKEN' }
  | { kind: 'INVALID_CODE' };

type RefreshOutcome =
  | {
      kind: 'ROTATED';
      tokenPair: TokenPair;
      userId: string;
      familyId: string;
      sessionId: string;
    }
  | { kind: 'REPLAY'; familyId: string }
  | { kind: 'INVALID' };

type ResetOutcome =
  | { kind: 'RESET'; userId: string }
  | { kind: 'INVALID_CODE' };

@Injectable()
export class AuthService {
  constructor(
    private readonly database: DatabaseService,
    private readonly rateLimit: AuthRateLimitService,
    private readonly passwords: PasswordHasherService,
    private readonly accessTokens: AccessTokenService,
    private readonly sessions: SessionService,
    private readonly replay: RegistrationReplayService,
    private readonly logger: PinoLogger,
  ) {
    this.logger.setContext(AuthService.name);
  }

  async register(
    input: RegisterDto,
    idempotencyKey: string,
    sourceIp: string,
  ): Promise<TokenPair> {
    return this.run(() =>
      this.registerInternal(input, idempotencyKey, sourceIp),
    );
  }

  async login(input: LoginDto, sourceIp: string): Promise<TokenPair> {
    return this.run(() => this.loginInternal(input, sourceIp));
  }

  async refresh(input: RefreshDto, sourceIp: string): Promise<TokenPair> {
    return this.run(() => this.refreshInternal(input, sourceIp));
  }

  async logout(authorization: string | undefined): Promise<void> {
    return this.run(() => this.logoutInternal(authorization));
  }

  async resetPassword(
    input: ResetPasswordDto,
    sourceIp: string,
  ): Promise<void> {
    return this.run(() => this.resetPasswordInternal(input, sourceIp));
  }

  async getMe(authorization: string | undefined): Promise<UserProfile> {
    return this.run(() => this.getMeInternal(authorization));
  }

  private async registerInternal(
    input: RegisterDto,
    idempotencyKey: string,
    sourceIp: string,
  ): Promise<TokenPair> {
    await this.rateLimit.consumeRegister(input.email, sourceIp);
    const requestHmac = this.replay.buildRequestHmac(input);

    const existingReplay = await this.replay.find(
      input.challengeId,
      idempotencyKey,
    );
    if (existingReplay) {
      return this.resolveReplay(existingReplay, requestHmac);
    }

    const passwordHash = await this.passwords.hash(input.password);
    let outcome: RegisterOutcome;
    try {
      outcome = await this.database.db.transaction().execute(
        async (transaction) => {
          const verification = await verifyAndConsumeVerificationCode(
            transaction,
            {
              challengeId: input.challengeId,
              emailNormalized: input.email,
              purpose: 'REGISTER',
              code: input.code,
            },
          );
          if (verification === 'INVALID') {
            return { kind: 'INVALID_CODE' as const };
          }

          const challenge = await transaction
            .selectFrom('verification_codes')
            .select('expires_at')
            .where('id', '=', input.challengeId)
            .executeTakeFirstOrThrow();

          const existingUser = await transaction
            .selectFrom('users')
            .select('id')
            .where('email_normalized', '=', input.email)
            .executeTakeFirst();
          if (existingUser) {
            return { kind: 'EMAIL_TAKEN' as const };
          }

          const now = new Date();
          const userId = randomUUID();
          await transaction
            .insertInto('users')
            .values({
              id: userId,
              email_normalized: input.email,
              password_hash: passwordHash,
              display_name: '',
              version: 1,
              deletion_requested_at: null,
              created_at: now,
              updated_at: now,
            })
            .execute();

          await transaction
            .insertInto('notebooks')
            .values({
              id: randomUUID(),
              kind: 'PERSONAL',
              owner_user_id: userId,
              version: 1,
              created_at: now,
              archived_at: null,
            })
            .execute();

          const session = await this.sessions.createInitial(
            transaction,
            userId,
            now,
          );
          const tokenPair = await this.issueTokenPair(
            userId,
            session.id,
            session.refreshToken,
          );
          const responseCiphertext = this.replay.encryptTokenPair(
            tokenPair,
            input.challengeId,
            idempotencyKey,
          );
          // The table requires expires_at > created_at. The verifier may have
          // accepted the challenge in the final millisecond, so keep the
          // replay row's creation time strictly before that boundary.
          const replayCreatedAt =
            challenge.expires_at.getTime() <= now.getTime()
              ? new Date(challenge.expires_at.getTime() - 1)
              : now;
          await this.replay.create(transaction, {
            challengeId: input.challengeId,
            idempotencyKey,
            requestHmac,
            sessionId: session.id,
            responseCiphertext,
            expiresAt: challenge.expires_at,
            createdAt: replayCreatedAt,
          });

          return {
            kind: 'CREATED' as const,
            tokenPair,
            userId,
            sessionId: session.id,
          };
        },
      );
    } catch (error) {
      if (isUniqueViolation(error)) {
        const replayAfterConflict = await this.replay.find(
          input.challengeId,
          idempotencyKey,
        );
        if (replayAfterConflict) {
          return this.resolveReplay(replayAfterConflict, requestHmac);
        }

        const user = await this.database.db
          .selectFrom('users')
          .select('id')
          .where('email_normalized', '=', input.email)
          .executeTakeFirst();
        if (user) {
          throw emailTaken();
        }
      }
      throw error;
    }

    if (outcome.kind === 'CREATED') {
      this.logger.info(
        { userId: outcome.userId, sessionId: outcome.sessionId },
        'user registered',
      );
      return outcome.tokenPair;
    }
    if (outcome.kind === 'EMAIL_TAKEN') {
      throw emailTaken();
    }

    const replayAfterInvalid = await this.replay.find(
      input.challengeId,
      idempotencyKey,
    );
    if (replayAfterInvalid) {
      return this.resolveReplay(replayAfterInvalid, requestHmac);
    }
    throw invalidCode();
  }

  private async loginInternal(
    input: LoginDto,
    sourceIp: string,
  ): Promise<TokenPair> {
    const reservationId = await this.rateLimit.reserveLogin(
      input.email,
      sourceIp,
    );

    let passwordRejected = false;
    try {
      const user = await this.database.db
        .selectFrom('users')
        .select(['id', 'password_hash', 'deletion_requested_at'])
        .where('email_normalized', '=', input.email)
        .executeTakeFirst();
      const activeUser =
        user && user.deletion_requested_at === null ? user : null;

      const passwordMatches = await this.passwords.verify(
        activeUser?.password_hash ?? null,
        input.password,
      );
      if (!activeUser || !passwordMatches) {
        passwordRejected = true;
        throw invalidCredentials();
      }

      await this.rateLimit.releaseLoginReservation(
        input.email,
        sourceIp,
        reservationId,
      );

      const verifiedPasswordHash = activeUser.password_hash;
      const created = await this.database.db.transaction().execute(
        async (transaction) => {
          const current = await transaction
            .selectFrom('users')
            .select(['id', 'password_hash', 'deletion_requested_at'])
            .where('id', '=', activeUser.id)
            .forUpdate()
            .executeTakeFirst();
          if (
            !current ||
            current.deletion_requested_at !== null ||
            current.password_hash !== verifiedPasswordHash
          ) {
            return { kind: 'STALE' as const };
          }

          const now = new Date();
          const session = await this.sessions.createInitial(
            transaction,
            activeUser.id,
            now,
          );
          const tokenPair = await this.issueTokenPair(
            activeUser.id,
            session.id,
            session.refreshToken,
          );
          return { kind: 'CREATED' as const, session, tokenPair };
        },
      );

      if (created.kind === 'STALE') {
        throw invalidCredentials();
      }

      this.logger.info(
        { userId: activeUser.id, sessionId: created.session.id },
        'user logged in',
      );
      return created.tokenPair;
    } catch (error) {
      if (!passwordRejected) {
        await this.releaseLoginReservationQuietly(
          input.email,
          sourceIp,
          reservationId,
        );
      }
      throw error;
    }
  }

  private async refreshInternal(
    input: RefreshDto,
    sourceIp: string,
  ): Promise<TokenPair> {
    await this.rateLimit.consumeRefreshIp(sourceIp);

    const refreshHash = this.sessions.hashRefreshToken(input.refreshToken);
    const existing = await this.sessions.findByRefreshHash(refreshHash);
    if (!existing) {
      throw invalidRefreshToken();
    }
    await this.rateLimit.consumeRefreshFamily(existing.family_id);

    const outcome: RefreshOutcome = await this.database.db
      .transaction()
      .execute(async (transaction) => {
        // Lock order is user then session, matching password reset and login.
        // FOR UPDATE also serializes refresh against replay revocation, so a
        // revokeFamily statement starts after a concurrent rotation commits and
        // sees the newly inserted session.
        const user = await transaction
          .selectFrom('users')
          .select(['id', 'deletion_requested_at'])
          .where('id', '=', existing.user_id)
          .forUpdate()
          .executeTakeFirst();
        if (!user || user.deletion_requested_at !== null) {
          await this.sessions.revokeFamily(
            transaction,
            existing.family_id,
            new Date(),
          );
          return { kind: 'INVALID' as const };
        }

        const session = await this.sessions.lockById(
          transaction,
          existing.id,
        );
        const now = new Date();
        if (!session || session.user_id !== existing.user_id) {
          await this.sessions.revokeFamily(
            transaction,
            existing.family_id,
            now,
          );
          return { kind: 'INVALID' as const };
        }
        if (session.revoked_at !== null || session.rotated_at !== null) {
          await this.sessions.revokeFamily(
            transaction,
            session.family_id,
            now,
          );
          return { kind: 'REPLAY' as const, familyId: session.family_id };
        }
        if (
          session.expires_at.getTime() <= now.getTime() ||
          session.absolute_expires_at.getTime() <= now.getTime()
        ) {
          return { kind: 'INVALID' as const };
        }

        const rotated = await this.sessions.rotate(transaction, session, now);
        const tokenPair = await this.issueTokenPair(
          session.user_id,
          rotated.id,
          rotated.refreshToken,
        );
        return {
          kind: 'ROTATED' as const,
          tokenPair,
          userId: session.user_id,
          familyId: session.family_id,
          sessionId: rotated.id,
        };
      });

    if (outcome.kind === 'REPLAY') {
      this.logger.warn(
        { familyId: outcome.familyId },
        'refresh token reuse detected; session family revoked',
      );
      throw invalidRefreshToken();
    }
    if (outcome.kind === 'INVALID') {
      throw invalidRefreshToken();
    }

    this.logger.info(
      {
        userId: outcome.userId,
        sessionId: outcome.sessionId,
        familyId: outcome.familyId,
      },
      'refresh token rotated',
    );
    return outcome.tokenPair;
  }

  private async logoutInternal(
    authorization: string | undefined,
  ): Promise<void> {
    const identity = await this.authenticate(authorization);
    const revoked = await this.sessions.revokeById(
      identity.sessionId,
      identity.userId,
      new Date(),
    );
    if (!revoked) {
      throw unauthenticated();
    }

    this.logger.info(
      { userId: identity.userId, sessionId: identity.sessionId },
      'session logged out',
    );
  }

  private async resetPasswordInternal(
    input: ResetPasswordDto,
    sourceIp: string,
  ): Promise<void> {
    await this.rateLimit.consumeReset(input.email, sourceIp);
    const passwordHash = await this.passwords.hash(input.newPassword);

    const outcome: ResetOutcome = await this.database.db
      .transaction()
      .execute(async (transaction) => {
        const verification = await verifyAndConsumeVerificationCode(
          transaction,
          {
            challengeId: input.challengeId,
            emailNormalized: input.email,
            purpose: 'RESET_PASSWORD',
            code: input.code,
          },
        );
        if (verification === 'INVALID') {
          return { kind: 'INVALID_CODE' as const };
        }

        const user = await transaction
          .selectFrom('users')
          .select('id')
          .where('email_normalized', '=', input.email)
          .where('deletion_requested_at', 'is', null)
          .executeTakeFirst();
        if (!user) {
          return { kind: 'INVALID_CODE' as const };
        }

        const now = new Date();
        const updated = await transaction
          .updateTable('users')
          .set({ password_hash: passwordHash, updated_at: now })
          .where('id', '=', user.id)
          .where('deletion_requested_at', 'is', null)
          .executeTakeFirst();
        if (Number(updated.numUpdatedRows) !== 1) {
          return { kind: 'INVALID_CODE' as const };
        }

        await this.sessions.revokeAllForUser(transaction, user.id, now);
        return { kind: 'RESET' as const, userId: user.id };
      });

    if (outcome.kind === 'INVALID_CODE') {
      throw invalidCode();
    }

    this.logger.info(
      { userId: outcome.userId },
      'password reset completed; sessions revoked',
    );
  }

  private async getMeInternal(
    authorization: string | undefined,
  ): Promise<UserProfile> {
    const identity = await this.authenticate(authorization);
    await this.rateLimit.consumeMe(identity.userId);

    const user = await this.database.db
      .selectFrom('users')
      .select([
        'id',
        'email_normalized',
        'display_name',
        'version',
        'created_at',
      ])
      .where('id', '=', identity.userId)
      .where('deletion_requested_at', 'is', null)
      .executeTakeFirst();
    if (!user) {
      throw unauthenticated();
    }

    return {
      id: user.id,
      email: user.email_normalized,
      displayName: user.display_name,
      version: user.version,
      createdAt: user.created_at.toISOString(),
    };
  }

  async authenticate(
    authorization: string | undefined,
  ): Promise<AccessTokenIdentity> {
    const token = parseBearerToken(authorization);
    const identity = await this.accessTokens.verify(token);
    const session = await this.sessions.findActiveById(
      identity.sessionId,
      identity.userId,
    );
    if (!session) {
      throw unauthenticated();
    }
    return identity;
  }

  private async issueTokenPair(
    userId: string,
    sessionId: string,
    refreshToken: string,
  ): Promise<TokenPair> {
    const accessToken = await this.accessTokens.sign(userId, sessionId);
    return {
      accessToken,
      refreshToken,
      tokenType: 'Bearer',
      expiresIn: ACCESS_TOKEN_TTL_SECONDS,
    };
  }

  private async resolveReplay(
    record: RegistrationIdempotencyRow,
    requestHmac: Buffer,
  ): Promise<TokenPair> {
    const result = await this.replay.resolve(record, requestHmac, new Date());
    if (result.kind === 'REPLAY') {
      this.logger.info(
        {
          challengeId: record.challenge_id,
          sessionId: record.session_id,
        },
        'registration replay served',
      );
      return result.tokenPair;
    }
    if (result.kind === 'IDEMPOTENCY_CONFLICT') {
      throw idempotencyConflict();
    }
    throw emailTaken();
  }

  private async releaseLoginReservationQuietly(
    email: string,
    sourceIp: string,
    reservationId: string,
  ): Promise<void> {
    try {
      await this.rateLimit.releaseLoginReservation(
        email,
        sourceIp,
        reservationId,
      );
    } catch (error) {
      this.logger.warn(
        { errorName: error instanceof Error ? error.name : typeof error },
        'login rate limit reservation release failed',
      );
    }
  }

  private async run<T>(operation: () => Promise<T>): Promise<T> {
    try {
      return await operation();
    } catch (error) {
      rethrowDependencyError(error);
    }
  }
}

function parseBearerToken(authorization: unknown): string {
  if (typeof authorization !== 'string' || authorization.length === 0) {
    throw unauthenticated();
  }

  const parts = authorization.trim().split(/\s+/);
  if (
    parts.length !== 2 ||
    parts[0].toLowerCase() !== 'bearer' ||
    parts[1].length === 0
  ) {
    throw unauthenticated();
  }
  return parts[1];
}
