BEGIN;
CREATE TABLE users (
 id uuid PRIMARY KEY, email_normalized varchar(254) NOT NULL UNIQUE,
 password_hash text NOT NULL, display_name varchar(80) NOT NULL DEFAULT '',
 version integer NOT NULL DEFAULT 1 CHECK(version>=1),
 deletion_requested_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE verification_codes (
 id uuid PRIMARY KEY, email_normalized varchar(254) NOT NULL,
 purpose text NOT NULL CHECK(purpose IN ('REGISTER','RESET_PASSWORD','DELETE_ACCOUNT')),
 code_hmac text NOT NULL, attempts integer NOT NULL DEFAULT 0 CHECK(attempts BETWEEN 0 AND 5),
 expires_at timestamptz NOT NULL, consumed_at timestamptz, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX codes_email_purpose_idx ON verification_codes(email_normalized,purpose,created_at DESC);
CREATE TABLE sessions (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 family_id uuid NOT NULL, refresh_hash text NOT NULL UNIQUE,
 expires_at timestamptz NOT NULL, absolute_expires_at timestamptz NOT NULL,
 revoked_at timestamptz, rotated_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX sessions_family_idx ON sessions(family_id);
CREATE INDEX sessions_user_idx ON sessions(user_id);
CREATE INDEX sessions_absolute_idx ON sessions(absolute_expires_at);
CREATE TABLE notebooks (
 id uuid PRIMARY KEY,
 kind text NOT NULL CHECK(kind IN ('PERSONAL','COUPLE')),
 owner_user_id uuid UNIQUE REFERENCES users(id) ON DELETE RESTRICT,
 version integer NOT NULL DEFAULT 1 CHECK(version>=1),
 created_at timestamptz NOT NULL DEFAULT now(), archived_at timestamptz,
 CHECK((kind='PERSONAL' AND owner_user_id IS NOT NULL AND archived_at IS NULL)
    OR (kind='COUPLE' AND owner_user_id IS NULL))
);
CREATE TABLE notebook_members (
 notebook_id uuid NOT NULL REFERENCES notebooks(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 joined_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(notebook_id,user_id)
);
CREATE INDEX notebook_members_user_idx ON notebook_members(user_id,notebook_id);
CREATE TABLE couple_invitations (
 id uuid PRIMARY KEY, inviter_user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 code_hash text NOT NULL UNIQUE,
 expires_at timestamptz NOT NULL, consumed_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE entries (
 id uuid PRIMARY KEY, notebook_id uuid NOT NULL REFERENCES notebooks(id) ON DELETE RESTRICT,
 author_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
 record_date date NOT NULL, title varchar(120) NOT NULL DEFAULT '', body text NOT NULL DEFAULT '' CHECK(char_length(body)<=20000),
 version integer NOT NULL DEFAULT 1 CHECK(version>=1),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), deleted_at timestamptz,
 purge_after timestamptz,
 UNIQUE(notebook_id,id),
 CHECK((deleted_at IS NULL) = (purge_after IS NULL))
);
CREATE INDEX entries_timeline_idx ON entries(notebook_id,record_date DESC,id DESC) WHERE deleted_at IS NULL;
CREATE INDEX entries_author_idx ON entries(author_user_id);
CREATE INDEX entries_purge_idx ON entries(purge_after) WHERE deleted_at IS NOT NULL;
CREATE TABLE media (
 id uuid PRIMARY KEY, notebook_id uuid NOT NULL REFERENCES notebooks(id) ON DELETE RESTRICT,
 uploader_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
 kind text NOT NULL CHECK(kind IN ('IMAGE','AUDIO','VIDEO','FILE')),
 mime_type varchar(100) NOT NULL, size_bytes bigint NOT NULL CHECK(size_bytes>0),
 display_name varchar(255),
 object_key text NOT NULL UNIQUE, checksum_sha256 bytea NOT NULL CHECK(octet_length(checksum_sha256)=32),
 width integer CHECK(width IS NULL OR width > 0),
 height integer CHECK(height IS NULL OR height > 0),
 duration_ms integer CHECK(duration_ms IS NULL OR duration_ms >= 0),
 thumbnail_key text UNIQUE,
 thumb_status text NOT NULL DEFAULT 'PENDING' CHECK(thumb_status IN ('PENDING','READY','FAILED','NOT_APPLICABLE')),
 thumb_failure_code text,
 status text NOT NULL CHECK(status IN ('RESERVED','PROCESSING','READY','FAILED','DELETING','DELETED')),
 failure_code text,
 version integer NOT NULL DEFAULT 1 CHECK(version>=1),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(notebook_id,id),
 CHECK((kind IN ('IMAGE','FILE') AND size_bytes<=20971520)
    OR (kind='AUDIO' AND size_bytes<=52428800)
    OR (kind='VIDEO' AND size_bytes<=209715200)),
 CHECK((kind='FILE' AND display_name IS NOT NULL AND btrim(display_name)<>'')
    OR (kind<>'FILE' AND display_name IS NULL)),
 CHECK(kind<>'FILE' OR (thumb_status='NOT_APPLICABLE' AND thumbnail_key IS NULL
    AND thumb_failure_code IS NULL AND width IS NULL AND height IS NULL AND duration_ms IS NULL))
);
CREATE INDEX media_quota_idx ON media(uploader_user_id,status);
CREATE TABLE entry_media (
 notebook_id uuid NOT NULL, entry_id uuid NOT NULL, media_id uuid NOT NULL,
 position smallint NOT NULL CHECK(position BETWEEN 0 AND 19),
 PRIMARY KEY(entry_id,media_id), UNIQUE(entry_id,position),
 FOREIGN KEY(notebook_id,entry_id) REFERENCES entries(notebook_id,id) ON DELETE CASCADE,
 FOREIGN KEY(notebook_id,media_id) REFERENCES media(notebook_id,id) ON DELETE RESTRICT
);
CREATE INDEX entry_media_media_idx ON entry_media(notebook_id,media_id);
CREATE TABLE idempotency_keys (
 user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE, key varchar(128) NOT NULL,
 request_hash text NOT NULL, response_status integer, response_body jsonb,
 expires_at timestamptz NOT NULL, PRIMARY KEY(user_id,key)
);
-- 未认证注册使用独立重放记录，不能复用上面以 user_id 为作用域的表。
-- request_hmac 为服务端密钥计算的请求摘要；response_ciphertext 为认证加密信封
-- （nonce/tag 与密文一起保存），明文仅为原 201 TokenPair。不得保存密码、验证码或令牌明文。
CREATE TABLE registration_idempotency (
 challenge_id uuid NOT NULL REFERENCES verification_codes(id) ON DELETE CASCADE,
 key varchar(128) NOT NULL CHECK(char_length(key) BETWEEN 16 AND 128),
 request_hmac bytea NOT NULL CHECK(octet_length(request_hmac)=32),
 session_id uuid NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
 response_ciphertext bytea NOT NULL CHECK(octet_length(response_ciphertext)>0),
 expires_at timestamptz NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(challenge_id,key),
 CHECK(expires_at>created_at)
);
CREATE INDEX registration_idempotency_expires_idx ON registration_idempotency(expires_at);
CREATE TABLE account_exports (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 status text NOT NULL DEFAULT 'PENDING' CHECK(status IN ('PENDING','READY','FAILED')),
 manifest jsonb NOT NULL CHECK(jsonb_typeof(manifest)='object'),
 object_key text UNIQUE, expires_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(status<>'READY' OR (object_key IS NOT NULL AND expires_at IS NOT NULL))
);
CREATE INDEX account_exports_user_idx ON account_exports(user_id);
CREATE TABLE jobs (
 id uuid PRIMARY KEY, user_id uuid REFERENCES users(id) ON DELETE CASCADE,
 media_id uuid REFERENCES media(id) ON DELETE CASCADE,
 export_id uuid REFERENCES account_exports(id) ON DELETE CASCADE,
 kind text NOT NULL CHECK(kind IN ('VALIDATE_MEDIA','DELETE_MEDIA','EXPORT_ACCOUNT','DELETE_ACCOUNT')),
 status text NOT NULL DEFAULT 'PENDING' CHECK(status IN ('PENDING','RUNNING','DONE','FAILED')),
 attempts integer NOT NULL DEFAULT 0 CHECK(attempts>=0),
 run_after timestamptz NOT NULL DEFAULT now(), locked_until timestamptz, last_error_code text,
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(
  (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA') AND media_id IS NOT NULL AND user_id IS NULL AND export_id IS NULL)
  OR (kind='EXPORT_ACCOUNT' AND export_id IS NOT NULL AND user_id IS NULL AND media_id IS NULL)
  OR (kind='DELETE_ACCOUNT' AND user_id IS NOT NULL AND media_id IS NULL AND export_id IS NULL)
 )
);
CREATE INDEX jobs_poll_idx ON jobs(status,run_after);
CREATE UNIQUE INDEX jobs_media_active_unique ON jobs(media_id,kind) WHERE media_id IS NOT NULL AND status IN ('PENDING','RUNNING');
-- Worker uses FOR UPDATE SKIP LOCKED and lease recovery. No destructive migration here.
-- Version: users/notebooks/media use integer version>=1. Successful writes and relevant
-- media worker status/thumbnail changes increment it in the same transaction; stale requests
-- fail with VERSION_CONFLICT. Notebook archive with the current version is a no-op.
-- Registration replay rows expire no later than the original challenge; tokens are never
-- replayed after the challenge expires or the referenced session is revoked/rotated/invalid.
-- Tombstone: DELETE /entries sets deleted_at=now(), purge_after=now()+30d; entry_media and
-- media rows are kept during the window (quota is NOT released). A purge task removes
-- entry_media, then deletes unreferenced media and releases quota after purge_after.
-- Refresh expiry (2026-12-11): sessions.expires_at is authoritative and rolls to now()+30d
-- at registration/login and on every successful rotation. absolute_expires_at is written
-- with the same value only for older rows, older service versions and rollback compatibility.
-- Reject sessions with expires_at<=now before rotation; replay of revoked/rotated tokens
-- revokes the family. No structural migration is required.
COMMIT;
