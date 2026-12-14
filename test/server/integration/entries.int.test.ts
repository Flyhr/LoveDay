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
import { seedUserWithSession } from '../support/fixtures';

const environment = integrationEnvironment as IntegrationEnvironment;

interface Entry {
  id: string;
  notebookId: string;
  recordDate: string;
  title: string;
  body: string;
  version: number;
}

interface EntryPage {
  items: Entry[];
  nextCursor: string | null;
}

interface DeletedEntryPage {
  items: Array<Entry & { deletedAt: string; purgeAfter: string }>;
  nextCursor: string | null;
}

interface ErrorBody {
  code: string;
}

const describeIntegration =
  integrationEnvironment === null ? describe.skip : describe;

describeIntegration('entries integration', () => {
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

  function idempotencyKey(): string {
    return randomUUID();
  }

  async function createEntry(
    token: string,
    notebookId: string,
    body = '正文',
  ): Promise<Entry> {
    const response = await apiRequest<Entry>(
      testApp.baseUrl,
      'POST',
      '/entries',
      {
        token,
        idempotencyKey: idempotencyKey(),
        body: {
          notebookId,
          recordDate: '2026-12-14',
          title: '标题',
          body,
          mediaIds: [],
        },
      },
    );
    expect(response.status).toBe(201);
    return response.body;
  }

  it('creates, lists, updates, deletes and restores an entry', async () => {
    const user = await seedUserWithSession(testApp.app);
    const created = await createEntry(user.accessToken, user.notebookId);
    expect(created.version).toBe(1);
    expect(created.recordDate).toBe('2026-12-14');

    const list = await apiRequest<EntryPage>(
      testApp.baseUrl,
      'GET',
      `/entries?notebookId=${user.notebookId}`,
      { token: user.accessToken },
    );
    expect(list.status).toBe(200);
    expect(list.body.items).toHaveLength(1);
    expect(list.body.items[0]?.id).toBe(created.id);
    expect(list.body.nextCursor).toBeNull();

    const updated = await apiRequest<Entry>(
      testApp.baseUrl,
      'PUT',
      `/entries/${created.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: {
          recordDate: '2026-12-15',
          title: '新标题',
          body: '新正文',
          mediaIds: [],
          version: 1,
        },
      },
    );
    expect(updated.status).toBe(200);
    expect(updated.body.version).toBe(2);
    expect(updated.body.title).toBe('新标题');

    const deleted = await apiRequest(
      testApp.baseUrl,
      'DELETE',
      `/entries/${created.id}?version=2`,
      { token: user.accessToken, idempotencyKey: idempotencyKey() },
    );
    expect(deleted.status).toBe(204);

    const deletedPage = await apiRequest<DeletedEntryPage>(
      testApp.baseUrl,
      'GET',
      `/entries/deleted?notebookId=${user.notebookId}`,
      { token: user.accessToken },
    );
    expect(deletedPage.status).toBe(200);
    expect(deletedPage.body.items).toHaveLength(1);
    const tombstone = deletedPage.body.items[0]!;
    expect(tombstone.id).toBe(created.id);
    expect(new Date(tombstone.purgeAfter).getTime()).toBeGreaterThan(
      new Date(tombstone.deletedAt).getTime(),
    );

    const restored = await apiRequest<Entry>(
      testApp.baseUrl,
      'POST',
      `/entries/${created.id}/restore?version=3`,
      { token: user.accessToken, idempotencyKey: idempotencyKey() },
    );
    expect(restored.status).toBe(200);
    expect(restored.body.version).toBe(4);
    expect(restored.body.body).toBe('新正文');
  });

  it('rejects stale versions and restoring a live entry', async () => {
    const user = await seedUserWithSession(testApp.app);
    const created = await createEntry(user.accessToken, user.notebookId);

    await apiRequest(
      testApp.baseUrl,
      'PUT',
      `/entries/${created.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: {
          recordDate: '2026-12-14',
          title: '更新',
          body: '更新',
          mediaIds: [],
          version: 1,
        },
      },
    );

    const stale = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${created.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: {
          recordDate: '2026-12-14',
          title: '过期',
          body: '过期',
          mediaIds: [],
          version: 1,
        },
      },
    );
    expect(stale.status).toBe(409);
    expect(stale.body.code).toBe('VERSION_CONFLICT');

    const liveRestore = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      `/entries/${created.id}/restore?version=2`,
      { token: user.accessToken, idempotencyKey: idempotencyKey() },
    );
    expect(liveRestore.status).toBe(409);
    expect(liveRestore.body.code).toBe('ENTRY_NOT_DELETED');

    const staleDelete = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'DELETE',
      `/entries/${created.id}?version=1`,
      { token: user.accessToken, idempotencyKey: idempotencyKey() },
    );
    expect(staleDelete.status).toBe(409);
    expect(staleDelete.body.code).toBe('VERSION_CONFLICT');
  });

  it('replays an idempotent create and rejects a changed request', async () => {
    const user = await seedUserWithSession(testApp.app);
    const key = idempotencyKey();
    const body = {
      notebookId: user.notebookId,
      recordDate: '2026-12-14',
      title: '幂等',
      body: '正文',
      mediaIds: [],
    };

    const first = await apiRequest<Entry>(
      testApp.baseUrl,
      'POST',
      '/entries',
      { token: user.accessToken, idempotencyKey: key, body },
    );
    expect(first.status).toBe(201);

    const replay = await apiRequest<Entry>(
      testApp.baseUrl,
      'POST',
      '/entries',
      { token: user.accessToken, idempotencyKey: key, body },
    );
    expect(replay.status).toBe(201);
    expect(replay.body.id).toBe(first.body.id);
    expect(replay.body.version).toBe(first.body.version);

    const conflict = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/entries',
      {
        token: user.accessToken,
        idempotencyKey: key,
        body: { ...body, body: '不同正文' },
      },
    );
    expect(conflict.status).toBe(409);
    expect(conflict.body.code).toBe('IDEMPOTENCY_CONFLICT');
  });

  it('hides another user\'s entry and notebook behind NOT_FOUND', async () => {
    const owner = await seedUserWithSession(testApp.app);
    const stranger = await seedUserWithSession(testApp.app);
    const created = await createEntry(owner.accessToken, owner.notebookId);

    const detail = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'GET',
      `/entries/${created.id}`,
      { token: stranger.accessToken },
    );
    expect(detail.status).toBe(404);
    expect(detail.body.code).toBe('NOT_FOUND');

    const list = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'GET',
      `/entries?notebookId=${owner.notebookId}`,
      { token: stranger.accessToken },
    );
    expect(list.status).toBe(404);
    expect(list.body.code).toBe('NOT_FOUND');
  });

  it('returns INVALID_CURSOR for a forged cursor', async () => {
    const user = await seedUserWithSession(testApp.app);
    const response = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'GET',
      `/entries?notebookId=${user.notebookId}&cursor=not-a-cursor`,
      { token: user.accessToken },
    );
    expect(response.status).toBe(400);
    expect(response.body.code).toBe('INVALID_CURSOR');
  });
});
