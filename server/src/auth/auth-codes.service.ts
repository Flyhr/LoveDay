import { Injectable } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { PinoLogger } from 'nestjs-pino';
import { ApiError, serviceUnavailable } from '../common/api-error';
import { ConfigurationError } from '../common/configuration-error';
import { DatabaseService } from '../database/database.service';
import { CodeSendReadinessService } from './code-send-readiness.service';
import { RateLimitService } from './rate-limit.service';
import { CodeRequestDto, CodeSent } from './auth-codes.dto';
import {
  encryptEmailEnvelope,
  generateVerificationCode,
  hmacVerificationCode,
} from './verification-code.crypto';

const CODE_TTL_SECONDS = 600;
const CODE_TTL_MS = CODE_TTL_SECONDS * 1_000;

@Injectable()
export class AuthCodesService {
  constructor(
    private readonly database: DatabaseService,
    private readonly rateLimit: RateLimitService,
    private readonly readiness: CodeSendReadinessService,
    private readonly logger: PinoLogger,
  ) {
    this.logger.setContext(AuthCodesService.name);
  }

  async requestCode(input: CodeRequestDto, sourceIp: string): Promise<CodeSent> {
    try {
      await this.rateLimit.consume(input.email, input.purpose, sourceIp);
      await this.readiness.assertReady();

      const eligible = await this.isDeliveryEligible(
        input.email,
        input.purpose,
      );
      if (!eligible) {
        return { challengeId: randomUUID(), expiresIn: CODE_TTL_SECONDS };
      }

      return await this.enqueue(input);
    } catch (error) {
      if (error instanceof ApiError) {
        throw error;
      }
      this.logger.error(
        {
          errorName: error instanceof Error ? error.name : typeof error,
        },
        'unexpected auth code request failure',
      );
      throw serviceUnavailable();
    }
  }

  private async isDeliveryEligible(
    emailNormalized: string,
    purpose: 'REGISTER' | 'RESET_PASSWORD',
  ): Promise<boolean> {
    try {
      const user = await this.database.db
        .selectFrom('users')
        .select('id')
        .where('email_normalized', '=', emailNormalized)
        .executeTakeFirst();

      return purpose === 'REGISTER' ? user === undefined : user !== undefined;
    } catch (error) {
      this.logDatabaseFailure(error, 'failed to determine code delivery eligibility');
      throw serviceUnavailable();
    }
  }

  private async enqueue(input: CodeRequestDto): Promise<CodeSent> {
    const now = new Date();
    const expiresAt = new Date(now.getTime() + CODE_TTL_MS);
    const challengeId = randomUUID();
    const outboxId = randomUUID();
    const jobId = randomUUID();

    let codeHmac: string;
    let envelope: Buffer;
    try {
      const code = generateVerificationCode();
      codeHmac = hmacVerificationCode(challengeId, code);
      envelope = encryptEmailEnvelope(
        {
          email: input.email,
          code,
          purpose: input.purpose,
          expiresAt: expiresAt.toISOString(),
        },
        challengeId,
      );
    } catch (error) {
      if (error instanceof ConfigurationError) {
        throw serviceUnavailable();
      }
      throw error;
    }

    let supersededPendingJobs = 0;
    try {
      // Any future challenge cleanup must exclude rows whose email_outbox
      // still has a PENDING/RUNNING job; deleting a challenge cascades to both.
      await this.database.db.transaction().execute(async (transaction) => {
        const supersededCodes = await transaction
          .updateTable('verification_codes')
          .set({ consumed_at: now })
          .where('email_normalized', '=', input.email)
          .where('purpose', '=', input.purpose)
          .where('consumed_at', 'is', null)
          .returning('id')
          .execute();

        if (supersededCodes.length > 0) {
          // Only PENDING jobs are cancelled. RUNNING or DONE jobs may already
          // have been accepted by SMTP and are kept as residual records.
          const cancelledJobs = await transaction
            .updateTable('jobs')
            .set({
              status: 'FAILED',
              locked_until: null,
              last_error_code: 'SUPERSEDED_BY_NEW_CODE',
            })
            .where('kind', '=', 'SEND_EMAIL')
            .where('status', '=', 'PENDING')
            .where('email_outbox_id', 'in', (expressionBuilder) =>
              expressionBuilder
                .selectFrom('email_outbox')
                .select('id')
                .where(
                  'challenge_id',
                  'in',
                  supersededCodes.map((code) => code.id),
                ),
            )
            .execute();
          supersededPendingJobs = cancelledJobs.reduce(
            (count, result) => count + Number(result.numUpdatedRows),
            0,
          );
        }

        await transaction
          .insertInto('verification_codes')
          .values({
            id: challengeId,
            email_normalized: input.email,
            purpose: input.purpose,
            code_hmac: codeHmac,
            attempts: 0,
            expires_at: expiresAt,
            consumed_at: null,
            created_at: now,
          })
          .execute();

        await transaction
          .insertInto('email_outbox')
          .values({
            id: outboxId,
            challenge_id: challengeId,
            envelope,
            created_at: now,
          })
          .execute();

        await transaction
          .insertInto('jobs')
          .values({
            id: jobId,
            user_id: null,
            media_id: null,
            export_id: null,
            email_outbox_id: outboxId,
            kind: 'SEND_EMAIL',
            status: 'PENDING',
            attempts: 0,
            run_after: now,
            locked_until: null,
            last_error_code: null,
            created_at: now,
          })
          .execute();
      });
    } catch (error) {
      this.logDatabaseFailure(error, 'failed to enqueue verification code email');
      throw serviceUnavailable();
    }

    this.logger.info(
      {
        challengeId,
        purpose: input.purpose,
        supersededPendingJobs,
      },
      'verification code email enqueued',
    );
    return { challengeId, expiresIn: CODE_TTL_SECONDS };
  }

  private logDatabaseFailure(error: unknown, message: string): void {
    if (error instanceof ApiError) {
      return;
    }
    this.logger.warn(
      {
        errorName: error instanceof Error ? error.name : typeof error,
        errorCode:
          error !== null &&
          typeof error === 'object' &&
          'code' in error &&
          typeof (error as { code?: unknown }).code === 'string'
            ? (error as { code: string }).code
            : undefined,
      },
      message,
    );
  }
}
