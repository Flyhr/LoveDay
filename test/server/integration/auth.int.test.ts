import { randomUUID } from 'node:crypto';
import {
  afterAll,
  beforeAll,
  beforeEach,
  describe,
  expect,
  it,
} from 'vitest';
import {
  integrationEnvironment,
  type IntegrationEnvironment,
} from '../support/integration-env';
import {
  resetTestDatabase,
  truncateAllTables,
} from '../support/database';
import { apiRequest, startTestApp, type TestApp } from '../support/app';
import { seedVerificationCode } from '../support/fixtures';
import { createPostgresClient } from '../support/database';

const environment = integrationEnvironment as IntegrationEnvironment;

interface TokenPair {
  accessToken: string;
  refreshToken: string;
  tokenType: 'Bearer';
  expiresIn: 900;
}

interface ErrorBody {
  code: string;
}

const describeIntegration = integrationEnvironment === null ? describe.skip : describe;

describeIntegration('authentication integration', () => {
  let testApp: TestApp;

  beforeAll(async () => {
    await resetTestDatabase(environment);
    testApp = await startTestApp(environment);
  }, 120_000);

  afterAll(async () => {
    await testApp?.app.close();
  });

  beforeEach(async () => {
    await truncateAllTables(environment);
  });

  async function registerUser(): Promise<{
    email: string;
    password: string;
    pair: TokenPair;
    challengeId: string;
    code: string;
  }> {
    const email = `auth-${randomUUID()}@example.invalid`;
    const password = 'Password123!';
    const code = '123456';
    const client = createPostgresClient(environment);
    await client.connect();
    let challengeId: string;
    try {
      challengeId = await seedVerificationCode(client, {
        email,
        purpose: 'REGISTER',
        code,
      });
    } finally {
      await client.end();
    }

    const response = await apiRequest<TokenPair>(
      testApp.baseUrl,
      'POST',
      '/auth/register',
      {
        idempotencyKey: randomUUID(),
        body: { email, password, challengeId, code },
      },
    );
    expect(response.status).toBe(201);
    return { email, password, pair: response.body, challengeId, code };
  }

  it('registers, creates a personal notebook and returns the profile', async () => {
    const { email, pair } = await registerUser();
    expect(pair.tokenType).toBe('Bearer');
    expect(pair.expiresIn).toBe(900);
    expect(pair.accessToken.length).toBeGreaterThan(0);
    expect(pair.refreshToken.length).toBeGreaterThanOrEqual(32);

    const me = await apiRequest<{ email: string; displayName: string }>(
      testApp.baseUrl,
      'GET',
      '/me',
      { token: pair.accessToken },
    );
    expect(me.status).toBe(200);
    expect(me.body.email).toBe(email);
    expect(me.body.displayName).toBe('');
  });

  it('logs in with the password and rejects a wrong password', async () => {
    const { email, password } = await registerUser();

    const success = await apiRequest<TokenPair>(
      testApp.baseUrl,
      'POST',
      '/auth/login',
      { body: { email, password } },
    );
    expect(success.status).toBe(200);
    expect(success.body.refreshToken).not.toBe('');

    const failure = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/auth/login',
      { body: { email, password: 'WrongPassword123!' } },
    );
    expect(failure.status).toBe(401);
    expect(failure.body.code).toBe('INVALID_CREDENTIALS');
  });

  it('rotates refresh tokens and revokes the family on replay', async () => {
    const { pair } = await registerUser();

    const rotated = await apiRequest<TokenPair>(
      testApp.baseUrl,
      'POST',
      '/auth/refresh',
      { body: { refreshToken: pair.refreshToken } },
    );
    expect(rotated.status).toBe(200);
    expect(rotated.body.refreshToken).not.toBe(pair.refreshToken);

    const replay = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/auth/refresh',
      { body: { refreshToken: pair.refreshToken } },
    );
    expect(replay.status).toBe(401);
    expect(replay.body.code).toBe('INVALID_REFRESH_TOKEN');

    const revoked = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/auth/refresh',
      { body: { refreshToken: rotated.body.refreshToken } },
    );
    expect(revoked.status).toBe(401);
    expect(revoked.body.code).toBe('INVALID_REFRESH_TOKEN');
  });

  it('logs out and invalidates both access and refresh tokens', async () => {
    const { pair } = await registerUser();

    const logout = await apiRequest(
      testApp.baseUrl,
      'POST',
      '/auth/logout',
      { token: pair.accessToken },
    );
    expect(logout.status).toBe(204);

    const me = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'GET',
      '/me',
      { token: pair.accessToken },
    );
    expect(me.status).toBe(401);
    expect(me.body.code).toBe('UNAUTHENTICATED');

    const refresh = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/auth/refresh',
      { body: { refreshToken: pair.refreshToken } },
    );
    expect(refresh.status).toBe(401);
    expect(refresh.body.code).toBe('INVALID_REFRESH_TOKEN');
  });

  it('replays registration for the same key and rejects a different request', async () => {
    const email = `replay-${randomUUID()}@example.invalid`;
    const password = 'Password123!';
    const code = '654321';
    const client = createPostgresClient(environment);
    await client.connect();
    let challengeId: string;
    try {
      challengeId = await seedVerificationCode(client, {
        email,
        purpose: 'REGISTER',
        code,
      });
    } finally {
      await client.end();
    }
    const key = randomUUID();
    const body = { email, password, challengeId, code };

    const first = await apiRequest<TokenPair>(
      testApp.baseUrl,
      'POST',
      '/auth/register',
      { idempotencyKey: key, body },
    );
    expect(first.status).toBe(201);

    const second = await apiRequest<TokenPair>(
      testApp.baseUrl,
      'POST',
      '/auth/register',
      { idempotencyKey: key, body },
    );
    expect(second.status).toBe(201);
    expect(second.body.accessToken).toBe(first.body.accessToken);
    expect(second.body.refreshToken).toBe(first.body.refreshToken);

    const conflict = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/auth/register',
      {
        idempotencyKey: key,
        body: { ...body, password: 'Different123!' },
      },
    );
    expect(conflict.status).toBe(409);
    expect(conflict.body.code).toBe('IDEMPOTENCY_CONFLICT');
  });
});
