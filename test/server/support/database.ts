import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Client } from 'pg';
import type { IntegrationEnvironment } from './integration-env';

const SERVER_ROOT = fileURLToPath(new URL('../../../server/', import.meta.url));

export function createPostgresClient(
  environment: IntegrationEnvironment,
): Client {
  return new Client({
    host: environment.postgresHost,
    port: environment.postgresPort,
    database: environment.postgresDatabase,
    user: environment.postgresUser,
    password: environment.postgresPassword,
    connectionTimeoutMillis: 5_000,
  });
}

export function databaseUrl(environment: IntegrationEnvironment): string {
  const url = new URL('postgres://localhost');
  url.username = environment.postgresUser;
  url.password = environment.postgresPassword;
  url.hostname = environment.postgresHost;
  url.port = String(environment.postgresPort);
  url.pathname = `/${environment.postgresDatabase}`;
  return url.toString();
}

export async function resetTestDatabase(
  environment: IntegrationEnvironment,
): Promise<void> {
  const client = createPostgresClient(environment);
  await client.connect();
  try {
    await client.query('DROP SCHEMA IF EXISTS public CASCADE');
    await client.query('CREATE SCHEMA public');
    await client.query(
      readFileSync(join(SERVER_ROOT, '..', 'schema.sql'), 'utf8'),
    );
  } finally {
    await client.end();
  }

  runMigrations(environment);
}

export async function truncateAllTables(
  environment: IntegrationEnvironment,
): Promise<void> {
  const client = createPostgresClient(environment);
  await client.connect();
  try {
    const result = await client.query<{ tablename: string }>(
      `SELECT tablename
       FROM pg_tables
       WHERE schemaname = 'public' AND tablename <> 'pgmigrations'
       ORDER BY tablename`,
    );
    if (result.rows.length === 0) {
      return;
    }
    const names = result.rows
      .map((row) => `"${row.tablename.replaceAll('"', '""')}"`)
      .join(', ');
    await client.query(`TRUNCATE TABLE ${names} CASCADE`);
  } finally {
    await client.end();
  }
}

function runMigrations(environment: IntegrationEnvironment): void {
  const packageJsonPath = join(
    SERVER_ROOT,
    'node_modules',
    'node-pg-migrate',
    'package.json',
  );
  const packageJson = JSON.parse(readFileSync(packageJsonPath, 'utf8')) as {
    bin?: Record<string, string>;
  };
  const bin = packageJson.bin?.['node-pg-migrate'];
  if (!bin) {
    throw new Error('node-pg-migrate binary is not available');
  }

  const password = environment.postgresPassword;
  const result = spawnSync(
    process.execPath,
    [join(SERVER_ROOT, 'node_modules', 'node-pg-migrate', bin), 'up'],
    {
      cwd: SERVER_ROOT,
      env: { ...process.env, DATABASE_URL: databaseUrl(environment) },
      encoding: 'utf8',
      timeout: 60_000,
    },
  );
  if (result.status !== 0) {
    const details = `${result.stderr ?? ''}${result.stdout ?? ''}`
      .replaceAll(password, '***')
      .slice(0, 2_000);
    throw new Error(
      `node-pg-migrate failed with exit ${String(result.status)}: ${details}`,
    );
  }
}
