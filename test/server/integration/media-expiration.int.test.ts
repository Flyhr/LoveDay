import { randomUUID } from 'node:crypto';
import { Client } from 'pg';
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
  createPostgresClient,
  resetTestDatabase,
  truncateAllTables,
} from '../support/database';
import { startTestApp, type TestApp } from '../support/app';
import { seedUserWithSession } from '../support/fixtures';
import { DatabaseService } from '../../../server/src/database/database.service';
import {
  expireReservedMedia,
  expireUnboundReadyImages,
} from '../../../server/src/media/media-expiration';

const environment = integrationEnvironment as IntegrationEnvironment;

const describeIntegration =
  integrationEnvironment === null ? describe.skip : describe;

describeIntegration('media expiration integration', () => {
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

  async function withClient<T>(operation: (client: Client) => Promise<T>): Promise<T> {
    const client = createPostgresClient(environment);
    await client.connect();
    try {
      return await operation(client);
    } finally {
      await client.end();
    }
  }

  interface InsertMediaOptions {
    notebookId: string;
    status: 'RESERVED' | 'READY';
    age: string;
    firstReadyAge?: string;
    firstBoundAge?: string;
  }

  async function insertMedia(
    client: Client,
    options: InsertMediaOptions,
  ): Promise<string> {
    const id = randomUUID();
    await client.query(
      `INSERT INTO media
         (id, notebook_id, uploader_user_id, kind, mime_type, size_bytes,
          display_name, object_key, checksum_sha256, width, height, duration_ms,
          thumbnail_key, thumb_status, thumb_failure_code, status,
          failure_code, version, created_at, updated_at,
          first_ready_at, first_bound_at)
       VALUES
         ($1, $2, NULL, 'IMAGE', 'image/png', 1, NULL, $3, $4, NULL, NULL, NULL,
          NULL, 'PENDING', NULL, $5, NULL, 1,
          clock_timestamp() - $6::interval,
          clock_timestamp() - $6::interval,
          CASE WHEN $7::text IS NULL THEN NULL ELSE clock_timestamp() - $7::interval END,
          CASE WHEN $8::text IS NULL THEN NULL ELSE clock_timestamp() - $8::interval END)`,
      [
        id,
        options.notebookId,
        `test/${id}`,
        Buffer.alloc(32),
        options.status,
        options.age,
        options.firstReadyAge ?? null,
        options.firstBoundAge ?? null,
      ],
    );
    return id;
  }

  async function mediaState(
    client: Client,
    id: string,
  ): Promise<{ status: string; version: number }> {
    const result = await client.query<{ status: string; version: number }>(
      'SELECT status, version FROM media WHERE id = $1',
      [id],
    );
    return result.rows[0]!;
  }

  it('expires only RESERVED media older than 24 hours', async () => {
    const user = await seedUserWithSession(testApp.app);
    await withClient(async (client) => {
      const expired = await insertMedia(client, {
        notebookId: user.notebookId,
        status: 'RESERVED',
        age: '24 hours 1 second',
      });
      const fresh = await insertMedia(client, {
        notebookId: user.notebookId,
        status: 'RESERVED',
        age: '23 hours 59 minutes',
      });

      const database = testApp.app.get(DatabaseService).db;
      await expect(expireReservedMedia(database)).resolves.toEqual({
        expired: 1,
      });

      expect(await mediaState(client, expired)).toEqual({
        status: 'DELETING',
        version: 2,
      });
      expect(await mediaState(client, fresh)).toEqual({
        status: 'RESERVED',
        version: 1,
      });

      const jobs = await client.query<{ kind: string; status: string }>(
        'SELECT kind, status FROM jobs WHERE media_id = $1',
        [expired],
      );
      expect(jobs.rows).toEqual([{ kind: 'DELETE_MEDIA', status: 'PENDING' }]);
    });
  });

  it('does not expire RESERVED media referenced by a recycled media row', async () => {
    const user = await seedUserWithSession(testApp.app);
    await withClient(async (client) => {
      const mediaId = await insertMedia(client, {
        notebookId: user.notebookId,
        status: 'RESERVED',
        age: '25 hours',
      });
      await client.query(
        `INSERT INTO media_recycle_bin
           (id, notebook_id, media_id, original_entry_id, removed_at)
         VALUES ($1, $2, $3, $4, now())`,
        [randomUUID(), user.notebookId, mediaId, randomUUID()],
      );

      const database = testApp.app.get(DatabaseService).db;
      await expect(expireReservedMedia(database)).resolves.toEqual({
        expired: 0,
      });
      expect((await mediaState(client, mediaId)).status).toBe('RESERVED');
    });
  });

  it('does not expire media referenced by a tombstoned entry', async () => {
    const user = await seedUserWithSession(testApp.app);
    await withClient(async (client) => {
      const mediaId = await insertMedia(client, {
        notebookId: user.notebookId,
        status: 'RESERVED',
        age: '25 hours',
      });
      const entryId = randomUUID();
      await client.query(
        `INSERT INTO entries
           (id, notebook_id, author_user_id, record_date, title, body, version,
            created_at, updated_at, deleted_at, purge_after)
         VALUES ($1, $2, $3, '2026-12-14', 't', 'b', 1,
                 now(), now(), now(), now() + interval '30 days')`,
        [entryId, user.notebookId, user.userId],
      );
      await client.query(
        `INSERT INTO entry_media (notebook_id, entry_id, media_id, position)
         VALUES ($1, $2, $3, 0)`,
        [user.notebookId, entryId, mediaId],
      );

      const database = testApp.app.get(DatabaseService).db;
      await expect(expireReservedMedia(database)).resolves.toEqual({
        expired: 0,
      });
      expect((await mediaState(client, mediaId)).status).toBe('RESERVED');
    });
  });

  it('expires only unbound READY images older than 168 hours', async () => {
    const user = await seedUserWithSession(testApp.app);
    await withClient(async (client) => {
      const expired = await insertMedia(client, {
        notebookId: user.notebookId,
        status: 'READY',
        age: '200 hours',
        firstReadyAge: '168 hours 1 second',
      });
      const fresh = await insertMedia(client, {
        notebookId: user.notebookId,
        status: 'READY',
        age: '200 hours',
        firstReadyAge: '167 hours 59 minutes',
      });

      const database = testApp.app.get(DatabaseService).db;
      await expect(expireUnboundReadyImages(database)).resolves.toEqual({
        expired: 1,
      });
      expect((await mediaState(client, expired)).status).toBe('DELETING');
      expect((await mediaState(client, fresh)).status).toBe('READY');
    });
  });

  it('does not expire bound READY images or recycled READY images', async () => {
    const user = await seedUserWithSession(testApp.app);
    await withClient(async (client) => {
      const bound = await insertMedia(client, {
        notebookId: user.notebookId,
        status: 'READY',
        age: '200 hours',
        firstReadyAge: '169 hours',
        firstBoundAge: '168 hours 30 minutes',
      });
      const recycled = await insertMedia(client, {
        notebookId: user.notebookId,
        status: 'READY',
        age: '200 hours',
        firstReadyAge: '169 hours',
      });
      await client.query(
        `INSERT INTO media_recycle_bin
           (id, notebook_id, media_id, original_entry_id, removed_at)
         VALUES ($1, $2, $3, $4, now())`,
        [randomUUID(), user.notebookId, recycled, randomUUID()],
      );

      const database = testApp.app.get(DatabaseService).db;
      await expect(expireUnboundReadyImages(database)).resolves.toEqual({
        expired: 0,
      });
      expect((await mediaState(client, bound)).status).toBe('READY');
      expect((await mediaState(client, recycled)).status).toBe('READY');
    });
  });
});
