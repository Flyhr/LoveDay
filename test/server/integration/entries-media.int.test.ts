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
import { apiRequest, startTestApp, type TestApp } from '../support/app';
import { seedUserWithSession, type SeededUser } from '../support/fixtures';
import {
  imageObjectKey,
  imageThumbnailObjectKey,
} from '../../../server/src/media/media-download-signer';

const environment = integrationEnvironment as IntegrationEnvironment;
const describeIntegration =
  integrationEnvironment === null ? describe.skip : describe;

const LIMIT_BYTES = 10_737_418_240;
const MIB = 1_048_576;
const VIDEO_MAX_BYTES = 209_715_200;
const IMAGE_MAX_BYTES = 20_971_520;

interface MediaSummaryBody {
  id: string;
  kind: string;
  mimeType: string;
  sizeBytes: number;
  displayName: string | null;
  width: number | null;
  height: number | null;
  durationMs: number | null;
  thumbnailUrl: string | null;
  thumbStatus: string;
}

interface EntryBody {
  id: string;
  notebookId: string;
  recordDate: string;
  title: string;
  body: string;
  media: MediaSummaryBody[];
  version: number;
}

interface ErrorBody {
  code: string;
  message: string;
  requestId: string;
  details?: {
    entryVersion: number;
    limitBytes: number;
    usedBytes: number;
    remainingBytes: number;
    confirmationToken: string;
    confirmationExpiresAt: string;
    attachments: Array<{
      mediaId: string;
      kind: string;
      sizeBytes: number;
      displayName: string | null;
    }>;
  };
}

interface InsertMediaOptions {
  notebookId: string;
  uploaderUserId: string | null;
  kind?: 'IMAGE' | 'VIDEO' | 'AUDIO' | 'FILE';
  mimeType?: string;
  sizeBytes?: number;
  status?: 'RESERVED' | 'PROCESSING' | 'READY' | 'FAILED' | 'DELETING' | 'DELETED';
  createdAge?: string;
  firstReadyAge?: string | null;
  thumbnailReady?: boolean;
  displayName?: string;
}

