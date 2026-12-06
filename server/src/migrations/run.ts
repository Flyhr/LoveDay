import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { ConfigurationError } from '../common/configuration-error';
import { readDatabaseConfig } from '../config/env';

function main(): void {
  let databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl) {
    try {
      const config = readDatabaseConfig();
      const url = new URL('postgres://localhost');
      url.username = config.user;
      url.password = config.password;
      url.hostname = config.host;
      url.port = String(config.port);
      url.pathname = `/${config.database}`;
      databaseUrl = url.toString();
    } catch (error) {
      if (error instanceof ConfigurationError) {
        process.stderr.write(`migration configuration error: ${error.message}\n`);
        process.exitCode = 1;
        return;
      }
      throw error;
    }
  }

  const packageJsonPath = require.resolve('node-pg-migrate/package.json');
  const packageJson = require(packageJsonPath) as {
    bin?: Record<string, string>;
  };
  const bin = packageJson.bin?.['node-pg-migrate'];
  if (!bin) {
    process.stderr.write('node-pg-migrate binary is not available\n');
    process.exitCode = 1;
    return;
  }

  const result = spawnSync(
    process.execPath,
    [join(dirname(packageJsonPath), bin), ...process.argv.slice(2)],
    {
      stdio: 'inherit',
      env: { ...process.env, DATABASE_URL: databaseUrl },
    },
  );
  process.exitCode = result.status ?? 1;
}

main();
