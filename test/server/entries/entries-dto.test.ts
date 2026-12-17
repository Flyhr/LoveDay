import { describe, expect, it } from 'vitest';
import {
  createEntrySchema,
  entryVersionQuerySchema,
  listDeletedEntriesQuerySchema,
  listEntriesQuerySchema,
  listOfflineEntriesQuerySchema,
  updateEntrySchema,
} from '../../../server/src/entries/entries.dto';

const notebookId = '22222222-2222-4222-8222-222222222222';
const mediaId = '33333333-3333-4333-8333-333333333333';

const validCreate = {
  notebookId,
  recordDate: '2026-12-14',
  title: '标题',
  body: '正文',
  mediaIds: [],
};

const validUpdate = {
  recordDate: '2026-12-14',
  title: '标题',
  body: '正文',
  mediaIds: [],
  version: 1,
};

describe('entry create schema', () => {
  it('accepts a minimal valid payload', () => {
    expect(createEntrySchema.safeParse(validCreate).success).toBe(true);
  });

  it('rejects unknown fields', () => {
    expect(
      createEntrySchema.safeParse({ ...validCreate, extra: true }).success,
    ).toBe(false);
  });

  it('enforces title and body length boundaries', () => {
    expect(
      createEntrySchema.safeParse({ ...validCreate, title: 'x'.repeat(120) })
        .success,
    ).toBe(true);
    expect(
      createEntrySchema.safeParse({ ...validCreate, title: 'x'.repeat(121) })
        .success,
    ).toBe(false);
    expect(
      createEntrySchema.safeParse({ ...validCreate, body: 'x'.repeat(20_000) })
        .success,
    ).toBe(true);
    expect(
      createEntrySchema.safeParse({ ...validCreate, body: 'x'.repeat(20_001) })
        .success,
    ).toBe(false);
    expect(
      createEntrySchema.safeParse({ ...validCreate, body: '   ' }).success,
    ).toBe(false);
  });

  it('rejects NUL characters in text', () => {
    expect(
      createEntrySchema.safeParse({ ...validCreate, title: 'a\u0000b' }).success,
    ).toBe(false);
    expect(
      createEntrySchema.safeParse({ ...validCreate, body: 'a\u0000b' }).success,
    ).toBe(false);
  });

  it('enforces the media id count and uniqueness boundaries', () => {
    const twenty = Array.from({ length: 20 }, (_, index) =>
      `00000000-0000-4000-8000-${String(index).padStart(12, '0')}`,
    );
    expect(
      createEntrySchema.safeParse({ ...validCreate, mediaIds: twenty }).success,
    ).toBe(true);
    expect(
      createEntrySchema.safeParse({
        ...validCreate,
        mediaIds: [...twenty, mediaId],
      }).success,
    ).toBe(false);
    expect(
      createEntrySchema.safeParse({ ...validCreate, mediaIds: [mediaId, mediaId] })
        .success,
    ).toBe(false);
  });

  it('enforces SQL date boundaries and real calendar dates', () => {
    expect(
      createEntrySchema.safeParse({ ...validCreate, recordDate: '0001-01-01' })
        .success,
    ).toBe(true);
    for (const recordDate of ['0000-12-31', '2026-02-30', '2026-13-01']) {
      expect(
        createEntrySchema.safeParse({ ...validCreate, recordDate }).success,
      ).toBe(false);
    }
  });
});

