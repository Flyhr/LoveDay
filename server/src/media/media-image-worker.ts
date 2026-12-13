import { Kysely, PostgresDialect } from 'kysely';
import { Pool } from 'pg';
import pino, { Logger } from 'pino';
import { ApiError } from '../common/api-error';
import { readDatabaseConfig } from '../config/env';
import type { Database } from '../database/schema';
import {
  executeImageCleanup,
  type ImageCleanupExecutionResult,
} from './media-image-cleanup';
import {
  executeMediaImageJob,
  type MediaImageExecutionResult,
} from './media-image-execution';
import { claimImageJob, type ImageJobClaim } from './media-image-queue';
import {
  failImageAttempt,
  recoverExpiredImageJobs,
  type MediaImageFailureResult,
  type MediaImageTerminalAlert,
} from './media-image-retry';

const POLL_INTERVAL_MS = 1_000;
const ERROR_SLEEP_MS = 5_000;
const RECOVERY_INTERVAL_MS = 30_000;
const TERMINAL_ERROR_CODE = 'MAX_ATTEMPTS_EXCEEDED';
const CLEANUP_FAILURE_CODE = 'QUARANTINE_CLEANUP_FAILED';

// 日志中的错误码与失败码只接受短标识符，避免异常文本、路径或对象键进入告警。
const SAFE_CODE = /^[A-Za-z][A-Za-z0-9_]{0,63}$/;

const logger = pino({
  level: process.env.LOG_LEVEL ?? 'info',
  base: { service: 'media-image-worker' },
});

export class MediaImageWorker {
  private stopping = false;
  private nextRecoveryAt = 0;

  constructor(
    private readonly database: Kysely<Database>,
    private readonly log: Logger,
  ) {}

  stop(): void {
    this.stopping = true;
  }

  async run(): Promise<void> {
    while (!this.stopping) {
      try {
        await this.recoverIfDue();
        if (this.stopping) {
          break;
        }
        const job = await claimImageJob(this.database);
        if (!job) {
          await sleep(POLL_INTERVAL_MS);
          continue;
        }
        await this.process(job);
      } catch (error) {
        this.log.error(
          {
            errorName: error instanceof Error ? error.name : typeof error,
            errorCode: safeErrorCode(error),
          },
          'media image worker iteration failed; retrying later',
        );
        await sleep(ERROR_SLEEP_MS);
      }
    }
  }

  private async recoverIfDue(): Promise<void> {
    const now = Date.now();
    if (now < this.nextRecoveryAt) {
      return;
    }
    this.nextRecoveryAt = now + RECOVERY_INTERVAL_MS;

    const result = await recoverExpiredImageJobs(this.database);
    if (result.requeued > 0) {
      this.log.warn(
        { requeued: result.requeued },
        'expired media image leases requeued',
      );
    }
    for (const alert of result.alerts) {
      this.logTerminalAlert(alert);
    }
  }

  private async process(job: ImageJobClaim): Promise<void> {
    if (job.kind === 'CLEANUP_QUARANTINE') {
      await this.processCleanup(job);
      return;
    }
    await this.processImage(job);
  }

  private async processImage(job: ImageJobClaim): Promise<void> {
    let result: MediaImageExecutionResult;
    try {
      result = await executeMediaImageJob(this.database, job);
    } catch (error) {
      this.logJobError(
        job,
        error,
        'media image job processing failed before a terminal update',
      );
      // 保持 RUNNING，由租约恢复重新排队；不能把未知异常当成业务失败写回。
      return;
    }

    if (result.outcome === 'SUCCEEDED') {
      this.log.info(
        { jobId: job.jobId, kind: job.kind, attempts: job.attempts },
        'media image job completed',
      );
      return;
    }
    if (result.outcome === 'LEASE_LOST') {
      this.log.warn(
        { jobId: job.jobId, kind: job.kind, attempts: job.attempts },
        'media image job lease lost',
      );
      return;
    }

    // 执行器只返回失败分类与固定码；统一在这里写回一次，永久失败与次数耗尽
    // 由 failImageAttempt 按任务类型处理。
    await this.recordFailure(
      job,
      result.failureCode,
      result.outcome === 'PERMANENT_FAILURE',
    );
  }

