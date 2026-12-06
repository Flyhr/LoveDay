-- Up Migration

-- 加密邮件发件箱：每行对应一个验证码挑战。
-- id 由应用生成 UUID v4；envelope 是包含收件地址、验证码和渲染所需字段的
-- 认证加密信封（nonce/tag 与密文一起保存），不另存明文邮箱或验证码。
-- 作业状态、租约、重试和轮询沿用 jobs，不建第二套调度表。
CREATE TABLE email_outbox (
  id uuid PRIMARY KEY,
  challenge_id uuid NOT NULL UNIQUE REFERENCES verification_codes(id) ON DELETE CASCADE,
  envelope bytea NOT NULL CHECK (octet_length(envelope) > 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE jobs
  ADD COLUMN email_outbox_id uuid REFERENCES email_outbox(id) ON DELETE CASCADE;

-- 约束名取自 schema.sql 在 PostgreSQL 中的默认命名；名称不符时本迁移应失败回滚，
-- 不能静默跳过已有约束。
ALTER TABLE jobs DROP CONSTRAINT jobs_kind_check;
ALTER TABLE jobs ADD CONSTRAINT jobs_kind_check
  CHECK (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA','EXPORT_ACCOUNT','DELETE_ACCOUNT','SEND_EMAIL'));

ALTER TABLE jobs DROP CONSTRAINT jobs_check;
ALTER TABLE jobs ADD CONSTRAINT jobs_check
  CHECK(
   (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA') AND media_id IS NOT NULL AND user_id IS NULL AND export_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='EXPORT_ACCOUNT' AND export_id IS NOT NULL AND user_id IS NULL AND media_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='DELETE_ACCOUNT' AND user_id IS NOT NULL AND media_id IS NULL AND export_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='SEND_EMAIL' AND email_outbox_id IS NOT NULL AND user_id IS NULL AND media_id IS NULL AND export_id IS NULL)
  );

-- 一个发件箱同时只允许一个待处理或运行中的邮件作业；失败后可按既有重试流程再入队。
CREATE UNIQUE INDEX jobs_email_outbox_active_unique
  ON jobs(email_outbox_id)
  WHERE email_outbox_id IS NOT NULL AND status IN ('PENDING','RUNNING');

-- Down Migration

-- 回滚前停止服务端与 worker，确认没有运行中的邮件租约并备份目标库。
-- SEND_EMAIL 作业无法保留在恢复后的四种 kind 约束下，因此这里连同已发送记录一并删除；
-- 未投递的密文随后随 email_outbox 删除，回滚后不能重试这些邮件，已发送邮件无法撤回。
ALTER TABLE jobs DROP CONSTRAINT jobs_check;
ALTER TABLE jobs DROP CONSTRAINT jobs_kind_check;

DELETE FROM jobs WHERE kind = 'SEND_EMAIL';

ALTER TABLE jobs DROP COLUMN email_outbox_id;

ALTER TABLE jobs ADD CONSTRAINT jobs_kind_check
  CHECK (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA','EXPORT_ACCOUNT','DELETE_ACCOUNT'));
ALTER TABLE jobs ADD CONSTRAINT jobs_check
  CHECK(
   (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA') AND media_id IS NOT NULL AND user_id IS NULL AND export_id IS NULL)
   OR (kind='EXPORT_ACCOUNT' AND export_id IS NOT NULL AND user_id IS NULL AND media_id IS NULL)
   OR (kind='DELETE_ACCOUNT' AND user_id IS NOT NULL AND media_id IS NULL AND export_id IS NULL)
  );

DROP TABLE email_outbox;
