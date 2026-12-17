export type VerificationPurpose =
  | 'REGISTER'
  | 'RESET_PASSWORD'
  | 'DELETE_ACCOUNT';

export type JobKind =
  | 'VALIDATE_MEDIA'
  | 'DELETE_MEDIA'
  | 'EXPORT_ACCOUNT'
  | 'DELETE_ACCOUNT'
  | 'SEND_EMAIL'
  | 'THUMBNAIL_MEDIA'
  | 'CLEANUP_QUARANTINE';

export type JobStatus = 'PENDING' | 'RUNNING' | 'DONE' | 'FAILED';

export type NotebookKind = 'PERSONAL' | 'COUPLE';

export interface NotebooksTable {
  id: string;
  kind: NotebookKind;
  owner_user_id: string | null;
  version: number;
  created_at: Date;
  archived_at: Date | null;
}

export interface NotebookMembersTable {
  notebook_id: string;
  user_id: string;
  joined_at: Date;
}

export interface CoupleInvitationsTable {
  id: string;
  inviter_user_id: string;
  code_hash: string;
  expires_at: Date;
  consumed_at: Date | null;
  created_at: Date;
}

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

export interface EntriesTable {
  id: string;
  notebook_id: string;
  author_user_id: string | null;
  record_date: string;
  title: string;
  body: string;
  version: number;
  created_at: Date;
  updated_at: Date;
  deleted_at: Date | null;
  purge_after: Date | null;
}

export interface MediaTable {
  id: string;
  notebook_id: string;
  uploader_user_id: string | null;
  kind: 'IMAGE' | 'AUDIO' | 'VIDEO' | 'FILE';
  mime_type: string;
  size_bytes: string;
  display_name: string | null;
  object_key: string;
  thumbnail_key: string | null;
  checksum_sha256: Buffer;
  width: number | null;
  height: number | null;
  duration_ms: number | null;
  thumb_status: 'PENDING' | 'READY' | 'FAILED' | 'NOT_APPLICABLE';
  thumb_failure_code: string | null;
  status: 'RESERVED' | 'PROCESSING' | 'READY' | 'FAILED' | 'DELETING' | 'DELETED';
  failure_code: string | null;
  version: number;
  created_at: Date;
  updated_at: Date;
  first_ready_at: Date | null;
  first_bound_at: Date | null;
}

export interface EntryMediaTable {
  notebook_id: string;
  entry_id: string;
  media_id: string;
  position: number;
}

export interface MediaRecycleBinTable {
  id: string;
  notebook_id: string;
  media_id: string;
  original_entry_id: string;
  removed_at: Date;
}

export interface EntryMediaRecycleConfirmationsTable {
  id: string;
  user_id: string;
  notebook_id: string;
  entry_id: string;
  entry_version: number;
  edit_hash: string;
  request_hash: string;
  idempotency_key: string;
  blocked_attachments: unknown;
  used_bytes: string;
  remaining_bytes: string;
  created_at: Date;
  expires_at: Date;
  retain_until: Date;
  used_at: Date | null;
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

export interface SessionsTable {
  id: string;
  user_id: string;
  family_id: string;
  refresh_hash: string;
  expires_at: Date;
  absolute_expires_at: Date;
  revoked_at: Date | null;
  rotated_at: Date | null;
  created_at: Date;
}

export interface RegistrationIdempotencyTable {
  challenge_id: string;
  key: string;
  request_hmac: Buffer;
  session_id: string;
  response_ciphertext: Buffer;
  expires_at: Date;
  created_at: Date;
}

export interface IdempotencyKeysTable {
  user_id: string;
  key: string;
  request_hash: string;
  response_status: number | null;
  response_body: unknown;
  expires_at: Date;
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
  sessions: SessionsTable;
  notebooks: NotebooksTable;
  notebook_members: NotebookMembersTable;
  couple_invitations: CoupleInvitationsTable;
  entries: EntriesTable;
  media: MediaTable;
  entry_media: EntryMediaTable;
  media_recycle_bin: MediaRecycleBinTable;
  entry_media_recycle_confirmations: EntryMediaRecycleConfirmationsTable;
  idempotency_keys: IdempotencyKeysTable;
  registration_idempotency: RegistrationIdempotencyTable;
  email_outbox: EmailOutboxTable;
  jobs: JobsTable;
}
