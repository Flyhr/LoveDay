-- Up Migration

-- 媒体处理新增两类独立重试任务：THUMBNAIL_MEDIA 生成正式图片的缩略图，
-- CLEANUP_QUARANTINE 清理媒体上传隔离区中的原件。两者都绑定 media_id，
-- 与 VALIDATE_MEDIA 使用相同的关联约束，不能携带 user_id、export_id 或
-- email_outbox_id。
--
-- 本迁移只扩展 jobs.kind 与 jobs_check，保留 M1 邮件发件箱迁移后的五种
-- 任务和 SEND_EMAIL 的 email_outbox_id 限制。media 表、schema.sql、历史迁移
-- 和索引均不变；jobs_poll_idx、jobs_media_active_unique 与
-- jobs_email_outbox_active_unique 继续沿用。
--
-- 约束名取自当前基线在 PostgreSQL 中的默认命名；名称或现有定义不符时本迁移
-- 应失败回滚，不能静默跳过已有约束。
ALTER TABLE jobs DROP CONSTRAINT jobs_kind_check;
ALTER TABLE jobs ADD CONSTRAINT jobs_kind_check
  CHECK (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA','EXPORT_ACCOUNT','DELETE_ACCOUNT','SEND_EMAIL','THUMBNAIL_MEDIA','CLEANUP_QUARANTINE'));

ALTER TABLE jobs DROP CONSTRAINT jobs_check;
ALTER TABLE jobs ADD CONSTRAINT jobs_check
  CHECK(
   (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA','THUMBNAIL_MEDIA','CLEANUP_QUARANTINE') AND media_id IS NOT NULL AND user_id IS NULL AND export_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='EXPORT_ACCOUNT' AND export_id IS NOT NULL AND user_id IS NULL AND media_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='DELETE_ACCOUNT' AND user_id IS NOT NULL AND media_id IS NULL AND export_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='SEND_EMAIL' AND email_outbox_id IS NOT NULL AND user_id IS NULL AND media_id IS NULL AND export_id IS NULL)
  );

-- Down Migration

-- 回滚前必须停止服务端与 worker 写入，并对目标库做可恢复备份。
-- 本迁移不自动删除任何作业。只要仍有 THUMBNAIL_MEDIA 或 CLEANUP_QUARANTINE
-- 记录，就明确拒绝回滚并保持约束与数据不变；操作者需在停写和备份后人工处理
-- 这些记录，再重试 down。
LOCK TABLE jobs IN ACCESS EXCLUSIVE MODE;

DO $$
DECLARE
  blocked_jobs bigint;
BEGIN
  SELECT count(*) INTO blocked_jobs
  FROM jobs
  WHERE kind IN ('THUMBNAIL_MEDIA','CLEANUP_QUARANTINE');

  IF blocked_jobs > 0 THEN
    RAISE EXCEPTION '回滚已拒绝：jobs 仍有 % 条 THUMBNAIL_MEDIA 或 CLEANUP_QUARANTINE 记录。请先停止服务端与 worker 写入、完成可恢复备份并人工处理这些记录后再重试；本迁移不会删除任何作业记录。', blocked_jobs;
  END IF;
END
$$;

ALTER TABLE jobs DROP CONSTRAINT jobs_check;
ALTER TABLE jobs DROP CONSTRAINT jobs_kind_check;

ALTER TABLE jobs ADD CONSTRAINT jobs_kind_check
  CHECK (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA','EXPORT_ACCOUNT','DELETE_ACCOUNT','SEND_EMAIL'));
ALTER TABLE jobs ADD CONSTRAINT jobs_check
  CHECK(
   (kind IN ('VALIDATE_MEDIA','DELETE_MEDIA') AND media_id IS NOT NULL AND user_id IS NULL AND export_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='EXPORT_ACCOUNT' AND export_id IS NOT NULL AND user_id IS NULL AND media_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='DELETE_ACCOUNT' AND user_id IS NOT NULL AND media_id IS NULL AND export_id IS NULL AND email_outbox_id IS NULL)
   OR (kind='SEND_EMAIL' AND email_outbox_id IS NOT NULL AND user_id IS NULL AND media_id IS NULL AND export_id IS NULL)
  );