describeIntegration('entries media binding integration', () => {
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

  async function withClient<T>(
    operation: (client: Client) => Promise<T>,
  ): Promise<T> {
    const client = createPostgresClient(environment);
    await client.connect();
    try {
      return await operation(client);
    } finally {
      await client.end();
    }
  }

  function idempotencyKey(): string {
    return randomUUID();
  }

  function entryBody(
    notebookId: string,
    mediaIds: string[],
    overrides: Record<string, unknown> = {},
  ): Record<string, unknown> {
    return {
      notebookId,
      recordDate: '2026-12-16',
      title: '标题',
      body: '正文',
      mediaIds,
      ...overrides,
    };
  }

  function updateBody(
    mediaIds: string[],
    version: number,
    overrides: Record<string, unknown> = {},
  ): Record<string, unknown> {
    return {
      recordDate: '2026-12-16',
      title: '标题',
      body: '正文',
      mediaIds,
      version,
      ...overrides,
    };
  }

  async function insertMedia(
    client: Client,
    options: InsertMediaOptions,
  ): Promise<string> {
    const id = randomUUID();
    const kind = options.kind ?? 'IMAGE';
    const mimeType =
      options.mimeType ??
      (kind === 'IMAGE'
        ? 'image/png'
        : kind === 'VIDEO'
          ? 'video/mp4'
          : kind === 'AUDIO'
            ? 'audio/mp4'
            : 'application/pdf');
    const sizeBytes = options.sizeBytes ?? 1024;
    const thumbnailReady = options.thumbnailReady === true;
    const thumbStatus =
      kind === 'FILE' ? 'NOT_APPLICABLE' : thumbnailReady ? 'READY' : 'PENDING';
    const objectKey = thumbnailReady
      ? imageObjectKey(options.notebookId, id)
      : `test/${id}`;
    const thumbnailKey = thumbnailReady
      ? imageThumbnailObjectKey(options.notebookId, id)
      : null;
    const displayName =
      kind === 'FILE' ? (options.displayName ?? 'file.pdf') : null;

    await client.query(
      `INSERT INTO media
         (id, notebook_id, uploader_user_id, kind, mime_type, size_bytes,
          display_name, object_key, checksum_sha256, width, height, duration_ms,
          thumbnail_key, thumb_status, thumb_failure_code, status, failure_code,
          version, created_at, updated_at, first_ready_at, first_bound_at)
       VALUES
         ($1, $2, $3, $4, $5, $6,
          $7, $8, $9, $10, $11, $12,
          $13, $14, NULL, $15, NULL,
          1,
          clock_timestamp() - $16::interval,
          clock_timestamp() - $16::interval,
          CASE WHEN $17::text IS NULL THEN NULL ELSE clock_timestamp() - $17::interval END,
          NULL)`,
      [
        id,
        options.notebookId,
        options.uploaderUserId,
        kind,
        mimeType,
        String(sizeBytes),
        displayName,
        objectKey,
        Buffer.alloc(32),
        kind === 'IMAGE' ? 1 : null,
        kind === 'IMAGE' ? 1 : null,
        kind === 'VIDEO' || kind === 'AUDIO' ? 1000 : null,
        thumbnailKey,
        thumbStatus,
        options.status ?? 'READY',
        options.createdAge ?? '1 hour',
        options.firstReadyAge ?? null,
      ],
    );
    return id;
  }

  async function insertRecycleRow(
    client: Client,
    options: {
      notebookId: string;
      mediaId: string;
      originalEntryId?: string;
      removedAge?: string;
    },
  ): Promise<string> {
    const id = randomUUID();
    await client.query(
      `INSERT INTO media_recycle_bin
         (id, notebook_id, media_id, original_entry_id, removed_at)
       VALUES ($1, $2, $3, $4, clock_timestamp() - $5::interval)`,
      [
        id,
        options.notebookId,
        options.mediaId,
        options.originalEntryId ?? randomUUID(),
        options.removedAge ?? '1 hour',
      ],
    );
    return id;
  }

  async function seedRecycleUsage(
    client: Client,
    user: SeededUser,
    targetBytes: number,
    removedAge = '1 hour',
  ): Promise<void> {
    let remaining = targetBytes;
    while (remaining > 0) {
      const chunk = Math.min(remaining, VIDEO_MAX_BYTES);
      const mediaId = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        kind: 'VIDEO',
        sizeBytes: chunk,
      });
      await insertRecycleRow(client, {
        notebookId: user.notebookId,
        mediaId,
        removedAge,
      });
      remaining -= chunk;
    }
  }

  async function createEntryWithMedia(
    token: string,
    notebookId: string,
    mediaIds: string[],
  ): Promise<EntryBody> {
    const response = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'POST',
      '/entries',
      {
        token,
        idempotencyKey: idempotencyKey(),
        body: entryBody(notebookId, mediaIds),
      },
    );
    expect(response.status).toBe(201);
    return response.body;
  }

  it('creates an entry with ordered READY media, returns summaries and replays idempotently', async () => {
    const user = await seedUserWithSession(testApp.app);
    const stranger = await seedUserWithSession(testApp.app);
    const { first, second } = await withClient(async (client) => {
      const first = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        thumbnailReady: true,
      });
      const second = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
      });
      return { first, second };
    });

    const key = idempotencyKey();
    const body = entryBody(user.notebookId, [second, first]);
    const created = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'POST',
      '/entries',
      { token: user.accessToken, idempotencyKey: key, body },
    );
    expect(created.status).toBe(201);
    expect(created.body.media.map((item) => item.id)).toEqual([second, first]);
    expect(created.body.media[0]?.mimeType).toBe('image/png');
    expect(created.body.media[0]?.sizeBytes).toBe(1024);
    expect(created.body.media[0]?.thumbnailUrl).toBeNull();
    expect(created.body.media[1]?.thumbnailUrl).toContain('/thumbnails/');

    const dbState = await withClient(async (client) => {
      const positions = await client.query<{ media_id: string; position: number }>(
        `SELECT media_id, position FROM entry_media
         WHERE entry_id = $1 ORDER BY position`,
        [created.body.id],
      );
      const bound = await client.query<{ id: string; first_bound_at: string | null }>(
        `SELECT id, first_bound_at FROM media WHERE id = ANY($1::uuid[])`,
        [[first, second]],
      );
      const snapshot = await client.query<{ snapshot_has_signature: boolean; thumbnail_url: string | null }>(
        `SELECT response_body::text LIKE '%X-Amz-Signature%' AS snapshot_has_signature,
                response_body -> 'media' -> 0 ->> 'thumbnailUrl' AS thumbnail_url
         FROM idempotency_keys WHERE user_id = $1 AND key = $2`,
        [user.userId, key],
      );
      return { positions: positions.rows, bound: bound.rows, snapshot: snapshot.rows[0] };
    });
    expect(dbState.positions).toEqual([
      { media_id: second, position: 0 },
      { media_id: first, position: 1 },
    ]);
    expect(dbState.bound.every((row) => row.first_bound_at !== null)).toBe(true);
    expect(dbState.snapshot?.snapshot_has_signature).toBe(false);
    expect(dbState.snapshot?.thumbnail_url).toBeNull();

    const replay = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'POST',
      '/entries',
      { token: user.accessToken, idempotencyKey: key, body },
    );
    expect(replay.status).toBe(201);
    expect(replay.body.id).toBe(created.body.id);
    expect(replay.body.version).toBe(1);
    expect(replay.body.media.map((item) => item.id)).toEqual([second, first]);

    const conflict = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/entries',
      {
        token: user.accessToken,
        idempotencyKey: key,
        body: { ...body, title: '不同标题' },
      },
    );
    expect(conflict.status).toBe(409);
    expect(conflict.body.code).toBe('IDEMPOTENCY_CONFLICT');

    const detail = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'GET',
      `/entries/${created.body.id}`,
      { token: user.accessToken },
    );
    expect(detail.status).toBe(200);
    expect(detail.body.media.map((item) => item.id)).toEqual([second, first]);
    expect(detail.body.media[1]?.thumbnailUrl).toContain('/thumbnails/');

    const list = await apiRequest<{ items: EntryBody[] }>(
      testApp.baseUrl,
      'GET',
      `/entries?notebookId=${user.notebookId}`,
      { token: user.accessToken },
    );
    expect(list.status).toBe(200);
    expect(list.body.items[0]?.media.map((item) => item.id)).toEqual([
      second,
      first,
    ]);

    const strangerDetail = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'GET',
      `/entries/${created.body.id}`,
      { token: stranger.accessToken },
    );
    expect(strangerDetail.status).toBe(404);

    const deleted = await apiRequest(
      testApp.baseUrl,
      'DELETE',
      `/entries/${created.body.id}?version=1`,
      { token: user.accessToken, idempotencyKey: idempotencyKey() },
    );
    expect(deleted.status).toBe(204);
    const deletedList = await apiRequest<{ items: EntryBody[] }>(
      testApp.baseUrl,
      'GET',
      `/entries/deleted?notebookId=${user.notebookId}`,
      { token: user.accessToken },
    );
    expect(deletedList.status).toBe(200);
    expect(deletedList.body.items[0]?.media.map((item) => item.id)).toEqual([
      second,
      first,
    ]);
    const restored = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'POST',
      `/entries/${created.body.id}/restore?version=2`,
      { token: user.accessToken, idempotencyKey: idempotencyKey() },
    );
    expect(restored.status).toBe(200);
    expect(restored.body.media.map((item) => item.id)).toEqual([second, first]);
  });

  it('rejects invalid media binding requests without side effects', async () => {
    const owner = await seedUserWithSession(testApp.app);
    const other = await seedUserWithSession(testApp.app);
    const fixtures = await withClient(async (client) => {
      const reserved = await insertMedia(client, {
        notebookId: owner.notebookId,
        uploaderUserId: owner.userId,
        status: 'RESERVED',
      });
      const processing = await insertMedia(client, {
        notebookId: owner.notebookId,
        uploaderUserId: owner.userId,
        status: 'PROCESSING',
      });
      const failed = await insertMedia(client, {
        notebookId: owner.notebookId,
        uploaderUserId: owner.userId,
        status: 'FAILED',
      });
      const expiredReserved = await insertMedia(client, {
        notebookId: owner.notebookId,
        uploaderUserId: owner.userId,
        status: 'RESERVED',
        createdAge: '25 hours',
      });
      const expiredReady = await insertMedia(client, {
        notebookId: owner.notebookId,
        uploaderUserId: owner.userId,
        status: 'READY',
        createdAge: '200 hours',
        firstReadyAge: '169 hours',
      });
      const recycled = await insertMedia(client, {
        notebookId: owner.notebookId,
        uploaderUserId: owner.userId,
      });
      await insertRecycleRow(client, {
        notebookId: owner.notebookId,
        mediaId: recycled,
      });
      const crossNotebook = await insertMedia(client, {
        notebookId: other.notebookId,
        uploaderUserId: other.userId,
      });
      const otherUploader = await insertMedia(client, {
        notebookId: owner.notebookId,
        uploaderUserId: other.userId,
      });
      const valid = await insertMedia(client, {
        notebookId: owner.notebookId,
        uploaderUserId: owner.userId,
      });
      return {
        reserved,
        processing,
        failed,
        expiredReserved,
        expiredReady,
        recycled,
        crossNotebook,
        otherUploader,
        valid,
      };
    });

    const cases: Array<{ mediaIds: string[]; status: number; code: string }> = [
      { mediaIds: [fixtures.reserved], status: 409, code: 'MEDIA_NOT_READY' },
      { mediaIds: [fixtures.processing], status: 409, code: 'MEDIA_NOT_READY' },
      { mediaIds: [fixtures.failed], status: 409, code: 'MEDIA_NOT_READY' },
      { mediaIds: [fixtures.expiredReserved], status: 404, code: 'NOT_FOUND' },
      { mediaIds: [fixtures.expiredReady], status: 404, code: 'NOT_FOUND' },
      { mediaIds: [fixtures.recycled], status: 404, code: 'NOT_FOUND' },
      { mediaIds: [fixtures.crossNotebook], status: 404, code: 'NOT_FOUND' },
      { mediaIds: [fixtures.otherUploader], status: 404, code: 'NOT_FOUND' },
      { mediaIds: [randomUUID()], status: 404, code: 'NOT_FOUND' },
      {
        mediaIds: [fixtures.valid, fixtures.processing],
        status: 409,
        code: 'MEDIA_NOT_READY',
      },
    ];

    for (const testCase of cases) {
      const response = await apiRequest<ErrorBody>(
        testApp.baseUrl,
        'POST',
        '/entries',
        {
          token: owner.accessToken,
          idempotencyKey: idempotencyKey(),
          body: entryBody(owner.notebookId, testCase.mediaIds),
        },
      );
      expect(response.status).toBe(testCase.status);
      expect(response.body.code).toBe(testCase.code);
    }

    const twentyOne = Array.from({ length: 21 }, () => randomUUID());
    const overLimit = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/entries',
      {
        token: owner.accessToken,
        idempotencyKey: idempotencyKey(),
        body: entryBody(owner.notebookId, twentyOne),
      },
    );
    expect(overLimit.status).toBe(400);
    expect(overLimit.body.code).toBe('VALIDATION_ERROR');

    const duplicate = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/entries',
      {
        token: owner.accessToken,
        idempotencyKey: idempotencyKey(),
        body: entryBody(owner.notebookId, [fixtures.valid, fixtures.valid]),
      },
    );
    expect(duplicate.status).toBe(400);
    expect(duplicate.body.code).toBe('VALIDATION_ERROR');

    const state = await withClient(async (client) => {
      const entries = await client.query<{ count: string }>(
        'SELECT count(*) FROM entries',
      );
      const links = await client.query<{ count: string }>(
        'SELECT count(*) FROM entry_media',
      );
      const idempotency = await client.query<{ count: string }>(
        `SELECT count(*) FROM idempotency_keys WHERE user_id = $1`,
        [owner.userId],
      );
      const firstBound = await client.query<{ first_bound_at: string | null }>(
        `SELECT first_bound_at FROM media WHERE id = $1`,
        [fixtures.valid],
      );
      return {
        entries: Number(entries.rows[0]?.count),
        links: Number(links.rows[0]?.count),
        idempotency: Number(idempotency.rows[0]?.count),
        firstBound: firstBound.rows[0]?.first_bound_at ?? null,
      };
    });
    expect(state).toEqual({
      entries: 0,
      links: 0,
      idempotency: 0,
      firstBound: null,
    });
  });

  it('preserves media by default, replaces explicitly, recycles last references and keeps shared references', async () => {
    const user = await seedUserWithSession(testApp.app);
    const { a, b, c, shared } = await withClient(async (client) => {
      const a = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
      });
      const b = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
      });
      const c = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
      });
      const shared = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
      });
      return { a, b, c, shared };
    });
    const entry = await createEntryWithMedia(user.accessToken, user.notebookId, [
      a,
      b,
      c,
    ]);
    const initialBound = await withClient(async (client) => {
      const result = await client.query<{ id: string; first_bound_at: Date }>(
        `SELECT id, first_bound_at FROM media WHERE id = ANY($1::uuid[])`,
        [[a, b, c]],
      );
      return new Map(
        result.rows.map((row) => [row.id, row.first_bound_at.toISOString()]),
      );
    });

    const preserved = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, { title: '仅改文字' }),
      },
    );
    expect(preserved.status).toBe(200);
    expect(preserved.body.version).toBe(2);
    expect(preserved.body.media.map((item) => item.id)).toEqual([a, b, c]);

    const invalidFalse = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([a], 2),
      },
    );
    expect(invalidFalse.status).toBe(400);
    expect(invalidFalse.body.code).toBe('VALIDATION_ERROR');

    const replaced = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([c, a], 2, { replaceMedia: true }),
      },
    );
    expect(replaced.status).toBe(200);
    expect(replaced.body.version).toBe(3);
    expect(replaced.body.media.map((item) => item.id)).toEqual([c, a]);

    const afterReplace = await withClient(async (client) => {
      const links = await client.query<{ media_id: string; position: number }>(
        `SELECT media_id, position FROM entry_media
         WHERE entry_id = $1 ORDER BY position`,
        [entry.id],
      );
      const recycled = await client.query<{ media_id: string; original_entry_id: string }>(
        'SELECT media_id, original_entry_id FROM media_recycle_bin',
      );
      const mediaB = await client.query<{ status: string; version: number }>(
        'SELECT status, version FROM media WHERE id = $1',
        [b],
      );
      const bound = await client.query<{ id: string; first_bound_at: Date }>(
        `SELECT id, first_bound_at FROM media WHERE id = ANY($1::uuid[])`,
        [[a, b, c]],
      );
      return {
        links: links.rows,
        recycled: recycled.rows,
        mediaB: mediaB.rows[0],
        bound: new Map(
          bound.rows.map((row) => [row.id, row.first_bound_at.toISOString()]),
        ),
      };
    });
    expect(afterReplace.links).toEqual([
      { media_id: c, position: 0 },
      { media_id: a, position: 1 },
    ]);
    expect(afterReplace.recycled).toEqual([
      { media_id: b, original_entry_id: entry.id },
    ]);
    expect(afterReplace.mediaB).toEqual({ status: 'READY', version: 1 });
    expect(afterReplace.bound.get(a)).toBe(initialBound.get(a));
    expect(afterReplace.bound.get(b)).toBe(initialBound.get(b));
    expect(afterReplace.bound.get(c)).toBe(initialBound.get(c));

    // Shared references: removing from one entry must not recycle while another entry still references it.
    const sharedEntryOne = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [shared],
    );
    const sharedEntryTwo = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [shared],
    );
    const removeSharedTwo = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${sharedEntryTwo.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, { replaceMedia: true }),
      },
    );
    expect(removeSharedTwo.status).toBe(200);
    const stillShared = await withClient(async (client) => {
      const recycled = await client.query(
        'SELECT 1 FROM media_recycle_bin WHERE media_id = $1',
        [shared],
      );
      const link = await client.query(
        'SELECT 1 FROM entry_media WHERE entry_id = $1 AND media_id = $2',
        [sharedEntryOne.id, shared],
      );
      return { recycled: recycled.rowCount, link: link.rowCount };
    });
    expect(stillShared).toEqual({ recycled: 0, link: 1 });

    const removeSharedOne = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${sharedEntryOne.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, { replaceMedia: true }),
      },
    );
    expect(removeSharedOne.status).toBe(200);
    const sharedRecycled = await withClient(async (client) => {
      const recycled = await client.query(
        'SELECT original_entry_id FROM media_recycle_bin WHERE media_id = $1',
        [shared],
      );
      return recycled.rows;
    });
    expect(sharedRecycled).toEqual([{ original_entry_id: sharedEntryOne.id }]);

    const clearKey = idempotencyKey();
    const clearBody = updateBody([], 3, { replaceMedia: true, title: '清空' });
    const cleared = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: clearKey,
        body: clearBody,
      },
    );
    expect(cleared.status).toBe(200);
    expect(cleared.body.version).toBe(4);
    expect(cleared.body.media).toEqual([]);

    const clearedReplay = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: clearKey,
        body: clearBody,
      },
    );
    expect(clearedReplay.status).toBe(200);
    expect(clearedReplay.body.version).toBe(4);
    expect(clearedReplay.body.media).toEqual([]);

    const clearConflict = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: clearKey,
        body: { ...clearBody, title: '不同清空标题' },
      },
    );
    expect(clearConflict.status).toBe(409);
    expect(clearConflict.body.code).toBe('IDEMPOTENCY_CONFLICT');

    const stale = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, { replaceMedia: true }),
      },
    );
    expect(stale.status).toBe(409);
    expect(stale.body.code).toBe('VERSION_CONFLICT');

    const finalRecycleCount = await withClient(async (client) => {
      const rows = await client.query<{ media_id: string }>(
        'SELECT media_id FROM media_recycle_bin ORDER BY media_id',
      );
      return rows.rows.map((row) => row.media_id).sort();
    });
    expect(finalRecycleCount).toEqual([a, b, c, shared].sort());
  });

  it('returns 413 confirmation challenge and permanently deletes blocked media after confirmation', async () => {
    const user = await seedUserWithSession(testApp.app);
    const { mediaId } = await withClient(async (client) => {
      await seedRecycleUsage(client, user, LIMIT_BYTES);
      const mediaId = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
      });
      return { mediaId };
    });
    const entry = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [mediaId],
    );

    const firstKey = idempotencyKey();
    const originalUpdate = updateBody([], 1, { replaceMedia: true });
    const rejected = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: firstKey,
        body: originalUpdate,
      },
    );
    expect(rejected.status).toBe(413);
    expect(rejected.body.code).toBe('RECYCLE_BIN_QUOTA_EXCEEDED');
    expect(rejected.body.details).toMatchObject({
      entryVersion: 1,
      limitBytes: LIMIT_BYTES,
      usedBytes: LIMIT_BYTES,
      remainingBytes: 0,
      attachments: [
        { mediaId, kind: 'IMAGE', sizeBytes: 1024, displayName: null },
      ],
    });
    const details = rejected.body.details!;
    expect(details.confirmationToken.length).toBeGreaterThanOrEqual(32);
    expect(new Date(details.confirmationExpiresAt).getTime()).toBeGreaterThan(
      Date.now(),
    );

    const unchanged = await withClient(async (client) => {
      const entryRow = await client.query<{ version: number }>(
        'SELECT version FROM entries WHERE id = $1',
        [entry.id],
      );
      const link = await client.query(
        'SELECT 1 FROM entry_media WHERE entry_id = $1',
        [entry.id],
      );
      const media = await client.query<{ status: string; version: number }>(
        'SELECT status, version FROM media WHERE id = $1',
        [mediaId],
      );
      const recycle = await client.query(
        'SELECT 1 FROM media_recycle_bin WHERE media_id = $1',
        [mediaId],
      );
      const challenge = await client.query<{
        count: string;
        used_at: string | null;
      }>(
        'SELECT count(*)::text AS count, max(used_at)::text AS used_at FROM entry_media_recycle_confirmations WHERE user_id = $1',
        [user.userId],
      );
      return {
        entryVersion: entryRow.rows[0]?.version,
        linkCount: link.rowCount,
        media: media.rows[0],
        recycleCount: recycle.rowCount,
        challenge: challenge.rows[0],
      };
    });
    expect(unchanged).toEqual({
      entryVersion: 1,
      linkCount: 1,
      media: { status: 'READY', version: 1 },
      recycleCount: 0,
      challenge: { count: '1', used_at: null },
    });

    const replay = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: firstKey,
        body: originalUpdate,
      },
    );
    expect(replay.status).toBe(413);
    expect(replay.body.details?.confirmationToken).toBe(
      details.confirmationToken,
    );
    expect(replay.body.details?.confirmationExpiresAt).toBe(
      details.confirmationExpiresAt,
    );

    const changedBody = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: firstKey,
        body: { ...originalUpdate, title: '改变内容' },
      },
    );
    expect(changedBody.status).toBe(409);
    expect(changedBody.body.code).toBe('IDEMPOTENCY_CONFLICT');

    const confirmationBody = {
      ...originalUpdate,
      permanentDeleteMediaIds: [mediaId],
      confirmationToken: details.confirmationToken,
    };
    const changedContent = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: { ...confirmationBody, title: '改标题' },
      },
    );
    expect(changedContent.status).toBe(409);
    expect(changedContent.body.code).toBe('CONFIRMATION_INVALID');
    const wrongToken = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: { ...confirmationBody, confirmationToken: 'x'.repeat(40) },
      },
    );
    expect(wrongToken.status).toBe(409);
    expect(wrongToken.body.code).toBe('CONFIRMATION_INVALID');
    const outsideToken = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: { ...confirmationBody, permanentDeleteMediaIds: [randomUUID()] },
      },
    );
    expect(outsideToken.status).toBe(409);
    expect(outsideToken.body.code).toBe('CONFIRMATION_INVALID');

    const confirmKey = idempotencyKey();
    const confirmed = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: confirmKey,
        body: confirmationBody,
      },
    );
    expect(confirmed.status).toBe(200);
    expect(confirmed.body.version).toBe(2);
    expect(confirmed.body.media).toEqual([]);

    const afterConfirm = await withClient(async (client) => {
      const media = await client.query<{ status: string; version: number }>(
        'SELECT status, version FROM media WHERE id = $1',
        [mediaId],
      );
      const recycle = await client.query(
        'SELECT 1 FROM media_recycle_bin WHERE media_id = $1',
        [mediaId],
      );
      const jobs = await client.query<{ kind: string; status: string }>(
        'SELECT kind, status FROM jobs WHERE media_id = $1',
        [mediaId],
      );
      const challenge = await client.query<{
        used_at: Date | null;
        count: string;
      }>(
        'SELECT max(used_at) AS used_at, count(*)::text AS count FROM entry_media_recycle_confirmations WHERE user_id = $1',
        [user.userId],
      );
      return {
        media: media.rows[0],
        recycleCount: recycle.rowCount,
        jobs: jobs.rows,
        usedAt: challenge.rows[0]?.used_at ?? null,
        count: challenge.rows[0]?.count,
      };
    });
    expect(afterConfirm.media).toEqual({ status: 'DELETING', version: 2 });
    expect(afterConfirm.recycleCount).toBe(0);
    expect(afterConfirm.jobs).toEqual([{ kind: 'DELETE_MEDIA', status: 'PENDING' }]);
    expect(afterConfirm.usedAt).not.toBeNull();
    expect(afterConfirm.count).toBe('1');

    const confirmReplay = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: confirmKey,
        body: confirmationBody,
      },
    );
    expect(confirmReplay.status).toBe(200);
    expect(confirmReplay.body.version).toBe(2);
    const jobsAfterReplay = await withClient(async (client) => {
      const jobs = await client.query(
        'SELECT 1 FROM jobs WHERE media_id = $1',
        [mediaId],
      );
      return jobs.rowCount;
    });
    expect(jobsAfterReplay).toBe(1);

    const reusedToken = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 2, {
          replaceMedia: true,
          permanentDeleteMediaIds: [mediaId],
          confirmationToken: details.confirmationToken,
        }),
      },
    );
    expect(reusedToken.status).toBe(409);
    expect(reusedToken.body.code).toBe('CONFIRMATION_INVALID');

    // Expired token challenge.
    const secondMedia = await withClient((client) =>
      insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
      }),
    );
    const secondEntry = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [secondMedia],
    );
    const secondRejected = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${secondEntry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, { replaceMedia: true }),
      },
    );
    expect(secondRejected.status).toBe(413);
    const secondToken = secondRejected.body.details!.confirmationToken;
    await withClient((client) =>
      client.query(
        `UPDATE entry_media_recycle_confirmations
         SET created_at = clock_timestamp() - interval '20 minutes',
             expires_at = clock_timestamp() - interval '1 second',
             retain_until = clock_timestamp() + interval '20 hours'
         WHERE user_id = $1 AND used_at IS NULL`,
        [user.userId],
      ),
    );
    const expiredToken = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${secondEntry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, {
          replaceMedia: true,
          permanentDeleteMediaIds: [secondMedia],
          confirmationToken: secondToken,
        }),
      },
    );
    expect(expiredToken.status).toBe(409);
    expect(expiredToken.body.code).toBe('CONFIRMATION_INVALID');
  });

  it('recycles fitting attachments and blocks only the overflow; expired recycle items do not count toward quota', async () => {
    const user = await seedUserWithSession(testApp.app);
    const activeUsed = LIMIT_BYTES - 300 * MIB;
    const { first, second } = await withClient(async (client) => {
      await seedRecycleUsage(client, user, activeUsed);
      const expiredMedia = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        kind: 'VIDEO',
        sizeBytes: VIDEO_MAX_BYTES,
      });
      await insertRecycleRow(client, {
        notebookId: user.notebookId,
        mediaId: expiredMedia,
        removedAge: '31 days',
      });
      const first = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        kind: 'VIDEO',
        sizeBytes: VIDEO_MAX_BYTES,
      });
      const second = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        kind: 'VIDEO',
        sizeBytes: VIDEO_MAX_BYTES,
      });
      return { first, second };
    });
    const entry = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [first, second],
    );

    const rejected = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, { replaceMedia: true }),
      },
    );
    expect(rejected.status).toBe(413);
    expect(rejected.body.details).toMatchObject({
      entryVersion: 1,
      limitBytes: LIMIT_BYTES,
      usedBytes: activeUsed,
      remainingBytes: 300 * MIB,
      attachments: [
        {
          mediaId: second,
          kind: 'VIDEO',
          sizeBytes: VIDEO_MAX_BYTES,
          displayName: null,
        },
      ],
    });
    const token = rejected.body.details!.confirmationToken;

    const outside = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, {
          replaceMedia: true,
          permanentDeleteMediaIds: [first],
          confirmationToken: token,
        }),
      },
    );
    expect(outside.status).toBe(409);
    expect(outside.body.code).toBe('CONFIRMATION_INVALID');

    const confirmed = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, {
          replaceMedia: true,
          permanentDeleteMediaIds: [second],
          confirmationToken: token,
        }),
      },
    );
    expect(confirmed.status).toBe(200);
    expect(confirmed.body.media).toEqual([]);

    const state = await withClient(async (client) => {
      const recycled = await client.query(
        'SELECT 1 FROM media_recycle_bin WHERE media_id = $1',
        [first],
      );
      const firstMedia = await client.query<{ status: string }>(
        'SELECT status FROM media WHERE id = $1',
        [first],
      );
      const secondMedia = await client.query<{ status: string; version: number }>(
        'SELECT status, version FROM media WHERE id = $1',
        [second],
      );
      const jobs = await client.query(
        'SELECT 1 FROM jobs WHERE media_id = $1',
        [second],
      );
      return {
        recycledFirst: recycled.rowCount,
        firstStatus: firstMedia.rows[0]?.status,
        second: secondMedia.rows[0],
        jobCount: jobs.rowCount,
      };
    });
    expect(state).toEqual({
      recycledFirst: 1,
      firstStatus: 'READY',
      second: { status: 'DELETING', version: 2 },
      jobCount: 1,
    });
  });

  it('rejects partial permanent deletion when multiple attachments are blocked', async () => {
    const user = await seedUserWithSession(testApp.app);
    const { first, second } = await withClient(async (client) => {
      await seedRecycleUsage(client, user, LIMIT_BYTES - 100 * MIB);
      const first = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        kind: 'VIDEO',
        sizeBytes: VIDEO_MAX_BYTES,
      });
      const second = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        kind: 'VIDEO',
        sizeBytes: VIDEO_MAX_BYTES,
      });
      return { first, second };
    });
    const entry = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [first, second],
    );
    const rejected = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, { replaceMedia: true }),
      },
    );
    expect(rejected.status).toBe(413);
    expect(rejected.body.details?.attachments.map((item) => item.mediaId)).toEqual([
      first,
      second,
    ]);
    const token = rejected.body.details!.confirmationToken;

    const partial = await apiRequest<ErrorBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, {
          replaceMedia: true,
          permanentDeleteMediaIds: [first],
          confirmationToken: token,
        }),
      },
    );
    expect(partial.status).toBe(409);
    expect(partial.body.code).toBe('CONFIRMATION_INVALID');

    const partialState = await withClient(async (client) => {
      const links = await client.query(
        'SELECT 1 FROM entry_media WHERE entry_id = $1',
        [entry.id],
      );
      const jobs = await client.query('SELECT 1 FROM jobs');
      const entryRow = await client.query<{ version: number }>(
        'SELECT version FROM entries WHERE id = $1',
        [entry.id],
      );
      return {
        links: links.rowCount,
        jobs: jobs.rowCount,
        version: entryRow.rows[0]?.version,
      };
    });
    expect(partialState).toEqual({ links: 2, jobs: 0, version: 1 });

    const complete = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, {
          replaceMedia: true,
          permanentDeleteMediaIds: [first, second],
          confirmationToken: token,
        }),
      },
    );
    expect(complete.status).toBe(200);
    expect(complete.body.media).toEqual([]);
    const completedState = await withClient(async (client) => {
      const results = await client.query<{ id: string; status: string }>(
        'SELECT id, status FROM media WHERE id = ANY($1::uuid[]) ORDER BY id',
        [[first, second]],
      );
      const jobs = await client.query('SELECT 1 FROM jobs');
      return { media: results.rows, jobs: jobs.rowCount };
    });
    expect(completedState.media.every((row) => row.status === 'DELETING')).toBe(true);
    expect(completedState.jobs).toBe(2);
  });

  it('allows moving an attachment into the recycle bin when it exactly fills remaining quota', async () => {
    const user = await seedUserWithSession(testApp.app);
    const media = await withClient(async (client) => {
      await seedRecycleUsage(client, user, LIMIT_BYTES - IMAGE_MAX_BYTES);
      return insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        sizeBytes: IMAGE_MAX_BYTES,
      });
    });
    const entry = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [media],
    );
    const cleared = await apiRequest<EntryBody>(
      testApp.baseUrl,
      'PUT',
      `/entries/${entry.id}`,
      {
        token: user.accessToken,
        idempotencyKey: idempotencyKey(),
        body: updateBody([], 1, { replaceMedia: true }),
      },
    );
    expect(cleared.status).toBe(200);
    expect(cleared.body.media).toEqual([]);
    const state = await withClient(async (client) => {
      const recycled = await client.query(
        'SELECT 1 FROM media_recycle_bin WHERE media_id = $1',
        [media],
      );
      const challenges = await client.query(
        'SELECT 1 FROM entry_media_recycle_confirmations',
      );
      return {
        recycled: recycled.rowCount,
        challenges: challenges.rowCount,
      };
    });
    expect(state).toEqual({ recycled: 1, challenges: 0 });
  });

  it('serializes concurrent removals so the recycle bin quota cannot be exceeded', async () => {
    const user = await seedUserWithSession(testApp.app);
    const { first, second } = await withClient(async (client) => {
      await seedRecycleUsage(client, user, LIMIT_BYTES - VIDEO_MAX_BYTES);
      const first = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        kind: 'VIDEO',
        sizeBytes: VIDEO_MAX_BYTES,
      });
      const second = await insertMedia(client, {
        notebookId: user.notebookId,
        uploaderUserId: user.userId,
        kind: 'VIDEO',
        sizeBytes: VIDEO_MAX_BYTES,
      });
      return { first, second };
    });
    const firstEntry = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [first],
    );
    const secondEntry = await createEntryWithMedia(
      user.accessToken,
      user.notebookId,
      [second],
    );

    const responses = await Promise.all([
      apiRequest<EntryBody | ErrorBody>(
        testApp.baseUrl,
        'PUT',
        `/entries/${firstEntry.id}`,
        {
          token: user.accessToken,
          idempotencyKey: idempotencyKey(),
          body: updateBody([], 1, { replaceMedia: true }),
        },
      ),
      apiRequest<EntryBody | ErrorBody>(
        testApp.baseUrl,
        'PUT',
        `/entries/${secondEntry.id}`,
        {
          token: user.accessToken,
          idempotencyKey: idempotencyKey(),
          body: updateBody([], 1, { replaceMedia: true }),
        },
      ),
    ]);
    expect(responses.map((response) => response.status).sort()).toEqual([
      200, 413,
    ]);
    const failed = responses.find(
      (response): response is { status: number; body: ErrorBody } =>
        response.status === 413,
    );
    expect(failed?.body.code).toBe('RECYCLE_BIN_QUOTA_EXCEEDED');

    const state = await withClient(async (client) => {
      const recycled = await client.query<{ media_id: string }>(
        'SELECT media_id FROM media_recycle_bin WHERE media_id = ANY($1::uuid[])',
        [[first, second]],
      );
      const entries = await client.query<{ id: string; version: number }>(
        'SELECT id, version FROM entries WHERE id = ANY($1::uuid[]) ORDER BY id',
        [[firstEntry.id, secondEntry.id]],
      );
      const jobs = await client.query('SELECT 1 FROM jobs');
      const challenges = await client.query(
        'SELECT 1 FROM entry_media_recycle_confirmations',
      );
      return {
        recycled: recycled.rows.map((row) => row.media_id),
        versions: entries.rows.map((row) => row.version).sort(),
        jobs: jobs.rowCount,
        challenges: challenges.rowCount,
      };
    });
    expect(state.recycled).toHaveLength(1);
    expect(state.versions).toEqual([1, 2]);
    expect(state.jobs).toBe(0);
    expect(state.challenges).toBe(1);
  });
});
