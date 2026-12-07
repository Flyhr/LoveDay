import { Injectable } from '@nestjs/common';
import { createHmac, hkdfSync, timingSafeEqual } from 'node:crypto';
import { Selectable, sql } from 'kysely';
import { z } from 'zod';
import { AuthRateLimitService } from '../auth/auth-rate-limit.service';
import { AuthService } from '../auth/auth.service';
import { invalidCursor } from '../common/api-error';
import { rethrowDependencyError } from '../common/database-error';
import { readBase64Key } from '../common/keys';
import { DatabaseService } from '../database/database.service';
import type { NotebooksTable } from '../database/schema';
import {
  ListNotebooksQueryDto,
  Notebook,
  NotebookPage,
} from './notebooks.dto';

const CURSOR_VERSION = 1;
const CURSOR_SCOPE = 'notebooks';
const CURSOR_KEY_ENV = 'ACCESS_TOKEN_KEY_BASE64';
const CURSOR_KEY_INFO = 'loveday-notebook-cursor:v1';

type NotebookRow = Pick<
  Selectable<NotebooksTable>,
  'id' | 'kind' | 'version' | 'created_at' | 'archived_at'
>;

const cursorPayloadSchema = z
  .object({
    v: z.literal(CURSOR_VERSION),
    s: z.literal(CURSOR_SCOPE),
    u: z.uuid(),
    r: z.union([z.literal(0), z.literal(1), z.literal(2)]),
    c: z.string().max(40),
    i: z.uuid(),
  })
  .strict();

type CursorPayload = z.infer<typeof cursorPayloadSchema>;

@Injectable()
export class NotebooksService {
  constructor(
    private readonly database: DatabaseService,
    private readonly auth: AuthService,
    private readonly rateLimit: AuthRateLimitService,
  ) {}

  async list(
    authorization: string | undefined,
    query: ListNotebooksQueryDto,
  ): Promise<NotebookPage> {
    try {
      const identity = await this.auth.authenticate(authorization);
      await this.rateLimit.consumeNotebooks(identity.userId);

      const cursor =
        query.cursor === undefined
          ? null
          : this.decodeCursor(query.cursor, identity.userId);
      const rows = await this.query(identity.userId, cursor, query.limit);
      const hasMore = rows.length > query.limit;
      const pageRows = hasMore ? rows.slice(0, query.limit) : rows;
      const last = pageRows[pageRows.length - 1];

      return {
        items: pageRows.map(toNotebook),
        nextCursor:
          hasMore && last !== undefined
            ? this.encodeCursor(identity.userId, last)
            : null,
      };
    } catch (error) {
      rethrowDependencyError(error);
    }
  }

  private async query(
    userId: string,
    cursor: CursorPayload | null,
    limit: number,
  ): Promise<NotebookRow[]> {
    let builder = this.database.db
      .selectFrom('notebooks')
      .select([
        'notebooks.id',
        'notebooks.kind',
        'notebooks.version',
        'notebooks.created_at',
        'notebooks.archived_at',
      ])
      .where((expressionBuilder) =>
        expressionBuilder.or([
          expressionBuilder.and([
            expressionBuilder('notebooks.kind', '=', 'PERSONAL'),
            expressionBuilder('notebooks.owner_user_id', '=', userId),
          ]),
          expressionBuilder.and([
            expressionBuilder('notebooks.kind', '=', 'COUPLE'),
            expressionBuilder.exists(
              expressionBuilder
                .selectFrom('notebook_members')
                .select('notebook_members.notebook_id')
                .whereRef(
                  'notebook_members.notebook_id',
                  '=',
                  'notebooks.id',
                )
                .where('notebook_members.user_id', '=', userId),
            ),
          ]),
        ]),
      );

    if (cursor !== null) {
      builder = builder.where(
        sql<boolean>`(
          case
            when "notebooks"."kind" = 'PERSONAL' then 0
            when "notebooks"."archived_at" is null then 1
            else 2
          end,
          date_trunc('milliseconds', "notebooks"."created_at"),
          "notebooks"."id"
        ) > (${cursor.r}, ${cursor.c}, ${cursor.i})`,
      );
    }

    return builder
      .orderBy(
        sql`case
          when "notebooks"."kind" = 'PERSONAL' then 0
          when "notebooks"."archived_at" is null then 1
          else 2
        end`,
        'asc',
      )
      .orderBy(sql`date_trunc('milliseconds', "notebooks"."created_at")`, 'asc')
      .orderBy('notebooks.id', 'asc')
      .limit(limit + 1)
      .execute();
  }

  private encodeCursor(userId: string, row: NotebookRow): string {
    const payload: CursorPayload = {
      v: CURSOR_VERSION,
      s: CURSOR_SCOPE,
      u: userId,
      r: rankOf(row),
      c: row.created_at.toISOString(),
      i: row.id,
    };
    const encoded = Buffer.from(JSON.stringify(payload), 'utf8').toString(
      'base64url',
    );
    return `${encoded}.${this.sign(encoded)}`;
  }

  private decodeCursor(cursor: string, userId: string): CursorPayload {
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

    const result = cursorPayloadSchema.safeParse(parsed);
    if (!result.success || result.data.u !== userId) {
      throw invalidCursor();
    }

    const createdAt = new Date(result.data.c);
    if (
      Number.isNaN(createdAt.getTime()) ||
      createdAt.toISOString() !== result.data.c
    ) {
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

function rankOf(row: NotebookRow): 0 | 1 | 2 {
  if (row.kind === 'PERSONAL') {
    return 0;
  }
  return row.archived_at === null ? 1 : 2;
}

function toNotebook(row: NotebookRow): Notebook {
  return {
    id: row.id,
    kind: row.kind,
    status: row.archived_at === null ? 'ACTIVE' : 'ARCHIVED',
    version: row.version,
    createdAt: row.created_at.toISOString(),
    archivedAt: row.archived_at === null ? null : row.archived_at.toISOString(),
  };
}
