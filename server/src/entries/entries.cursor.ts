import { createHmac, hkdfSync, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import { invalidCursor } from '../common/api-error';
import { readBase64Key } from '../common/keys';

const CURSOR_VERSION = 1;
const CURSOR_KEY_ENV = 'ACCESS_TOKEN_KEY_BASE64';
const CURSOR_KEY_INFO = 'loveday-entry-cursor:v1';

const entriesCursorSchema = z
  .object({
    v: z.literal(CURSOR_VERSION),
    s: z.literal('entries'),
    u: z.uuid(),
    n: z.uuid(),
    f: z.string().max(10).nullable(),
    t: z.string().max(10).nullable(),
    q: z.string().max(100).nullable(),
    d: z.iso
      .date()
      .refine((value) => value >= '0001-01-01', { message: 'invalid date' }),
    i: z.uuid(),
  })
  .strict();

const deletedCursorSchema = z
  .object({
    v: z.literal(CURSOR_VERSION),
    s: z.literal('deleted'),
    u: z.uuid(),
    n: z.uuid(),
    a: z
      .string()
      .regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z$/),
    i: z.uuid(),
  })
  .strict();

const offlineCursorSchema = z
  .object({
    v: z.literal(CURSOR_VERSION),
    s: z.literal('offline'),
    u: z.uuid(),
    n: z.uuid(),
    i: z.uuid(),
  })
  .strict();

const cursorSchema = z.discriminatedUnion('s', [
  entriesCursorSchema,
  deletedCursorSchema,
  offlineCursorSchema,
]);

type EntriesCursorPayload = z.infer<typeof entriesCursorSchema>;
type DeletedCursorPayload = z.infer<typeof deletedCursorSchema>;
type OfflineCursorPayload = z.infer<typeof offlineCursorSchema>;
type CursorPayload =
  | EntriesCursorPayload
  | DeletedCursorPayload
  | OfflineCursorPayload;

export interface EntriesCursorFilters {
  userId: string;
  notebookId: string;
  from: string | null;
  to: string | null;
  q: string | null;
}

export interface EntryCursorPosition {
  recordDate: string;
  id: string;
}

export interface DeletedEntryCursorPosition {
  deletedAt: string;
  id: string;
}

export interface OfflineEntryCursorPosition {
  id: string;
}

export class EntriesCursorCodec {
  encodeEntries(
    filters: EntriesCursorFilters,
    position: EntryCursorPosition,
  ): string {
    return this.encode({
      v: CURSOR_VERSION,
      s: 'entries',
      u: filters.userId,
      n: filters.notebookId,
      f: filters.from,
      t: filters.to,
      q: filters.q,
      d: position.recordDate,
      i: position.id,
    });
  }

  decodeEntries(
    cursor: string,
    filters: EntriesCursorFilters,
  ): EntryCursorPosition {
    const payload = this.decode(cursor);
    if (payload.s !== 'entries') {
      throw invalidCursor();
    }
    if (
      payload.u !== filters.userId ||
      payload.n !== filters.notebookId ||
      payload.f !== filters.from ||
      payload.t !== filters.to ||
      payload.q !== filters.q
    ) {
      throw invalidCursor();
    }

    return { recordDate: payload.d, id: payload.i };
  }

  encodeDeleted(
    userId: string,
    notebookId: string,
    position: DeletedEntryCursorPosition,
  ): string {
    return this.encode({
      v: CURSOR_VERSION,
      s: 'deleted',
      u: userId,
      n: notebookId,
      a: position.deletedAt,
      i: position.id,
    });
  }

  decodeDeleted(
    cursor: string,
    userId: string,
    notebookId: string,
  ): DeletedEntryCursorPosition {
    const payload = this.decode(cursor);
    if (payload.s !== 'deleted') {
      throw invalidCursor();
    }
    if (payload.u !== userId || payload.n !== notebookId) {
      throw invalidCursor();
    }

    return { deletedAt: payload.a, id: payload.i };
  }

  encodeOffline(
    userId: string,
    notebookId: string,
    position: OfflineEntryCursorPosition,
  ): string {
    return this.encode({
      v: CURSOR_VERSION,
      s: 'offline',
      u: userId,
      n: notebookId,
      i: position.id,
    });
  }

  decodeOffline(
    cursor: string,
    userId: string,
    notebookId: string,
  ): OfflineEntryCursorPosition {
    const payload = this.decode(cursor);
    if (payload.s !== 'offline') {
      throw invalidCursor();
    }
    if (payload.u !== userId || payload.n !== notebookId) {
      throw invalidCursor();
    }

    return { id: payload.i };
  }

  private encode(payload: CursorPayload): string {
    const encoded = Buffer.from(JSON.stringify(payload), 'utf8').toString(
      'base64url',
    );
    return `${encoded}.${this.sign(encoded)}`;
  }

  private decode(cursor: string): CursorPayload {
    const parts = cursor.split('.');
    if (parts.length !== 2 || parts[0].length === 0 || parts[1].length === 0) {
      throw invalidCursor();
    }

    const [encoded, signature] = parts;
    const expected = Buffer.from(this.sign(encoded), 'utf8');
    const actual = Buffer.from(signature, 'utf8');
    if (
      actual.length !== expected.length ||
      !timingSafeEqual(actual, expected)
    ) {
      throw invalidCursor();
    }

    let parsed: unknown;
    try {
      parsed = JSON.parse(Buffer.from(encoded, 'base64url').toString('utf8'));
    } catch {
      throw invalidCursor();
    }

    const result = cursorSchema.safeParse(parsed);
    if (!result.success) {
      throw invalidCursor();
    }
    return result.data;
  }

  private sign(encoded: string): string {
    return createHmac('sha256', this.cursorKey())
      .update(encoded, 'utf8')
      .digest('base64url');
  }

  private cursorKey(): Buffer {
    const masterKey = readBase64Key(CURSOR_KEY_ENV, 32);
    return Buffer.from(
      hkdfSync(
        'sha256',
        masterKey,
        Buffer.alloc(0),
        Buffer.from(CURSOR_KEY_INFO, 'utf8'),
        32,
      ),
    );
  }
}
