-- Up Migration

-- 编辑移除附件触发回收站配额不足时的确认挑战。记录应用生成的 UUID v4 主键，
-- 只保存原编辑摘要、原版本、首次请求幂等键与受阻附件快照；确认令牌由
-- 服务端密钥从挑战 ID 派生，不在数据库保存令牌明文或签名 URL。
-- 令牌 15 分钟内有效，确认成功后写 used_at 失效；挑战摘要保留 24 小时用于
-- 同键同请求重放或拒绝同键不同请求。
CREATE TABLE entry_media_recycle_confirmations (
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  notebook_id uuid NOT NULL,
  entry_id uuid NOT NULL,
  entry_version integer NOT NULL CHECK(entry_version >= 1),
  edit_hash text NOT NULL CHECK(char_length(edit_hash) BETWEEN 32 AND 128),
  request_hash text NOT NULL CHECK(char_length(request_hash) BETWEEN 32 AND 128),
  idempotency_key varchar(128) NOT NULL CHECK(char_length(idempotency_key) BETWEEN 16 AND 128),
  blocked_attachments jsonb NOT NULL
    CHECK(jsonb_typeof(blocked_attachments) = 'array'
      AND jsonb_array_length(blocked_attachments) BETWEEN 1 AND 20),
  used_bytes bigint NOT NULL CHECK(used_bytes >= 0),
  remaining_bytes bigint NOT NULL CHECK(remaining_bytes >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  retain_until timestamptz NOT NULL,
  used_at timestamptz,
  FOREIGN KEY (notebook_id, entry_id)
    REFERENCES entries(notebook_id, id) ON DELETE CASCADE,
  CHECK(expires_at > created_at),
  CHECK(retain_until >= expires_at)
);

-- 首次 413 按用户与幂等键查找仍保留的挑战；到期扫描使用 retain_until。
CREATE INDEX entry_media_recycle_confirmations_key_idx
  ON entry_media_recycle_confirmations(user_id, idempotency_key, retain_until DESC);
CREATE INDEX entry_media_recycle_confirmations_retain_idx
  ON entry_media_recycle_confirmations(retain_until);

-- Down Migration

-- 回滚前停止服务端写入并做可恢复备份。回滚会删除全部确认挑战；
-- 已发出的确认令牌随之失效，原日记与媒体关联/回收站记录不因本迁移改变。
DROP TABLE entry_media_recycle_confirmations;