describe('entry update schema', () => {
  it('accepts version 1 and rejects version 0', () => {
    expect(updateEntrySchema.safeParse(validUpdate).success).toBe(true);
    expect(
      updateEntrySchema.safeParse({ ...validUpdate, version: 0 }).success,
    ).toBe(false);
  });

  it('rejects unknown fields', () => {
    expect(
      updateEntrySchema.safeParse({ ...validUpdate, extra: true }).success,
    ).toBe(false);
  });

  it('requires replaceMedia=true to submit non-empty media ids', () => {
    expect(
      updateEntrySchema.safeParse({
        ...validUpdate,
        mediaIds: [mediaId],
      }).success,
    ).toBe(false);
    expect(
      updateEntrySchema.safeParse({
        ...validUpdate,
        mediaIds: [mediaId],
        replaceMedia: false,
      }).success,
    ).toBe(false);
    expect(
      updateEntrySchema.safeParse({
        ...validUpdate,
        mediaIds: [mediaId],
        replaceMedia: true,
      }).success,
    ).toBe(true);
    expect(
      updateEntrySchema.safeParse({
        ...validUpdate,
        mediaIds: [],
        replaceMedia: true,
      }).success,
    ).toBe(true);
  });

  it('requires a confirmation token for permanent media deletion', () => {
    expect(
      updateEntrySchema.safeParse({
        ...validUpdate,
        permanentDeleteMediaIds: [mediaId],
      }).success,
    ).toBe(false);
    expect(
      updateEntrySchema.safeParse({
        ...validUpdate,
        permanentDeleteMediaIds: [mediaId],
        confirmationToken: 'x'.repeat(32),
      }).success,
    ).toBe(true);
    expect(
      updateEntrySchema.safeParse({
        ...validUpdate,
        permanentDeleteMediaIds: [mediaId],
        confirmationToken: 'x'.repeat(31),
      }).success,
    ).toBe(false);
  });
});

describe('entry list query schemas', () => {
  it('applies and enforces the limit boundaries', () => {
    expect(listEntriesQuerySchema.parse({ notebookId }).limit).toBe(20);
    expect(
      listEntriesQuerySchema.parse({ notebookId, limit: '100' }).limit,
    ).toBe(100);
    expect(
      listEntriesQuerySchema.safeParse({ notebookId, limit: 1 }).success,
    ).toBe(true);
    for (const limit of [0, 101, 1.5]) {
      expect(
        listEntriesQuerySchema.safeParse({ notebookId, limit }).success,
      ).toBe(false);
    }
    expect(
      listDeletedEntriesQuerySchema.safeParse({ notebookId, limit: 100 })
        .success,
    ).toBe(true);
    expect(
      listOfflineEntriesQuerySchema.safeParse({ notebookId, limit: 50 })
        .success,
    ).toBe(true);
    expect(
      listOfflineEntriesQuerySchema.safeParse({ notebookId, limit: 51 })
        .success,
    ).toBe(false);
  });

  it('rejects an inverted date range and accepts equal dates', () => {
    expect(
      listEntriesQuerySchema.safeParse({
        notebookId,
        from: '2026-12-15',
        to: '2026-12-14',
      }).success,
    ).toBe(false);
    expect(
      listEntriesQuerySchema.safeParse({
        notebookId,
        from: '2026-12-14',
        to: '2026-12-14',
      }).success,
    ).toBe(true);
  });

  it('enforces search text and cursor length boundaries', () => {
    expect(
      listEntriesQuerySchema.safeParse({ notebookId, q: 'x'.repeat(100) })
        .success,
    ).toBe(true);
    expect(
      listEntriesQuerySchema.safeParse({ notebookId, q: 'x'.repeat(101) })
        .success,
    ).toBe(false);
    expect(
      listEntriesQuerySchema.safeParse({ notebookId, q: 'a\u0000b' }).success,
    ).toBe(false);
    expect(
      listEntriesQuerySchema.safeParse({
        notebookId,
        cursor: 'x'.repeat(1_024),
      }).success,
    ).toBe(true);
    expect(
      listEntriesQuerySchema.safeParse({
        notebookId,
        cursor: 'x'.repeat(1_025),
      }).success,
    ).toBe(false);
  });
});

describe('entry version query schema', () => {
  it('coerces a valid version and rejects unknown fields', () => {
    expect(entryVersionQuerySchema.parse({ version: '2' }).version).toBe(2);
    expect(entryVersionQuerySchema.safeParse({ version: 0 }).success).toBe(false);
    expect(
      entryVersionQuerySchema.safeParse({ version: 1, extra: true }).success,
    ).toBe(false);
  });
});
