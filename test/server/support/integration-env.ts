import { randomBytes } from 'node:crypto';

export interface IntegrationEnvironment {
  postgresHost: string;
  postgresPort: number;
  postgresDatabase: string;
  postgresUser: string;
  postgresPassword: string;
  redisHost: string;
  redisPort: number;
  redisPassword: string;
  rateLimitKeyBase64: string;
}

const REQUIRED_VARIABLES = [
  'TEST_POSTGRES_HOST',
  'TEST_POSTGRES_PORT',
  'TEST_POSTGRES_DB',
  'TEST_POSTGRES_USER',
  'TEST_POSTGRES_PASSWORD',
  'TEST_REDIS_HOST',
  'TEST_REDIS_PORT',
  'TEST_REDIS_PASSWORD',
] as const;

export function readIntegrationEnvironment(): IntegrationEnvironment | null {
  if (REQUIRED_VARIABLES.some((name) => !process.env[name])) {
    return null;
  }

  const database = process.env.TEST_POSTGRES_DB as string;
  if (!database.endsWith('_test')) {
    throw new Error(
      'TEST_POSTGRES_DB must end with _test; refusing to reset a non-test database',
    );
  }

  const postgresPort = Number(process.env.TEST_POSTGRES_PORT);
  const redisPort = Number(process.env.TEST_REDIS_PORT);
  if (!isValidPort(postgresPort) || !isValidPort(redisPort)) {
    throw new Error('TEST_POSTGRES_PORT and TEST_REDIS_PORT must be valid ports');
  }

  return {
    postgresHost: process.env.TEST_POSTGRES_HOST as string,
    postgresPort,
    postgresDatabase: database,
    postgresUser: process.env.TEST_POSTGRES_USER as string,
    postgresPassword: process.env.TEST_POSTGRES_PASSWORD as string,
    redisHost: process.env.TEST_REDIS_HOST as string,
    redisPort,
    redisPassword: process.env.TEST_REDIS_PASSWORD as string,
    rateLimitKeyBase64: createRandomTestKey(),
  };
}

// Every Redis rate-limit key is an HMAC derived from this key. Generating a
// fresh key for each test process makes all keys unique across runs, so the
// integration suite never needs to FLUSHDB a Redis instance it may share.
export function createRandomTestKey(): string {
  return randomBytes(32).toString('base64');
}

export function applyIntegrationEnvironment(
  environment: IntegrationEnvironment,
): void {
  process.env.POSTGRES_HOST = environment.postgresHost;
  process.env.POSTGRES_PORT = String(environment.postgresPort);
  process.env.POSTGRES_DB = environment.postgresDatabase;
  process.env.POSTGRES_USER = environment.postgresUser;
  process.env.POSTGRES_PASSWORD = environment.postgresPassword;
  process.env.REDIS_HOST = environment.redisHost;
  process.env.REDIS_PORT = String(environment.redisPort);
  process.env.REDIS_PASSWORD = environment.redisPassword;

  process.env.ACCESS_TOKEN_KEY_BASE64 = testKey(1);
  process.env.REGISTRATION_REPLAY_KEY_BASE64 = testKey(2);
  process.env.VERIFICATION_CODE_HMAC_KEY_BASE64 = testKey(3);
  process.env.EMAIL_ENCRYPTION_KEY_BASE64 = testKey(4);
  process.env.RATE_LIMIT_HMAC_KEY_BASE64 = environment.rateLimitKeyBase64;

  process.env.MAIL_FROM = 'loveday-test@example.invalid';
  process.env.SMTP_HOST = '127.0.0.1';
  process.env.SMTP_PORT = '1025';
  process.env.S3_ENDPOINT = 'http://127.0.0.1:1';
  process.env.S3_PORT = '1';
  process.env.S3_REGION = 'us-east-1';
  process.env.S3_BUCKET = 'loveday-test';
  process.env.S3_ACCESS_KEY = 'test-access-key';
  process.env.S3_SECRET_KEY = 'test-secret-key';
  process.env.S3_DOWNLOAD_ACCESS_KEY = 'test-download-access';
  process.env.S3_DOWNLOAD_SECRET_KEY = 'test-download-secret';
  process.env.LOG_LEVEL = 'silent';
}

export const integrationEnvironment = readIntegrationEnvironment();
export const hasIntegrationEnvironment = integrationEnvironment !== null;

function testKey(seed: number): string {
  return Buffer.alloc(32, seed).toString('base64');
}

function isValidPort(value: number): boolean {
  return Number.isInteger(value) && value >= 1 && value <= 65_535;
}
