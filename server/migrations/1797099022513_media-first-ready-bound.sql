-- Up Migration

-- 媒体首次就绪与首次绑定时间。两列只在事件第一次发生时写入，之后不得重置：
-- first_ready_at 记录媒体第一次进入 READY 的服务端时间；first_bound_at 记录
-- 媒体第一次被 entry_media 引用的时间。重新处理、缩略图变化、解绑后重新绑定
-- 都不更新已有值。
--
-- 两列可空。迁移前的旧行历史时间未知，保持 NULL，不用 updated_at、迁移执行时间
-- 或其他近似值回填。清理和配额逻辑遇到 NULL 不得据此判定到期、释放或删除。
--
-- 非空值的顺序由约束保证：两个时间都不早于 created_at；两者都非空时
-- first_ready_at <= first_bound_at。旧行可能只有 first_bound_at 已知（迁移后首次绑定），
-- 因此不要求 first_bound_at 非空时 first_ready_at 也必须非空。
ALTER TABLE media
  ADD COLUMN first_ready_at timestamptz,
  ADD COLUMN first_bound_at timestamptz;

ALTER TABLE media
  ADD CONSTRAINT media_first_times_check
  CHECK (
    (first_ready_at IS NULL OR first_ready_at >= created_at)
    AND (first_bound_at IS NULL OR first_bound_at >= created_at)
    AND (first_ready_at IS NULL OR first_bound_at IS NULL
      OR first_ready_at <= first_bound_at)
  );

-- Down Migration

-- 回滚前停止服务端与 worker 写入并备份目标库。回滚只移除本迁移新增的约束和两列，
-- 不修改 schema.sql、历史迁移、旧行或其他媒体数据；已记录的首次就绪/绑定时间会丢失。
ALTER TABLE media DROP CONSTRAINT media_first_times_check;
ALTER TABLE media
  DROP COLUMN first_bound_at,
  DROP COLUMN first_ready_at;
