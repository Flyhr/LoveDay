import { timingSafeEqual } from 'node:crypto';
import { Kysely, PostgresDialect, sql } from 'kysely';
import nodemailer from 'nodemailer';
import { Pool } from 'pg';
import pino, { Logger } from 'pino';
import {
  assertEmailEncryptionKey,
  assertVerificationCodeHmacKey,
  decryptEmailEnvelope,
  EmailEnvelopePayload,
  EnvelopeError,
  hmacVerificationCode,
} from '../auth/verification-code.crypto';
import { ConfigurationError } from '../common/configuration-error';
import { readDatabaseConfig, readSmtpConfig, SmtpConfig } from '../config/env';
import { Database } from '../database/schema';

const MAX_ATTEMPTS = 3;
const LEASE_SECONDS = 120;
const BACKOFF_SECONDS = [30, 120];
const POLL_INTERVAL_MS = 1_000;
const ERROR_SLEEP_MS = 5_000;

interface ClaimedJob {
  id: string;
  attempts: number;
}

interface JobContext {
  challenge_id: string;
  email_normalized: string;
  purpose: 'REGISTER' | 'RESET_PASSWORD' | 'DELETE_ACCOUNT';
  code_attempts: number;
  code_hmac: string;
  expires_at: Date;
  consumed_at: Date | null;
  envelope: Buffer;
}

interface SmtpFailure {
  retryable: boolean;
  code: string;
}

const logger = pino({
  level: process.env.LOG_LEVEL ?? 'info',
  base: { service: 'email-worker' },
});

export class EmailWorker {
  private readonly transporter: ReturnType<typeof nodemailer.createTransport>;
  private stopping = false;

  constructor(
    private readonly database: Kysely<Database>,
    private readonly smtp: SmtpConfig,
    private readonly log: Logger,
  ) {
    this.transporter = nodemailer.createTransport({
      host: smtp.host,
      port: smtp.port,
      secure: false,
      connectionTimeout: 10_000,
      greetingTimeout: 10_000,
      socketTimeout: 20_000,
    });
  }

  stop(): void {
    this.stopping = true;
  }

  async run(): Promise<void> {
    while (!this.stopping) {
      try {
        const processed = await this.processNext();
        if (!processed) {
          await sleep(POLL_INTERVAL_MS);
        }
      } catch (error) {
        this.log.error(
          {
            errorName: error instanceof Error ? error.name : typeof error,
            errorCode: safeErrorCode(error),
          },
          'email worker iteration failed; retrying later',
        );
        await sleep(ERROR_SLEEP_MS);
      }
    }
  }

  private async processNext(): Promise<boolean> {
    const job = await this.claimJob();
    if (!job) {
      return false;
    }

    try {
      await this.deliver(job);
    } catch (error) {
      this.log.error(
        {
          jobId: job.id,
          attempt: job.attempts,
          errorName: error instanceof Error ? error.name : typeof error,
          errorCode: safeErrorCode(error),
        },
        'email job processing failed before a terminal update',
      );
      // Leave the job RUNNING; lease recovery returns it to PENDING.
    }

    return true;
  }

  private async deliver(job: ClaimedJob): Promise<void> {
    const context = await this.loadContext(job.id);
    if (!context) {
      await this.markFailed(job.id, job.attempts, 'EMAIL_CONTEXT_MISSING');
      return;
    }

    if (context.consumed_at !== null) {
      await this.markFailed(job.id, job.attempts, 'VERIFICATION_CODE_CONSUMED');
      return;
    }
    if (context.expires_at.getTime() <= Date.now()) {
      await this.markFailed(job.id, job.attempts, 'VERIFICATION_CODE_EXPIRED');
      return;
    }
    if (context.code_attempts >= 5) {
      await this.markFailed(job.id, job.attempts, 'VERIFICATION_CODE_ATTEMPTS_EXHAUSTED');
      return;
    }
    if (
      context.purpose !== 'REGISTER' &&
      context.purpose !== 'RESET_PASSWORD'
    ) {
      await this.markFailed(job.id, job.attempts, 'UNSUPPORTED_EMAIL_PURPOSE');
      return;
    }

    let payload: EmailEnvelopePayload;
    try {
      payload = decryptEmailEnvelope(context.envelope, context.challenge_id);
    } catch (error) {
      if (error instanceof ConfigurationError) {
        throw error;
      }
      if (error instanceof EnvelopeError) {
        this.log.error(
          {
            jobId: job.id,
            challengeId: context.challenge_id,
            errorName: error.name,
          },
          'email envelope could not be decrypted',
        );
        await this.markFailed(job.id, job.attempts, 'EMAIL_ENVELOPE_INVALID');
        return;
      }
      throw error;
    }

    if (
      payload.email !== context.email_normalized ||
      payload.purpose !== context.purpose
    ) {
      await this.markFailed(job.id, job.attempts, 'EMAIL_ENVELOPE_MISMATCH');
      return;
    }
    if (!constantTimeEqual(
      hmacVerificationCode(context.challenge_id, payload.code),
      context.code_hmac,
    )) {
      await this.markFailed(job.id, job.attempts, 'VERIFICATION_CODE_HMAC_MISMATCH');
      return;
    }

    try {
      await this.transporter.sendMail({
        from: this.smtp.from,
        to: payload.email,
        subject:
          payload.purpose === 'REGISTER'
            ? 'LoveDay 注册验证码'
            : 'LoveDay 重置密码验证码',
        text: `你的 LoveDay 验证码是 ${payload.code}，10 分钟内有效。如非本人操作，请忽略此邮件。`,
      });
    } catch (error) {
      const failure = classifySmtpFailure(error);
      if (failure.retryable && job.attempts < MAX_ATTEMPTS) {
        const delaySeconds = retryDelaySeconds(job.attempts);
        await this.scheduleRetry(job.id, job.attempts, failure.code, delaySeconds);
        this.log.warn(
          {
            jobId: job.id,
            attempt: job.attempts,
            retryInSeconds: delaySeconds,
            failureCode: failure.code,
          },
          'email delivery failed; retry scheduled',
        );
        return;
      }

      await this.markFailed(job.id, job.attempts, failure.code);
      this.log.error(
        {
          jobId: job.id,
          attempt: job.attempts,
          failureCode: failure.code,
        },
        'email delivery failed permanently',
      );
      return;
    }

    await this.markDone(job.id, job.attempts);
    this.log.info({ jobId: job.id, attempt: job.attempts }, 'email delivered');
  }