  private async processCleanup(job: ImageJobClaim): Promise<void> {
    let result: ImageCleanupExecutionResult;
    try {
      result = await executeImageCleanup(this.database, job);
    } catch (error) {
      if (isServiceUnavailable(error)) {
        await this.recordFailure(job, CLEANUP_FAILURE_CODE, false);
        return;
      }
      this.logJobError(
        job,
        error,
        'media image cleanup failed before a terminal update',
      );
      // 未知异常保持原样，不归类为可重试失败；租约恢复会重新领取。
      return;
    }

    if (result.outcome === 'CLEANED') {
      this.log.info(
        { jobId: job.jobId, kind: job.kind, attempts: job.attempts },
        'media image cleanup completed',
      );
      return;
    }
    if (result.outcome === 'STATE_CONFLICT') {
      this.log.warn(
        { jobId: job.jobId, kind: job.kind, attempts: job.attempts },
        'media image cleanup state conflict; leaving task to lease recovery',
      );
      return;
    }

    this.log.warn(
      { jobId: job.jobId, kind: job.kind, attempts: job.attempts },
      'media image cleanup lease lost',
    );
  }

  private async recordFailure(
    job: ImageJobClaim,
    failureCode: string,
    permanent: boolean,
  ): Promise<void> {
    let result: MediaImageFailureResult;
    try {
      result = await failImageAttempt(
        this.database,
        job,
        failureCode,
        permanent,
      );
    } catch (error) {
      this.logJobError(
        job,
        error,
        'media image job failure write-back failed; lease recovery will retry',
      );
      return;
    }

    if (result.outcome === 'TERMINAL_FAILED') {
      this.logTerminalAlert(result.alert);
      return;
    }
    if (result.outcome === 'RETRY_SCHEDULED') {
      this.log.warn(
        {
          jobId: job.jobId,
          kind: job.kind,
          attempts: job.attempts,
          errorCode: safeCode(failureCode),
        },
        'media image job retry scheduled',
      );
      return;
    }

    // 失租、被重新领取或媒体已进入其他终态时不覆盖新尝试，也不视为失败。
    this.log.warn(
      { jobId: job.jobId, kind: job.kind, attempts: job.attempts },
      'media image job failure write-back skipped',
    );
  }

  private logJobError(
    job: ImageJobClaim,
    error: unknown,
    message: string,
  ): void {
    this.log.error(
      {
        jobId: job.jobId,
        kind: job.kind,
        attempts: job.attempts,
        errorName: error instanceof Error ? error.name : typeof error,
        errorCode: safeErrorCode(error),
      },
      message,
    );
  }

  // 终态告警只记录任务与固定原因/安全码，不展开含 mediaId 的完整 alert，
  // 也不记录原始异常、路径、对象键或凭据。
  private logTerminalAlert(alert: MediaImageTerminalAlert): void {
    this.log.error(
      {
        jobId: alert.jobId,
        kind: alert.kind,
        attempts: alert.attempts,
        reason: alert.reason,
        errorCode: safeCode(alert.failureCode),
      },
      'media image job reached a terminal failure',
    );
  }
}

function isServiceUnavailable(error: unknown): boolean {
  return error instanceof ApiError && error.code === 'SERVICE_UNAVAILABLE';
}

function safeErrorCode(error: unknown): string | undefined {
  if (
    error !== null &&
    typeof error === 'object' &&
    'code' in error &&
    typeof (error as { code?: unknown }).code === 'string'
  ) {
    const code = (error as { code: string }).code;
    return SAFE_CODE.test(code) ? code : undefined;
  }
  return undefined;
}

function safeCode(value: string): string {
  return SAFE_CODE.test(value) ? value : TERMINAL_ERROR_CODE;
}

function sleep(milliseconds: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}

async function main(): Promise<void> {
  const databaseConfig = readDatabaseConfig();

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
        errorCode: safeErrorCode(error),
      },
      'worker PostgreSQL idle client error; pg-pool will discard it',
    );
  });
  const database = new Kysely<Database>({
    dialect: new PostgresDialect({ pool }),
  });
  const worker = new MediaImageWorker(database, logger);

  const stop = (): void => worker.stop();
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);

  try {
    logger.info('media image worker started');
    await worker.run();
    logger.info('media image worker stopped');
  } finally {
    await database.destroy();
  }
}

if (require.main === module) {
  void main().catch((error: unknown) => {
    logger.error(
      {
        errorName: error instanceof Error ? error.name : typeof error,
        errorCode: safeErrorCode(error),
      },
      'media image worker could not start or crashed',
    );
    process.exitCode = 1;
  });
}
