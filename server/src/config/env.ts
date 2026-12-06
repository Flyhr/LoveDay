import { ConfigurationError } from '../common/configuration-error';

export interface DatabaseConfig {
  host: string;
  port: number;
  database: string;
  user: string;
  password: string;
}

export interface RedisConfig {
  host: string;
  port: number;
  password: string;
}

export interface SmtpConfig {
  host: string;
  port: number;
  from: string;
}

export function readPort(
  value: string | undefined,
  fallback: number,
): number | null {
  if (value === undefined || value === '') {
    return fallback;
  }

  const port = Number(value);
  return Number.isInteger(port) && port >= 1 && port <= 65_535 ? port : null;
}

export function readDatabaseConfig(): DatabaseConfig {
  const database = process.env.POSTGRES_DB;
  const user = process.env.POSTGRES_USER;
  const password = process.env.POSTGRES_PASSWORD;
  const port = readPort(process.env.POSTGRES_PORT, 5432);
  if (!database || !user || !password) {
    throw new ConfigurationError('POSTGRES_DB, POSTGRES_USER or POSTGRES_PASSWORD is not configured');
  }
  if (port === null) {
    throw new ConfigurationError('POSTGRES_PORT is invalid');
  }

  return {
    host: process.env.POSTGRES_HOST || '127.0.0.1',
    port,
    database,
    user,
    password,
  };
}

export function readRedisConfig(): RedisConfig {
  const password = process.env.REDIS_PASSWORD;
  const port = readPort(process.env.REDIS_PORT, 6379);
  if (!password) {
    throw new ConfigurationError('REDIS_PASSWORD is not configured');
  }
  if (port === null) {
    throw new ConfigurationError('REDIS_PORT is invalid');
  }

  return {
    host: process.env.REDIS_HOST || '127.0.0.1',
    port,
    password,
  };
}

export function readSmtpConfig(): SmtpConfig {
  const port = readPort(
    process.env.SMTP_PORT || process.env.MAILHOG_SMTP_PORT,
    1025,
  );
  if (port === null) {
    throw new ConfigurationError('SMTP_PORT or MAILHOG_SMTP_PORT is invalid');
  }

  const from = process.env.MAIL_FROM;
  if (!from) {
    throw new ConfigurationError('MAIL_FROM is not configured');
  }

  return {
    host: process.env.SMTP_HOST || '127.0.0.1',
    port,
    from,
  };
}
