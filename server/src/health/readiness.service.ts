import { Injectable, OnModuleDestroy } from '@nestjs/common';
import { createClient } from '@redis/client';
import { AwsClient } from 'aws4fetch';
import { PinoLogger } from 'nestjs-pino';
import { Pool } from 'pg';

const CHECK_TIMEOUT_MS = 2_000;

export type UnavailableDependency = 'database' | 'redis' | 'objectStorage';

@Injectable()
export class ReadinessService implements OnModuleDestroy {
  private databasePool: Pool | null = null;

  constructor(private readonly logger: PinoLogger) {
    this.logger.setContext(ReadinessService.name);
  }

  async check(): Promise<UnavailableDependency[]> {
    const results = await Promise.all([
      this.checkDatabase(),
      this.checkRedis(),
      this.checkObjectStorage(),
    ]);

    return results.filter(
      (dependency): dependency is UnavailableDependency => dependency !== null,
    );
  }

  async onModuleDestroy(): Promise<void> {
    await this.databasePool?.end();
  }

  private async checkDatabase(): Promise<UnavailableDependency | null> {
    const pool = this.getDatabasePool();
    if (!pool) {
      return 'database';
    }

    try {
      await pool.query('SELECT 1');
      return null;
    } catch {
      return 'database';
    }
  }

  private getDatabasePool(): Pool | null {
    if (this.databasePool) {
      return this.databasePool;
    }

    const database = process.env.POSTGRES_DB;
    const user = process.env.POSTGRES_USER;
    const password = process.env.POSTGRES_PASSWORD;
    const port = readPort(process.env.POSTGRES_PORT, 5432);
    if (!database || !user || !password || port === null) {
      return null;
    }

    this.databasePool = new Pool({
      host: process.env.POSTGRES_HOST ?? '127.0.0.1',
      port,
      database,
      user,
      password,
      max: 2,
      connectionTimeoutMillis: CHECK_TIMEOUT_MS,
      query_timeout: CHECK_TIMEOUT_MS,
      idleTimeoutMillis: 10_000,
    });
    this.databasePool.on('error', (error: Error & { code?: string }) => {
      this.logger.warn(
        {
          dependency: 'database',
          errorName: error.name,
          errorCode: error.code,
        },
        'PostgreSQL idle client error; pg-pool will discard it and the next readiness check will reconnect',
      );
    });

    return this.databasePool;
  }

  private async checkRedis(): Promise<UnavailableDependency | null> {
    const port = readPort(process.env.REDIS_PORT, 6379);
    const password = process.env.REDIS_PASSWORD;
    if (port === null || !password) {
      return 'redis';
    }

    const client = createClient({
      socket: {
        host: process.env.REDIS_HOST ?? '127.0.0.1',
        port,
        connectTimeout: CHECK_TIMEOUT_MS,
        reconnectStrategy: false,
      },
      password,
    });
    // connect()/ping() report the failure; this listener only prevents an unhandled error event.
    client.on('error', () => undefined);

    try {
      await client.connect();
      await withTimeout(client.ping(), CHECK_TIMEOUT_MS);
      return null;
    } catch {
      return 'redis';
    } finally {
      if (client.isOpen) {
        client.destroy();
      }
    }
  }

  private async checkObjectStorage(): Promise<UnavailableDependency | null> {
    const bucket = process.env.S3_BUCKET;
    const accessKeyId = process.env.S3_ACCESS_KEY;
    const secretAccessKey = process.env.S3_SECRET_KEY;
    if (!bucket || !accessKeyId || !secretAccessKey) {
      return 'objectStorage';
    }

    const endpoint = process.env.S3_ENDPOINT ?? `http://127.0.0.1:${process.env.S3_PORT ?? '8333'}`;
    const client = new AwsClient({
      accessKeyId,
      secretAccessKey,
      service: 's3',
      region: process.env.S3_REGION ?? 'us-east-1',
      retries: 0,
    });

    try {
      const response = await client.fetch(
        `${endpoint.replace(/\/+$/, '')}/${encodeURIComponent(bucket)}`,
        {
          method: 'HEAD',
          signal: AbortSignal.timeout(CHECK_TIMEOUT_MS),
        },
      );
      return response.ok ? null : 'objectStorage';
    } catch {
      return 'objectStorage';
    }
  }
}

function readPort(value: string | undefined, fallback: number): number | null {
  if (value === undefined || value === '') {
    return fallback;
  }

  const port = Number(value);
  return Number.isInteger(port) && port >= 1 && port <= 65_535 ? port : null;
}

async function withTimeout<T>(operation: Promise<T>, timeoutMs: number): Promise<T> {
  let timer: NodeJS.Timeout | undefined;
  try {
    return await Promise.race([
      operation,
      new Promise<never>((_resolve, reject) => {
        timer = setTimeout(() => reject(new Error('readiness check timed out')), timeoutMs);
      }),
    ]);
  } finally {
    if (timer) {
      clearTimeout(timer);
    }
  }
}
