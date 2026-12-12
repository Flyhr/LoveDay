import { Injectable } from '@nestjs/common';
import { createHmac, hkdfSync, randomUUID } from 'node:crypto';
import { sql, Transaction } from 'kysely';
import { PinoLogger } from 'nestjs-pino';
import { AccessTokenIdentity } from '../auth/access-token.service';
import { AuthRateLimitService } from '../auth/auth-rate-limit.service';
import { AuthService } from '../auth/auth.service';
import {
  confirmationInvalid,
  entryNotDeleted,
  idempotencyConflict,
  mediaNotReady,
  notFound,
  purgeExpired,
  versionConflict,
} from '../common/api-error';
import { rethrowDependencyError } from '../common/database-error';
import { lockIdempotencyKey } from '../common/idempotency-lock';
import { readBase64Key } from '../common/keys';
import { DatabaseService } from '../database/database.service';
import { Database } from '../database/schema';
import {
  Calendar,
  CalendarQueryDto,
  CreateEntryDto,
  DeletedEntryPage,
  DeletedEntrySummary,
  Entry,
  EntryPage,
  EntrySummary,
  ListDeletedEntriesQueryDto,
  ListEntriesQueryDto,
  ListOfflineEntriesQueryDto,
  OfflineEntry,
  OfflineEntryPage,
  UpdateEntryDto,
} from './entries.dto';
import {
  EntriesCursorCodec,
  EntriesCursorFilters,
  EntryCursorPosition,
  OfflineEntryCursorPosition,
} from './entries.cursor';

interface EntryRowBase {
  id: string;
  notebook_id: string;
  author_user_id: string | null;
  record_date: string;
  title: string;
  version: number;
  created_at: Date;
  updated_at: Date;
  author_display_name: string;
}

interface ActiveEntryRow extends EntryRowBase {
  body_preview: string;
}

interface EntryDetailRow extends EntryRowBase {
  body: string;
}

interface DeletedEntryRow extends EntryRowBase {
  body_preview: string;
  deleted_at_text: string;
  purge_after_text: string;
}

interface OfflineEntryRow {
  id: string;
  notebook_id: string;
  author_user_id: string | null;
  record_date: string;
  title: string;
  body: string;
  version: number;
  created_at: Date;
  updated_at: Date;
}

interface CalendarRow {
  date: string;
  count: number;
}

type EntryWriteOperation = 'create' | 'update' | 'delete' | 'restore';

interface IdempotentWriteResult<T> {
  value: T;
  replayed: boolean;
}

const IDEMPOTENCY_KEY_INFO = 'loveday-entry-idempotency:v1';

@Injectable()
export class EntriesService {
  private readonly cursors = new EntriesCursorCodec();

  constructor(
    private readonly database: DatabaseService,
    private readonly auth: AuthService,
    private readonly rateLimit: AuthRateLimitService,
    private readonly logger: PinoLogger,
  ) {
    this.logger.setContext(EntriesService.name);
  }

