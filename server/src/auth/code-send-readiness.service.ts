import { Injectable } from '@nestjs/common';
import { sql } from 'kysely';
import { PinoLogger } from 'nestjs-pino';
import { ApiError, serviceUnavailable } from '../common/api-error';
import { readBase64Key } from '../common/keys';
import { DatabaseService } from '../database/database.service';

interface ReadinessRow {
  users_ready: boolean;
  codes_ready: boolean;
  outbox_ready: boolean;
  jobs_ready: boolean;
}

@Injectable()
export class CodeSendReadinessService {
  constructor(
    private readonly database: DatabaseService,
    private readonly logger: PinoLogger,
  ) {
    this.logger.setContext(CodeSendReadinessService.name);
  }

  async assertReady(): Promise<void> {
    try {
      readBase64Key('EMAIL_ENCRYPTION_KEY_BASE64', 32);
      readBase64Key('VERIFICATION_CODE_HMAC_KEY_BASE64', 32);
      readBase64Key('RATE_LIMIT_HMAC_KEY_BASE64', 32);

      // Required privileges are checked one by one because PostgreSQL treats
      // a comma-separated privilege string as OR, not AND.
      // users: SELECT; verification_codes: SELECT (RETURNING), INSERT, UPDATE;
      // email_outbox: SELECT (supersede join), INSERT;
      // jobs: SELECT (supersede/claim filters), INSERT, UPDATE.
      const result = await sql<ReadinessRow>`
        SELECT
          (
            to_regclass('public.users') IS NOT NULL
            AND (
              SELECT count(*)
              FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'users'
                AND column_name IN ('id', 'email_normalized')
            ) = 2
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.users'), 'SELECT'),
              false
            )
          ) AS users_ready,
          (
            to_regclass('public.verification_codes') IS NOT NULL
            AND (
              SELECT count(*)
              FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'verification_codes'
                AND column_name IN (
                  'id', 'email_normalized', 'purpose', 'code_hmac',
                  'attempts', 'expires_at', 'consumed_at', 'created_at'
                )
            ) = 8
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.verification_codes'), 'SELECT'),
              false
            )
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.verification_codes'), 'INSERT'),
              false
            )
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.verification_codes'), 'UPDATE'),
              false
            )
          ) AS codes_ready,
          (
            to_regclass('public.email_outbox') IS NOT NULL
            AND (
              SELECT count(*)
              FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'email_outbox'
                AND column_name IN ('id', 'challenge_id', 'envelope', 'created_at')
            ) = 4
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.email_outbox'), 'SELECT'),
              false
            )
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.email_outbox'), 'INSERT'),
              false
            )
          ) AS outbox_ready,
          (
            to_regclass('public.jobs') IS NOT NULL
            AND (
              SELECT count(*)
              FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'jobs'
                AND column_name IN (
                  'id', 'user_id', 'media_id', 'export_id', 'email_outbox_id',
                  'kind', 'status', 'attempts', 'run_after', 'locked_until',
                  'last_error_code', 'created_at'
                )
            ) = 12
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.jobs'), 'SELECT'),
              false
            )
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.jobs'), 'INSERT'),
              false
            )
            AND COALESCE(
              has_table_privilege(current_user, to_regclass('public.jobs'), 'UPDATE'),
              false
            )
            AND EXISTS (
              SELECT 1
              FROM information_schema.columns
              WHERE table_schema = 'public'
                AND table_name = 'jobs'
                AND column_name = 'email_outbox_id'
            )
            AND EXISTS (
              SELECT 1
              FROM pg_constraint
              WHERE conrelid = to_regclass('public.jobs')
                AND conname = 'jobs_kind_check'
                AND pg_get_constraintdef(oid) LIKE '%SEND_EMAIL%'
            )
            AND EXISTS (
              SELECT 1
              FROM pg_constraint
              WHERE conrelid = to_regclass('public.jobs')
                AND conname = 'jobs_check'
                AND pg_get_constraintdef(oid) LIKE '%SEND_EMAIL%'
            )
            AND to_regclass('public.jobs_email_outbox_active_unique') IS NOT NULL
          ) AS jobs_ready
      `.execute(this.database.db);

      const readiness = result.rows[0];
      if (
        !readiness ||
        !readiness.users_ready ||
        !readiness.codes_ready ||
        !readiness.outbox_ready ||
        !readiness.jobs_ready
      ) {
        this.logger.warn({ readiness: readiness ?? null }, 'auth code send readiness failed');
        throw serviceUnavailable();
      }
    } catch (error) {
      if (error instanceof ApiError) {
        throw error;
      }
      this.logger.warn(
        { errorName: error instanceof Error ? error.name : typeof error },
        'auth code send readiness failed',
      );
      throw serviceUnavailable();
    }
  }
}
