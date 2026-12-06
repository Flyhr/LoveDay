export type VerificationPurpose =
  | 'REGISTER'
  | 'RESET_PASSWORD'
  | 'DELETE_ACCOUNT';

export type JobKind =
  | 'VALIDATE_MEDIA'
  | 'DELETE_MEDIA'
  | 'EXPORT_ACCOUNT'
  | 'DELETE_ACCOUNT'
  | 'SEND_EMAIL';

export type JobStatus = 'PENDING' | 'RUNNING' | 'DONE' | 'FAILED';

export interface UsersTable {
  id: string;
  email_normalized: string;
  password_hash: string;
  display_name: string;
  version: number;
  deletion_requested_at: Date | null;
  created_at: Date;
  updated_at: Date;
}

export interface VerificationCodesTable {
  id: string;
  email_normalized: string;
  purpose: VerificationPurpose;
  code_hmac: string;
  attempts: number;
  expires_at: Date;
  consumed_at: Date | null;
  created_at: Date;
}

export interface EmailOutboxTable {
  id: string;
  challenge_id: string;
  envelope: Buffer;
  created_at: Date;
}

export interface JobsTable {
  id: string;
  user_id: string | null;
  media_id: string | null;
  export_id: string | null;
  email_outbox_id: string | null;
  kind: JobKind;
  status: JobStatus;
  attempts: number;
  run_after: Date;
  locked_until: Date | null;
  last_error_code: string | null;
  created_at: Date;
}

export interface Database {
  users: UsersTable;
  verification_codes: VerificationCodesTable;
  email_outbox: EmailOutboxTable;
  jobs: JobsTable;
}