  async list(
    authorization: string | undefined,
    query: ListEntriesQueryDto,
  ): Promise<EntryPage> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);
      const filters: EntriesCursorFilters = {
        userId: identity.userId,
        notebookId: query.notebookId,
        from: query.from ?? null,
        to: query.to ?? null,
        q: query.q ?? null,
      };
      const cursor =
        query.cursor === undefined
          ? null
          : this.cursors.decodeEntries(query.cursor, filters);

      await this.requireReadableNotebook(identity.userId, query.notebookId);
      const rows = await this.queryEntries(filters, query.limit, cursor);
      const hasMore = rows.length > query.limit;
      const pageRows = hasMore ? rows.slice(0, query.limit) : rows;
      const last = pageRows[pageRows.length - 1];

      return {
        items: pageRows.map((row) => toEntrySummary(row, identity.userId)),
        nextCursor:
          hasMore && last !== undefined
            ? this.cursors.encodeEntries(filters, {
                recordDate: last.record_date,
                id: last.id,
              })
            : null,
      };
    });
  }

  async listDeleted(
    authorization: string | undefined,
    query: ListDeletedEntriesQueryDto,
  ): Promise<DeletedEntryPage> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);

      await this.requireWritableNotebook(identity.userId, query.notebookId);
      const rows = await this.queryDeletedEntries(
        identity.userId,
        query.notebookId,
        query.limit,
        query.cursor === undefined
          ? null
          : this.cursors.decodeDeleted(
              query.cursor,
              identity.userId,
              query.notebookId,
            ),
      );
      const hasMore = rows.length > query.limit;
      const pageRows = hasMore ? rows.slice(0, query.limit) : rows;
      const last = pageRows[pageRows.length - 1];

      return {
        items: pageRows.map((row) =>
          toDeletedEntrySummary(row, identity.userId),
        ),
        nextCursor:
          hasMore && last !== undefined
            ? this.cursors.encodeDeleted(identity.userId, query.notebookId, {
                deletedAt: last.deleted_at_text,
                id: last.id,
              })
            : null,
      };
    });
  }

  async listOffline(
    authorization: string | undefined,
    query: ListOfflineEntriesQueryDto,
  ): Promise<OfflineEntryPage> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);
      const cursor: OfflineEntryCursorPosition | null =
        query.cursor === undefined
          ? null
          : this.cursors.decodeOffline(
              query.cursor,
              identity.userId,
              query.notebookId,
            );

      await this.requirePersonalNotebook(identity.userId, query.notebookId);
      const rows = await this.queryOfflineEntries(
        identity.userId,
        query.notebookId,
        query.limit,
        cursor,
      );
      const hasMore = rows.length > query.limit;
      const pageRows = hasMore ? rows.slice(0, query.limit) : rows;
      const last = pageRows[pageRows.length - 1];

      return {
        items: pageRows.map((row) => toOfflineEntry(row, identity.userId)),
        nextCursor:
          hasMore && last !== undefined
            ? this.cursors.encodeOffline(identity.userId, query.notebookId, {
                id: last.id,
              })
            : null,
      };
    });
  }

  async get(
    authorization: string | undefined,
    entryId: string,
  ): Promise<Entry> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);
      const row = await this.database.db
        .selectFrom('entries')
        .innerJoin('notebooks', 'notebooks.id', 'entries.notebook_id')
        .innerJoin('users', 'users.id', 'entries.author_user_id')
        .select([
          'entries.id',
          'entries.notebook_id',
          'entries.author_user_id',
          'entries.title',
          'entries.body',
          'entries.version',
          'entries.created_at',
          'entries.updated_at',
          sql<string>`to_char("entries"."record_date", 'YYYY-MM-DD')`.as(
            'record_date',
          ),
          sql<string>`"users"."display_name"`.as('author_display_name'),
        ])
        .where('entries.id', '=', entryId)
        .where('entries.deleted_at', 'is', null)
        .where(this.readableEntryCondition(identity.userId))
        .executeTakeFirst();

      if (!row) {
        throw notFound();
      }

      return toEntry(row, identity.userId);
    });
  }

  async calendar(
    authorization: string | undefined,
    query: CalendarQueryDto,
  ): Promise<Calendar> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);
      await this.requireReadableNotebook(identity.userId, query.notebookId);

      const startDate = `${query.month}-01`;
      const rows: CalendarRow[] = await this.database.db
        .selectFrom('entries')
        .innerJoin('notebooks', 'notebooks.id', 'entries.notebook_id')
        .select([
          sql<string>`to_char("entries"."record_date", 'YYYY-MM-DD')`.as(
            'date',
          ),
          sql<number>`count(*)::int`.as('count'),
        ])
        .where('entries.notebook_id', '=', query.notebookId)
        .where('entries.deleted_at', 'is', null)
        .where(this.readableEntryCondition(identity.userId))
        .where(sql<boolean>`"entries"."record_date" >= ${startDate}::date`)
        .where(
          sql<boolean>`"entries"."record_date" < (${startDate}::date + interval '1 month')`,
        )
        .groupBy('entries.record_date')
        .orderBy('entries.record_date', 'asc')
        .execute();

      return { month: query.month, days: rows };
    });
  }

  async create(
    authorization: string | undefined,
    input: CreateEntryDto,
    idempotencyKey: string,
  ): Promise<Entry> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);

      const requestHash = this.fingerprint('create', input.notebookId, null, [
        input.recordDate,
        input.title,
        input.body,
        input.mediaIds,
      ]);

      const result = await this.database.db.transaction().execute(
        async (transaction) =>
          this.writeIdempotently(
            transaction,
            identity.userId,
            idempotencyKey,
            requestHash,
            async () => {
              await this.lockWritableNotebook(
                transaction,
                identity.userId,
                input.notebookId,
              );
            },
            async () => {
              if (input.mediaIds.length > 0) {
                throw mediaNotReady();
              }
              const entryId = randomUUID();
              await transaction
                .insertInto('entries')
                .values({
                  id: entryId,
                  notebook_id: input.notebookId,
                  author_user_id: identity.userId,
                  record_date: input.recordDate,
                  title: input.title,
                  body: input.body,
                  version: 1,
                  created_at: sql<Date>`now()`,
                  updated_at: sql<Date>`now()`,
                  deleted_at: null,
                  purge_after: null,
                })
                .execute();
              const entry = await this.loadEntry(
                transaction,
                entryId,
                identity.userId,
              );
              return { status: 201, body: entry };
            },
          ),
      );

      this.logWrite(result.replayed, 'create', identity.userId, result.value.id);
      return result.value;
    });
  }

  async update(
    authorization: string | undefined,
    entryId: string,
    input: UpdateEntryDto,
    idempotencyKey: string,
  ): Promise<Entry> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);

      const requestHash = this.fingerprint(
        'update',
        entryId,
        input.version,
        [
          input.recordDate,
          input.title,
          input.body,
          input.mediaIds,
          input.permanentDeleteMediaIds ?? [],
          input.confirmationToken ?? null,
          // Omitted/false must keep the pre-replaceMedia digest; only true changes intent.
          ...(input.replaceMedia === true ? ['replaceMedia:true'] : []),
        ],
      );

      const result = await this.database.db.transaction().execute(
        async (transaction) =>
          this.writeIdempotently(
            transaction,
            identity.userId,
            idempotencyKey,
            requestHash,
            async () => {
              await this.lockOwnedEntryNotebook(
                transaction,
                identity.userId,
                entryId,
              );
            },
            async () => {
              this.assertTextOnlyUpdate(input);
              const updated = await transaction
                .updateTable('entries')
                .set({
                  record_date: input.recordDate,
                  title: input.title,
                  body: input.body,
                  version: sql<number>`"entries"."version" + 1`,
                  updated_at: sql<Date>`now()`,
                })
                .where('id', '=', entryId)
                .where('author_user_id', '=', identity.userId)
                .where(this.writableEntryCondition(identity.userId))
                .where('deleted_at', 'is', null)
                .where('version', '=', input.version)
                .returning('id')
                .executeTakeFirst();
              if (updated === undefined) {
                await this.throwLiveEntryMiss(
                  transaction,
                  identity.userId,
                  entryId,
                );
              }
              const entry = await this.loadEntry(
                transaction,
                entryId,
                identity.userId,
              );
              return { status: 200, body: entry };
            },
          ),
      );

      this.logWrite(result.replayed, 'update', identity.userId, entryId);
      return result.value;
    });
  }

  async delete(
    authorization: string | undefined,
    entryId: string,
    version: number,
    idempotencyKey: string,
  ): Promise<void> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);
      const requestHash = this.fingerprint('delete', entryId, version, []);

      const result = await this.database.db.transaction().execute(
        async (transaction) =>
          this.writeIdempotently(
            transaction,
            identity.userId,
            idempotencyKey,
            requestHash,
            async () => {
              await this.lockOwnedEntryNotebook(
                transaction,
                identity.userId,
                entryId,
              );
            },
            async () => {
              const deleted = await transaction
                .updateTable('entries')
                .set({
                  deleted_at: sql<Date>`now()`,
                  purge_after: sql<Date>`now() + interval '30 days'`,
                  version: sql<number>`"entries"."version" + 1`,
                  updated_at: sql<Date>`now()`,
                })
                .where('id', '=', entryId)
                .where('author_user_id', '=', identity.userId)
                .where(this.writableEntryCondition(identity.userId))
                .where('deleted_at', 'is', null)
                .where('version', '=', version)
                .returning('id')
                .executeTakeFirst();
              if (deleted === undefined) {
                await this.throwLiveEntryMiss(
                  transaction,
                  identity.userId,
                  entryId,
                );
              }
              return { status: 204, body: undefined };
            },
          ),
      );

      this.logWrite(result.replayed, 'delete', identity.userId, entryId);
    });
  }

  async restore(
    authorization: string | undefined,
    entryId: string,
    version: number,
    idempotencyKey: string,
  ): Promise<Entry> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);
      const requestHash = this.fingerprint('restore', entryId, version, []);

      const result = await this.database.db.transaction().execute(
        async (transaction) =>
          this.writeIdempotently(
            transaction,
            identity.userId,
            idempotencyKey,
            requestHash,
            async () => {
              await this.lockOwnedEntryNotebook(
                transaction,
                identity.userId,
                entryId,
              );
            },
            async () => {
              const restored = await transaction
                .updateTable('entries')
                .set({
                  deleted_at: null,
                  purge_after: null,
                  version: sql<number>`"entries"."version" + 1`,
                  updated_at: sql<Date>`now()`,
                })
                .where('id', '=', entryId)
                .where('author_user_id', '=', identity.userId)
                .where(this.writableEntryCondition(identity.userId))
                .where('deleted_at', 'is not', null)
                .where(sql<boolean>`"entries"."purge_after" > now()`)
                .where('version', '=', version)
                .returning('id')
                .executeTakeFirst();
              if (restored === undefined) {
                await this.throwRestoreMiss(
                  transaction,
                  identity.userId,
                  entryId,
                );
              }
              const entry = await this.loadEntry(
                transaction,
                entryId,
                identity.userId,
              );
              return { status: 200, body: entry };
            },
          ),
      );

      this.logWrite(result.replayed, 'restore', identity.userId, entryId);
      return result.value;
    });
  }

  private assertTextOnlyUpdate(input: UpdateEntryDto): void {
    if (
      input.replaceMedia === true ||
      input.mediaIds.length > 0 ||
      (input.permanentDeleteMediaIds?.length ?? 0) > 0
    ) {
      throw mediaNotReady();
    }
    if (input.confirmationToken !== undefined) {
      throw confirmationInvalid();
    }
  }

  private async requireWritableNotebook(
    userId: string,
    notebookId: string,
  ): Promise<void> {
    const notebook = await this.database.db
      .selectFrom('notebooks')
      .select('id')
      .where('id', '=', notebookId)
      .where(this.writableNotebookCondition(userId))
      .executeTakeFirst();

    if (!notebook) {
      throw notFound();
    }
  }

  private async requireReadableNotebook(
    userId: string,
    notebookId: string,
  ): Promise<void> {
    const notebook = await this.database.db
      .selectFrom('notebooks')
      .select('id')
      .where('id', '=', notebookId)
      .where(this.readableNotebookCondition(userId))
      .executeTakeFirst();

    if (!notebook) {
      throw notFound();
    }
  }

  private async lockWritableNotebook(
    transaction: Transaction<Database>,
    userId: string,
    notebookId: string,
  ): Promise<void> {
    const notebook = await transaction
      .selectFrom('notebooks')
      .select('id')
      .where('id', '=', notebookId)
      .where(this.writableNotebookCondition(userId))
      .forUpdate()
      .executeTakeFirst();

    if (!notebook) {
      throw notFound();
    }
  }

  private async lockOwnedEntryNotebook(
    transaction: Transaction<Database>,
    userId: string,
    entryId: string,
  ): Promise<void> {
    const entry = await transaction
      .selectFrom('entries')
      .select('notebook_id')
      .where('id', '=', entryId)
      .where('author_user_id', '=', userId)
      .executeTakeFirst();

    if (!entry) {
      throw notFound();
    }
    await this.lockWritableNotebook(transaction, userId, entry.notebook_id);
  }

  private readableNotebookCondition(userId: string) {
    return sql<boolean>`(
      ("notebooks"."kind" = 'PERSONAL'
        and "notebooks"."owner_user_id" = ${userId})
      or ("notebooks"."kind" = 'COUPLE'
        and exists (
          select 1
          from "notebook_members"
          where "notebook_members"."notebook_id" = "notebooks"."id"
            and "notebook_members"."user_id" = ${userId}
        ))
    )`;
  }

  private writableNotebookCondition(userId: string) {
    return sql<boolean>`(
      "notebooks"."archived_at" is null
      and (
        ("notebooks"."kind" = 'PERSONAL'
          and "notebooks"."owner_user_id" = ${userId})
        or ("notebooks"."kind" = 'COUPLE'
          and exists (
            select 1
            from "notebook_members"
            where "notebook_members"."notebook_id" = "notebooks"."id"
              and "notebook_members"."user_id" = ${userId}
          ))
      )
    )`;
  }

  private readableEntryCondition(userId: string) {
    return sql<boolean>`(
      ("notebooks"."kind" = 'PERSONAL'
        and "notebooks"."owner_user_id" = ${userId}
        and "entries"."author_user_id" = ${userId})
      or ("notebooks"."kind" = 'COUPLE'
        and exists (
          select 1
          from "notebook_members"
          where "notebook_members"."notebook_id" = "notebooks"."id"
            and "notebook_members"."user_id" = ${userId}
        ))
    )`;
  }

  private writableEntryCondition(userId: string) {
    return sql<boolean>`exists (
      select 1
      from "notebooks"
      where "notebooks"."id" = "entries"."notebook_id"
        and "notebooks"."archived_at" is null
        and (
          ("notebooks"."kind" = 'PERSONAL'
            and "notebooks"."owner_user_id" = ${userId})
          or ("notebooks"."kind" = 'COUPLE'
            and exists (
              select 1
              from "notebook_members"
              where "notebook_members"."notebook_id" = "notebooks"."id"
                and "notebook_members"."user_id" = ${userId}
            ))
        )
    )`;
  }

  private async throwLiveEntryMiss(
    transaction: Transaction<Database>,
    userId: string,
    entryId: string,
  ): Promise<never> {
    const live = await transaction
      .selectFrom('entries')
      .select('id')
      .where('id', '=', entryId)
      .where('author_user_id', '=', userId)
      .where(this.writableEntryCondition(userId))
      .where('deleted_at', 'is', null)
      .executeTakeFirst();

    if (!live) {
      throw notFound();
    }
    throw versionConflict();
  }

  private async throwRestoreMiss(
    transaction: Transaction<Database>,
    userId: string,
    entryId: string,
  ): Promise<never> {
    const entry = await transaction
      .selectFrom('entries')
      .select('deleted_at')
      .select(sql<boolean>`"entries"."purge_after" <= now()`.as('expired'))
      .where('id', '=', entryId)
      .where('author_user_id', '=', userId)
      .where(this.writableEntryCondition(userId))
      .executeTakeFirst();

    if (!entry) {
      throw notFound();
    }
    if (entry.deleted_at === null) {
      throw entryNotDeleted();
    }
    if (entry.expired) {
      throw purgeExpired();
    }
    throw versionConflict();
  }

  private async loadEntry(
    transaction: Transaction<Database>,
    entryId: string,
    userId: string,
  ): Promise<Entry> {
    const row = await transaction
      .selectFrom('entries')
      .innerJoin('notebooks', 'notebooks.id', 'entries.notebook_id')
      .innerJoin('users', 'users.id', 'entries.author_user_id')
      .select([
        'entries.id',
        'entries.notebook_id',
        'entries.author_user_id',
        'entries.title',
        'entries.body',
        'entries.version',
        'entries.created_at',
        'entries.updated_at',
        sql<string>`to_char("entries"."record_date", 'YYYY-MM-DD')`.as(
          'record_date',
        ),
        sql<string>`"users"."display_name"`.as('author_display_name'),
      ])
      .where('entries.id', '=', entryId)
      .where('entries.author_user_id', '=', userId)
      .executeTakeFirst();

    if (!row) {
      throw notFound();
    }
    return toEntry(row, userId);
  }

  private async writeIdempotently<T>(
    transaction: Transaction<Database>,
    userId: string,
    key: string,
    requestHash: string,
    authorize: () => Promise<void>,
    write: () => Promise<{ status: number; body: T }>,
  ): Promise<IdempotentWriteResult<T>> {
    await lockIdempotencyKey(transaction, userId, key);
    // Authorize before replay; create/update lock the notebook row inside this
    // callback so entry writes and M3-1 archive serialize on the same row.
    await authorize();

    const existing = await transaction
      .selectFrom('idempotency_keys')
      .selectAll()
      .select(sql<boolean>`"expires_at" <= now()`.as('expired'))
      .where('user_id', '=', userId)
      .where('key', '=', key)
      .forUpdate()
      .executeTakeFirst();

    if (existing !== undefined && !existing.expired) {
      if (existing.request_hash !== requestHash) {
        throw idempotencyConflict();
      }
      if (existing.response_status === null) {
        throw idempotencyConflict();
      }
      return { value: existing.response_body as T, replayed: true };
    }

    const result = await write();
    const responseBody =
      result.body === undefined
        ? null
        : sql<unknown>`${JSON.stringify(result.body)}::jsonb`;
    const expiresAt = sql<Date>`now() + interval '30 days'`;

    if (existing === undefined) {
      await transaction
        .insertInto('idempotency_keys')
        .values({
          user_id: userId,
          key,
          request_hash: requestHash,
          response_status: result.status,
          response_body: responseBody,
          expires_at: expiresAt,
        })
        .execute();
    } else {
      await transaction
        .updateTable('idempotency_keys')
        .set({
          request_hash: requestHash,
          response_status: result.status,
          response_body: responseBody,
          expires_at: expiresAt,
        })
        .where('user_id', '=', userId)
        .where('key', '=', key)
        .execute();
    }

    return { value: result.body, replayed: false };
  }

  private fingerprint(
    operation: EntryWriteOperation,
    target: string,
    version: number | null,
    content: readonly unknown[],
  ): string {
    return createHmac('sha256', this.idempotencyKey())
      .update(JSON.stringify([operation, target, version, content]), 'utf8')
      .digest('base64url');
  }

  private idempotencyKey(): Buffer {
    const masterKey = readBase64Key('ACCESS_TOKEN_KEY_BASE64', 32);
    return Buffer.from(
      hkdfSync(
        'sha256',
        masterKey,
        Buffer.alloc(0),
        Buffer.from(IDEMPOTENCY_KEY_INFO, 'utf8'),
        32,
      ),
    );
  }

  private logWrite(
    replayed: boolean,
    operation: EntryWriteOperation,
    userId: string,
    entryId: string,
  ): void {
    this.logger.info(
      { operation, userId, entryId, replayed },
      replayed ? 'entry write replayed' : 'entry write completed',
    );
  }

  private async authenticateAndLimit(
    authorization: string | undefined,
  ): Promise<AccessTokenIdentity> {
    const identity = await this.auth.authenticate(authorization);
    await this.rateLimit.consumeEntries(identity.userId);
    return identity;
  }

  private async requirePersonalNotebook(
    userId: string,
    notebookId: string,
  ): Promise<void> {
    const notebook = await this.database.db
      .selectFrom('notebooks')
      .select('id')
      .where('id', '=', notebookId)
      .where('kind', '=', 'PERSONAL')
      .where('owner_user_id', '=', userId)
      .where('archived_at', 'is', null)
      .executeTakeFirst();

    if (!notebook) {
      throw notFound();
    }
  }

  private async queryEntries(
    filters: EntriesCursorFilters,
    limit: number,
    cursor: EntryCursorPosition | null,
  ): Promise<ActiveEntryRow[]> {
    let builder = this.database.db
      .selectFrom('entries')
      .innerJoin('notebooks', 'notebooks.id', 'entries.notebook_id')
      .innerJoin('users', 'users.id', 'entries.author_user_id')
      .select([
        'entries.id',
        'entries.notebook_id',
        'entries.author_user_id',
        'entries.title',
        'entries.version',
        'entries.created_at',
        'entries.updated_at',
        sql<string>`to_char("entries"."record_date", 'YYYY-MM-DD')`.as(
          'record_date',
        ),
        sql<string>`left("entries"."body", 200)`.as('body_preview'),
        sql<string>`"users"."display_name"`.as('author_display_name'),
      ])
      .where('entries.notebook_id', '=', filters.notebookId)
      .where('entries.deleted_at', 'is', null)
      .where(this.readableEntryCondition(filters.userId));

    if (filters.from !== null) {
      builder = builder.where('entries.record_date', '>=', filters.from);
    }
    if (filters.to !== null) {
      builder = builder.where('entries.record_date', '<=', filters.to);
    }
    if (filters.q !== null) {
      builder = builder.where(
        sql<boolean>`strpos(lower("entries"."title"), lower(${filters.q})) > 0 or strpos(lower("entries"."body"), lower(${filters.q})) > 0`,
      );
    }
    if (cursor !== null) {
      builder = builder.where(
        sql<boolean>`("entries"."record_date", "entries"."id") < (${cursor.recordDate}::date, ${cursor.id}::uuid)`,
      );
    }

    return builder
      .orderBy('entries.record_date', 'desc')
      .orderBy('entries.id', 'desc')
      .limit(limit + 1)
      .execute();
  }

  private async queryOfflineEntries(
    userId: string,
    notebookId: string,
    limit: number,
    cursor: OfflineEntryCursorPosition | null,
  ): Promise<OfflineEntryRow[]> {
    let builder = this.database.db
      .selectFrom('entries')
      .innerJoin('notebooks', 'notebooks.id', 'entries.notebook_id')
      .select([
        'entries.id',
        'entries.notebook_id',
        'entries.author_user_id',
        'entries.title',
        'entries.body',
        'entries.version',
        'entries.created_at',
        'entries.updated_at',
        sql<string>`to_char("entries"."record_date", 'YYYY-MM-DD')`.as(
          'record_date',
        ),
      ])
      .where('entries.notebook_id', '=', notebookId)
      .where('entries.author_user_id', '=', userId)
      .where('entries.deleted_at', 'is', null)
      .where('notebooks.kind', '=', 'PERSONAL')
      .where('notebooks.owner_user_id', '=', userId)
      .where('notebooks.archived_at', 'is', null);

    if (cursor !== null) {
      builder = builder.where(
        sql<boolean>`"entries"."id" > ${cursor.id}::uuid`,
      );
    }

    return builder
      .orderBy('entries.id', 'asc')
      .limit(limit + 1)
      .execute();
  }

  private async queryDeletedEntries(
    userId: string,
    notebookId: string,
    limit: number,
    cursor: { deletedAt: string; id: string } | null,
  ): Promise<DeletedEntryRow[]> {
    let builder = this.database.db
      .selectFrom('entries')
      .innerJoin('notebooks', 'notebooks.id', 'entries.notebook_id')
      .innerJoin('users', 'users.id', 'entries.author_user_id')
      .select([
        'entries.id',
        'entries.notebook_id',
        'entries.author_user_id',
        'entries.title',
        'entries.version',
        'entries.created_at',
        'entries.updated_at',
        sql<string>`to_char("entries"."record_date", 'YYYY-MM-DD')`.as(
          'record_date',
        ),
        sql<string>`left("entries"."body", 200)`.as('body_preview'),
        sql<string>`"users"."display_name"`.as('author_display_name'),
        sql<string>`to_char("entries"."deleted_at" at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')`.as(
          'deleted_at_text',
        ),
        sql<string>`to_char("entries"."purge_after" at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')`.as(
          'purge_after_text',
        ),
      ])
      .where('entries.notebook_id', '=', notebookId)
      .where('entries.author_user_id', '=', userId)
      .where('entries.deleted_at', 'is not', null)
      .where(sql<boolean>`"entries"."purge_after" > now()`)
      .where(this.writableNotebookCondition(userId));

    if (cursor !== null) {
      builder = builder.where(
        sql<boolean>`("entries"."deleted_at", "entries"."id") < (${cursor.deletedAt}::timestamptz, ${cursor.id}::uuid)`,
      );
    }

    return builder
      .orderBy('entries.deleted_at', 'desc')
      .orderBy('entries.id', 'desc')
      .limit(limit + 1)
      .execute();
  }

  private async run<T>(operation: () => Promise<T>): Promise<T> {
    try {
      return await operation();
    } catch (error) {
      rethrowDependencyError(error);
    }
  }
}

