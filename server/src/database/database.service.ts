import { Injectable, OnModuleDestroy } from '@nestjs/common';
import { Kysely, PostgresDialect } from 'kysely';
import { PinoLogger } from 'nestjs-pino';
import { Pool } from 'pg';
import { ApiError, serviceUnavailable } from '../common/api-error';
import { ConfigurationError } from '../common/configuration-error';
import { readDatabaseConfig } from '../config/env';
import { Database } from './schema';

@Injectable()
export class DatabaseService implements OnModuleDestroy {
  private pool: Pool | null = null;
  private database: Kysely<Database> | null = null;

  constructor(private readonly logger: PinoLogger) {
    this.logger.setContext(DatabaseService.name);
  }

  get db(): Kysely<Database> {
    if (this.database) {
      return this.database;
    }

    try {
      const config = readDatabaseConfig();
      this.pool = new Pool({
        host: config.host,
        port: config.port,
        database: config.database,
        user: config.user,
        password: config.password,
        max: 5,
        connectionTimeoutMillis: 3_000,
        query_timeout: 5_000,
        idleTimeoutMillis: 10_000,
      });
      this.pool.on('error', (error: Error & { code?: string }) => {
        this.logger.warn(
          {
            dependency: 'database',
            errorName: error.name,
            errorCode: error.code,
          },
          'PostgreSQL idle client error; pg-pool will discard it and the next query will reconnect',
        );
      });
      this.database = new Kysely<Database>({
        dialect: new PostgresDialect({ pool: this.pool }),
      });
      return this.database;
    } catch (error) {
      if (error instanceof ConfigurationError) {
        throw serviceUnavailable();
      }
      if (error instanceof ApiError) {
        throw error;
      }
      throw serviceUnavailable();
    }
  }

  async onModuleDestroy(): Promise<void> {
    const database = this.database;
    this.database = null;
    this.pool = null;
    await database?.destroy();
  }
}