  private async claimJob(): Promise<ClaimedJob | null> {
    return this.database.transaction().execute(async (transaction) => {
      // A worker that died after SMTP acceptance may cause a duplicate send
      // when this lease is recovered. Delivery is at-least-once, not exactly-once.
      // Recovery uses the same 3-attempt/30s/120s policy, measured from the
      // expired lease time (or now when no lease time is available).
      await sql`
        UPDATE jobs
        SET status = CASE
              WHEN attempts >= ${MAX_ATTEMPTS} THEN 'FAILED'
              ELSE 'PENDING'
            END,
            locked_until = NULL,
            run_after = CASE
              WHEN attempts >= ${MAX_ATTEMPTS} THEN run_after
              ELSE COALESCE(locked_until, now()) + make_interval(
                secs => CASE
                  WHEN attempts <= 1 THEN ${BACKOFF_SECONDS[0]}::int
                  ELSE ${BACKOFF_SECONDS[1]}::int
                END
              )
            END,
            last_error_code = CASE
              WHEN attempts >= ${MAX_ATTEMPTS} THEN 'MAX_ATTEMPTS_EXCEEDED'
              ELSE 'LEASE_EXPIRED'
            END
        WHERE kind = 'SEND_EMAIL'
          AND status = 'RUNNING'
          AND (locked_until IS NULL OR locked_until < now())
      `.execute(transaction);

      await sql`
        UPDATE jobs
        SET status = 'FAILED', locked_until = NULL,
            last_error_code = 'MAX_ATTEMPTS_EXCEEDED'
        WHERE kind = 'SEND_EMAIL'
          AND status = 'PENDING'
          AND attempts >= ${MAX_ATTEMPTS}
      `.execute(transaction);

      const candidate = await sql<ClaimedJob>`
        SELECT id, attempts
        FROM jobs
        WHERE kind = 'SEND_EMAIL'
          AND status = 'PENDING'
          AND run_after <= now()
          AND attempts < ${MAX_ATTEMPTS}
        ORDER BY run_after, id
        FOR UPDATE SKIP LOCKED
        LIMIT 1
      `.execute(transaction);
      const job = candidate.rows[0];
      if (!job) {
        return null;
      }

      await sql`
        UPDATE jobs
        SET status = 'RUNNING',
            attempts = ${job.attempts + 1},
            locked_until = now() + make_interval(secs => ${LEASE_SECONDS}),
            last_error_code = NULL
        WHERE id = ${job.id}
          AND status = 'PENDING'
          AND attempts = ${job.attempts}
      `.execute(transaction);

      return { ...job, attempts: job.attempts + 1 };
    });
  }

  private async loadContext(jobId: string): Promise<JobContext | null> {
    const result = await sql<JobContext>`
      SELECT
        vc.id AS challenge_id,
        vc.email_normalized,
        vc.purpose,
        vc.attempts AS code_attempts,
        vc.code_hmac,
        vc.expires_at,
        vc.consumed_at,
        eo.envelope
      FROM jobs j
      JOIN email_outbox eo ON eo.id = j.email_outbox_id
      JOIN verification_codes vc ON vc.id = eo.challenge_id
      WHERE j.id = ${jobId}
    `.execute(this.database);
    return result.rows[0] ?? null;
  }

