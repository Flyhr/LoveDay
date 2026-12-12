import { Injectable } from '@nestjs/common';
import {
  createHmac,
  hkdfSync,
  randomBytes,
  randomUUID,
} from 'node:crypto';
import { sql } from 'kysely';
import { PinoLogger } from 'nestjs-pino';
import { AccessTokenIdentity } from '../auth/access-token.service';
import { AuthRateLimitService } from '../auth/auth-rate-limit.service';
import { AuthService } from '../auth/auth.service';
import {
  activeCoupleNotebookExists,
  notFound,
} from '../common/api-error';
import { rethrowDependencyError } from '../common/database-error';
import { readBase64Key } from '../common/keys';
import { lockUsersInIdOrder } from '../common/user-locks';
import { DatabaseService } from '../database/database.service';
import { toNotebook } from '../notebooks/notebooks.mapper';
import { Notebook } from '../notebooks/notebooks.dto';
import { AcceptCoupleInvitationDto, CoupleInvitation } from './couple.dto';
import { CoupleIdempotencyService } from './couple-idempotency.service';

const INVITE_CODE_BYTES = 32;
const INVITE_CODE_HASH_INFO = 'loveday-couple-invitation-code:v1';

@Injectable()
export class CoupleService {
  constructor(
    private readonly database: DatabaseService,
    private readonly auth: AuthService,
    private readonly rateLimit: AuthRateLimitService,
    private readonly idempotency: CoupleIdempotencyService,
    private readonly logger: PinoLogger,
  ) {
    this.logger.setContext(CoupleService.name);
  }

