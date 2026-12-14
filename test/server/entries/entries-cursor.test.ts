import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import {
  EntriesCursorCodec,
  type EntriesCursorFilters,
} from '../../../server/src/entries/entries.cursor';

const KEY_NAME = 'ACCESS_TOKEN_KEY_BASE64';
const KEY_VALUE = Buffer.alloc(32, 7).toString('base64');

const filters: EntriesCursorFilters = {
  userId: '11111111-1111-4111-8111-111111111111',
  notebookId: '22222222-2222-4222-8222-222222222222',
  from: '2026-01-01',
  to: '2026-12-31',
  q: 'cat',
};

const position = {
  recordDate: '2026-12-14',
  id: '33333333-3333-4333-8333-333333333333',
};

let previousKey: string | undefined;

beforeAll(() => {
  previousKey = process.env[KEY_NAME];
  process.env[KEY_NAME] = KEY_VALUE;
});

afterAll(() => {
  if (previousKey === undefined) {
    delete process.env[KEY_NAME];
  } else {
    process.env[KEY_NAME] = previousKey;
  }
});

function expectInvalidCursor(operation: () => unknown): void {
  expect(operation).toThrowError(
    expect.objectContaining({ code: 'INVALID_CURSOR' }),
  );
}

describe('EntriesCursorCodec', () => {
  const codec = new EntriesCursorCodec();

  it('round-trips an entries cursor with filters', () => {
    const cursor = codec.encodeEntries(filters, position);
    expect(cursor).toMatch(/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
    expect(codec.decodeEntries(cursor, filters)).toEqual(position);
  });

  it('rejects a tampered signature', () => {
    const cursor = codec.encodeEntries(filters, position);
    const [payload, signature] = cursor.split('.');
    const tampered = `${payload}.${signature.slice(0, -1)}${
      signature.endsWith('A') ? 'B' : 'A'
    }`;
    expectInvalidCursor(() => codec.decodeEntries(tampered, filters));
  });

  it('rejects a cursor issued for another user', () => {
    const cursor = codec.encodeEntries(filters, position);
    expectInvalidCursor(() =>
      codec.decodeEntries(cursor, {
        ...filters,
        userId: '44444444-4444-4444-8444-444444444444',
      }),
    );
  });

  it('rejects a cursor issued for another notebook', () => {
    const cursor = codec.encodeEntries(filters, position);
    expectInvalidCursor(() =>
      codec.decodeEntries(cursor, {
        ...filters,
        notebookId: '55555555-5555-4555-8555-555555555555',
      }),
    );
  });

  it('rejects a cursor after any filter changes', () => {
    const cursor = codec.encodeEntries(filters, position);
    for (const changed of [
      { ...filters, from: '2026-01-02' },
      { ...filters, to: '2026-12-30' },
      { ...filters, q: 'dog' },
      { ...filters, q: null },
    ]) {
      expectInvalidCursor(() => codec.decodeEntries(cursor, changed));
    }
  });

  it('rejects an entries cursor used as another cursor type', () => {
    const cursor = codec.encodeEntries(filters, position);
    expectInvalidCursor(() =>
      codec.decodeDeleted(cursor, filters.userId, filters.notebookId),
    );
    expectInvalidCursor(() =>
      codec.decodeOffline(cursor, filters.userId, filters.notebookId),
    );
  });

  it('round-trips deleted and offline cursors', () => {
    const deleted = codec.encodeDeleted(filters.userId, filters.notebookId, {
      deletedAt: '2026-12-14T01:02:03.123456Z',
      id: position.id,
    });
    expect(
      codec.decodeDeleted(deleted, filters.userId, filters.notebookId),
    ).toEqual({
      deletedAt: '2026-12-14T01:02:03.123456Z',
      id: position.id,
    });

    const offline = codec.encodeOffline(filters.userId, filters.notebookId, {
      id: position.id,
    });
    expect(
      codec.decodeOffline(offline, filters.userId, filters.notebookId),
    ).toEqual({ id: position.id });
  });

  it('rejects malformed cursor shapes', () => {
    for (const cursor of ['', 'abc', 'a.b.c', '!!!.???', '.', 'abc.']) {
      expectInvalidCursor(() => codec.decodeEntries(cursor, filters));
    }
  });

  it('rejects a payload whose JSON was replaced without re-signing', () => {
    const cursor = codec.encodeEntries(filters, position);
    const [, signature] = cursor.split('.');
    const replaced = Buffer.from(
      JSON.stringify({ v: 1, s: 'entries' }),
      'utf8',
    ).toString('base64url');
    expectInvalidCursor(() =>
      codec.decodeEntries(`${replaced}.${signature}`, filters),
    );
  });
});
