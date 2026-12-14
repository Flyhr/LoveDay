import { Kysely, PostgresDialect } from 'kysely';
import { Pool } from 'pg';
import pino, { Logger } from 'pino';
import { readDatabaseConfig } from '../config/env';
import type { Database } from '../database/schema';
import {
  claimMediaDeleteJob,
  recoverExpiredMediaDeleteJobs,
  type MediaDeleteAlert,
  type MediaDeleteClaim,
} from './media-delete-queue';
import {
  executeMediaDeleteJob,
  type MediaDeleteExecutionResult,
} from './media-delete-execution';
import {
  expireReservedMedia,
  expireUnboundReadyImages,
} from './media-expiration';

const POLL_INTERVAL_MS = 1_000;
const ERROR_SLEEP_MS = 5_000;
const RECOVERY_INTERVAL_MS = 30_000;
const TERMINAL_ERROR_CODE = 'MAX_ATTEMPTS_EXCEEDED';

const logger = pino({
  level: process.env.LOG_LEVEL ?? 'info',
  base: { service: 'media-delete-worker' },
});

export class MediaDeleteWorker {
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
        const job = await claimMediaDeleteJob(this.database);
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
          'media delete worker iteration failed; retrying later',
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

    const result = await recoverExpiredMediaDeleteJobs(this.database);
    if (result.requeued > 0) {
      this.log.warn(
        { requeued: result.requeued },
        'expired media delete leases requeued',
      );
    }
    for (const alert of result.alerts) {
      this.logTerminalAlert(alert);
    }

    const expiration = await expireReservedMedia(this.database);
    if (expiration.expired > 0) {
      this.log.info(
        { expired: expiration.expired },
        'expired media reservations moved to deleting',
      );
    }

    const imageExpiration = await expireUnboundReadyImages(this.database);
    if (imageExpiration.expired > 0) {
      this.log.info(
        { expired: imageExpiration.expired },
        'expired unbound ready images moved to deleting',
      );
    }
  }

  private async process(job: MediaDeleteClaim): Promise<void> {
    let result: MediaDeleteExecutionResult;
    try {
      result = await executeMediaDeleteJob(this.database, job);
    } catch (error) {
      this.log.error(
        {
          jobId: job.jobId,
          attempts: job.attempts,
          errorName: error instanceof Error ? error.name : typeof error,
          errorCode: safeErrorCode(error),
        },
        'media delete job processing failed before a terminal update',
      );
      // Leave the job RUNNING; lease recovery returns it to PENDING.
      return;
    }

    if (result.outcome === 'DELETED') {
      this.log.info(
        { jobId: job.jobId, attempts: job.attempts },
        'media delete job completed',
      );
      return;
    }
    if (result.outcome === 'RETRY_SCHEDULED') {
      this.log.warn(
        { jobId: job.jobId, attempts: job.attempts },
        'media delete job retry scheduled',
      );
      return;
    }
    if (result.outcome === 'EXHAUSTED') {
      this.logTerminalAlert(result.alert);
      return;
    }

    this.log.warn(
      { jobId: job.jobId, attempts: job.attempts },
      'media delete job lease lost',
    );
  }

  private logTerminalAlert(alert: MediaDeleteAlert): void {
    this.log.error(
      {
        jobId: alert.jobId,
        attempts: alert.attempts,
        reason: alert.reason,
        errorCode: TERMINAL_ERROR_CODE,
      },
      'media delete job reached a terminal failure',
    );
  }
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
  const worker = new MediaDeleteWorker(database, logger);

  const stop = (): void => worker.stop();
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);

  try {
    logger.info('media delete worker started');
    await worker.run();
    logger.info('media delete worker stopped');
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
      'media delete worker could not start or crashed',
    );
    process.exitCode = 1;
  });
}