function toEntrySummary(row: ActiveEntryRow, userId: string): EntrySummary {
  return {
    notebookId: row.notebook_id,
    isAuthor: row.author_user_id === userId,
    authorDisplayName: row.author_display_name,
    id: row.id,
    recordDate: row.record_date,
    title: row.title,
    bodyPreview: row.body_preview,
    media: [],
    version: row.version,
    createdAt: row.created_at.toISOString(),
    updatedAt: row.updated_at.toISOString(),
  };
}

function toDeletedEntrySummary(
  row: DeletedEntryRow,
  userId: string,
): DeletedEntrySummary {
  return {
    ...toEntrySummary(row, userId),
    deletedAt: row.deleted_at_text,
    purgeAfter: row.purge_after_text,
  };
}

function toOfflineEntry(row: OfflineEntryRow, userId: string): OfflineEntry {
  return {
    id: row.id,
    notebookId: row.notebook_id,
    recordDate: row.record_date,
    title: row.title,
    body: row.body,
    version: row.version,
    createdAt: row.created_at.toISOString(),
    updatedAt: row.updated_at.toISOString(),
    isAuthor: row.author_user_id === userId,
  };
}

function toEntry(row: EntryDetailRow, userId: string): Entry {
  return {
    notebookId: row.notebook_id,
    isAuthor: row.author_user_id === userId,
    authorDisplayName: row.author_display_name,
    id: row.id,
    recordDate: row.record_date,
    title: row.title,
    body: row.body,
    media: [],
    version: row.version,
    createdAt: row.created_at.toISOString(),
    updatedAt: row.updated_at.toISOString(),
  };
}