  async createInvitation(
    authorization: string | undefined,
    idempotencyKey: string,
  ): Promise<CoupleInvitation> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);
      const requestHash = this.idempotency.requestHash(
        'create-couple-invitation',
        null,
        null,
        [],
      );

      const result = await this.database.db.transaction().execute(
        async (transaction) =>
          this.idempotency.execute(
            transaction,
            {
              userId: identity.userId,
              key: idempotencyKey,
              requestHash,
            },
            async () => {
              const inviteCode = createInviteCode();
              const invitation = await transaction
                .insertInto('couple_invitations')
                .values({
                  id: randomUUID(),
                  inviter_user_id: identity.userId,
                  code_hash: hashInviteCode(inviteCode),
                  expires_at: sql<Date>`now() + interval '24 hours'`,
                  consumed_at: null,
                  created_at: sql<Date>`now()`,
                })
                .returning('expires_at')
                .executeTakeFirstOrThrow();

              return {
                status: 201,
                body: {
                  inviteCode,
                  expiresAt: invitation.expires_at.toISOString(),
                },
              };
            },
          ),
      );

      this.logger.info(
        {
          operation: 'create-couple-invitation',
          userId: identity.userId,
          replayed: result.replayed,
        },
        result.replayed
          ? 'couple invitation replayed'
          : 'couple invitation created',
      );
      return result.value;
    });
  }

  async acceptInvitation(
    authorization: string | undefined,
    input: AcceptCoupleInvitationDto,
    idempotencyKey: string,
  ): Promise<Notebook> {
    return this.run(async () => {
      const identity = await this.authenticateAndLimit(authorization);
      const codeHash = hashInviteCode(input.inviteCode);
      const requestHash = this.idempotency.requestHash(
        'accept-couple-invitation',
        null,
        null,
        [codeHash],
      );

      const result = await this.database.db.transaction().execute(
        async (transaction) =>
          this.idempotency.execute(
            transaction,
            {
              userId: identity.userId,
              key: idempotencyKey,
              requestHash,
            },
            async () => {
              const invitation = await transaction
                .selectFrom('couple_invitations')
                .select(['id', 'inviter_user_id'])
                .where('code_hash', '=', codeHash)
                .executeTakeFirst();
              if (
                !invitation ||
                invitation.inviter_user_id === identity.userId
              ) {
                throw notFound();
              }

              const lockedUsers = await lockUsersInIdOrder(transaction, [
                invitation.inviter_user_id,
                identity.userId,
              ]);

              const lockedInvitation = await transaction
                .selectFrom('couple_invitations')
                .select(['id', 'inviter_user_id', 'consumed_at'])
                .where('id', '=', invitation.id)
                .forUpdate()
                .executeTakeFirst();
              if (
                !lockedInvitation ||
                lockedInvitation.inviter_user_id !==
                  invitation.inviter_user_id ||
                lockedInvitation.consumed_at !== null
              ) {
                throw notFound();
              }

              const expiry = await transaction
                .selectFrom('couple_invitations')
                .select(
                  sql<boolean>`"couple_invitations"."expires_at" <= clock_timestamp()`.as(
                    'expired',
                  ),
                )
                .where('id', '=', invitation.id)
                .executeTakeFirstOrThrow();
              if (expiry.expired) {
                throw notFound();
              }

              const inviter = lockedUsers.get(invitation.inviter_user_id);
              const currentUser = lockedUsers.get(identity.userId);
              if (
                inviter === undefined ||
                currentUser === undefined ||
                inviter.deletion_requested_at !== null ||
                currentUser.deletion_requested_at !== null
              ) {
                throw notFound();
              }

              const active = await transaction
                .selectFrom('notebook_members')
                .innerJoin(
                  'notebooks',
                  'notebooks.id',
                  'notebook_members.notebook_id',
                )
                .select('notebook_members.user_id')
                .where('notebook_members.user_id', 'in', [
                  invitation.inviter_user_id,
                  identity.userId,
                ])
                .where('notebooks.kind', '=', 'COUPLE')
                .where('notebooks.archived_at', 'is', null)
                .executeTakeFirst();
              if (active !== undefined) {
                throw activeCoupleNotebookExists();
              }

              const consumed = await transaction
                .updateTable('couple_invitations')
                .set({ consumed_at: sql<Date>`now()` })
                .where('id', '=', invitation.id)
                .where('consumed_at', 'is', null)
                .returning('id')
                .executeTakeFirst();
              if (consumed === undefined) {
                throw notFound();
              }

              const notebookId = randomUUID();
              const notebook = await transaction
                .insertInto('notebooks')
                .values({
                  id: notebookId,
                  kind: 'COUPLE',
                  owner_user_id: null,
                  version: 1,
                  created_at: sql<Date>`now()`,
                  archived_at: null,
                })
                .returning([
                  'id',
                  'kind',
                  'version',
                  'created_at',
                  'archived_at',
                ])
                .executeTakeFirstOrThrow();

              await transaction
                .insertInto('notebook_members')
                .values([
                  {
                    notebook_id: notebookId,
                    user_id: invitation.inviter_user_id,
                    joined_at: sql<Date>`now()`,
                  },
                  {
                    notebook_id: notebookId,
                    user_id: identity.userId,
                    joined_at: sql<Date>`now()`,
                  },
                ])
                .execute();

              return { status: 201, body: toNotebook(notebook) };
            },
          ),
      );

      this.logger.info(
        {
          operation: 'accept-couple-invitation',
          userId: identity.userId,
          notebookId: result.value.id,
          replayed: result.replayed,
        },
        result.replayed
          ? 'couple invitation acceptance replayed'
          : 'couple invitation accepted',
      );
      return result.value;
    });
  }

  private async authenticateAndLimit(
    authorization: string | undefined,
  ): Promise<AccessTokenIdentity> {
    const identity = await this.auth.authenticate(authorization);
    await this.rateLimit.consumeCouple(identity.userId);
    return identity;
  }

  private async run<T>(operation: () => Promise<T>): Promise<T> {
    try {
      return await operation();
    } catch (error) {
      rethrowDependencyError(error);
    }
  }
}

function createInviteCode(): string {
  return randomBytes(INVITE_CODE_BYTES).toString('base64url');
}

function hashInviteCode(code: string): string {
  const masterKey = readBase64Key('ACCESS_TOKEN_KEY_BASE64', 32);
  const key = Buffer.from(
    hkdfSync(
      'sha256',
      masterKey,
      Buffer.alloc(0),
      Buffer.from(INVITE_CODE_HASH_INFO, 'utf8'),
      32,
    ),
  );
  return createHmac('sha256', key).update(code, 'utf8').digest('base64url');
}