  private async markDone(jobId: string, attempt: number): Promise<void> {
    await sql`
      UPDATE jobs
      SET status = 'DONE', locked_until = NULL, last_error_code = NULL
      WHERE id = ${jobId}
        AND status = 'RUNNING'
        AND attempts = ${attempt}
        AND locked_until IS NOT NULL
        AND locked_until > now()
    `.execute(this.database);
  }

  private async markFailed(
    jobId: string,
    attempt: number,
    errorCode: string,
  ): Promise<void> {
    await sql`
      UPDATE jobs
      SET status = 'FAILED', locked_until = NULL, last_error_code = ${errorCode}
      WHERE id = ${jobId}
        AND status = 'RUNNING'
        AND attempts = ${attempt}
        AND locked_until IS NOT NULL
        AND locked_until > now()
    `.execute(this.database);
  }

  private async scheduleRetry(
    jobId: string,
    attempt: number,
    errorCode: string,
    delaySeconds: number,
  ): Promise<void> {
    await sql`
      UPDATE jobs
      SET status = 'PENDING', locked_until = NULL,
          run_after = now() + make_interval(secs => ${delaySeconds}),
          last_error_code = ${errorCode}
      WHERE id = ${jobId}
        AND status = 'RUNNING'
        AND attempts = ${attempt}
        AND locked_until IS NOT NULL
        AND locked_until > now()
        AND attempts < ${MAX_ATTEMPTS}
    `.execute(this.database);
  }
}

function retryDelaySeconds(attempt: number): number {
  return BACKOFF_SECONDS[Math.min(attempt - 1, BACKOFF_SECONDS.length - 1)];
}

function classifySmtpFailure(error: unknown): SmtpFailure {
  if (error !== null && typeof error === 'object') {
    const responseCode = (error as { responseCode?: unknown }).responseCode;
    if (typeof responseCode === 'number') {
      if (responseCode >= 500) {
        return { retryable: false, code: 'SMTP_PERMANENT' };
      }
      if (responseCode >= 400) {
        return { retryable: true, code: 'SMTP_TRANSIENT' };
      }
    }

    const code = (error as { code?: unknown }).code;
    if (typeof code === 'string') {
      if (code === 'EAUTH') {
        return { retryable: false, code: 'SMTP_AUTH' };
      }
      if (
        [
          'ECONNECTION',
          'ETIMEDOUT',
          'ESOCKET',
          'EDNS',
          'ECONNRESET',
          'EPIPE',
        ].includes(code)
      ) {
        return { retryable: true, code: 'SMTP_TRANSPORT' };
      }
    }
  }

  return { retryable: false, code: 'SMTP_UNKNOWN' };
}

function constantTimeEqual(left: string, right: string): boolean {
  const leftBytes = Buffer.from(left, 'utf8');
  const rightBytes = Buffer.from(right, 'utf8');
  return (
    leftBytes.length === rightBytes.length &&
    timingSafeEqual(leftBytes, rightBytes)
  );
}

function safeErrorCode(error: unknown): string | undefined {
  if (
    error !== null &&
    typeof error === 'object' &&
    'code' in error &&
    typeof (error as { code?: unknown }).code === 'string'
  ) {
    return (error as { code: string }).code;
  }
  return undefined;
}

function sleep(milliseconds: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}

async function main(): Promise<void> {
  const databaseConfig = readDatabaseConfig();
  const smtpConfig = readSmtpConfig();
  assertEmailEncryptionKey();
  assertVerificationCodeHmacKey();

  const pool = new Pool({
    host: databaseConfig.host,
    port: databaseConfig.port,
    database: databaseConfig.database,
    user: databaseConfig.user,
    password: databaseConfig.password,
    max: 2,
    connectionTimeoutMillis: 3_000,
    idleTimeoutMillis: 10_000,
  });
  pool.on('error', (error: Error & { code?: string }) => {
    logger.warn(
      {
        dependency: 'database',
        errorName: error.name,
        errorCode: error.code,
      },
      'worker PostgreSQL idle client error; pg-pool will discard it',
    );
  });
  const database = new Kysely<Database>({
    dialect: new PostgresDialect({ pool }),
  });
  const worker = new EmailWorker(database, smtpConfig, logger);

  const stop = (): void => worker.stop();
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);

  try {
    logger.info('email worker started');
    await worker.run();
    logger.info('email worker stopped');
  } finally {
    await database.destroy();
  }
}

void main().catch((error: unknown) => {
  logger.error(
    {
      errorName: error instanceof Error ? error.name : typeof error,
      errorCode: safeErrorCode(error),
    },
    'email worker could not start or crashed',
  );
  process.exitCode = 1;
});
