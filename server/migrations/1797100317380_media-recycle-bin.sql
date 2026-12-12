-- Up Migration

-- 附件回收站当前条目：每个媒体至多一行，只在编辑移除最后一个引用后写入，
-- 恢复或物理清理时删除。id 由应用生成 UUID v4，不使用数据库默认值。
--
-- 只保存回收站自身状态。上传人、原始字节数、类型、MIME、显示名、尺寸和
-- 缩略图状态一律从 media 读取，不复制；签名 URL 不入库。notebook_id 与
-- media_id 的组合外键指向 media(notebook_id,id)，保证媒体与条目同本。
--
-- original_entry_id 只留存来源 UUID，不设外键：原日记到期物理清理后条目仍需
-- 保留，恢复时按原日记不存在返回 404，不能因外键丢失来源或阻止日记清理。
-- 原日记与媒体同本、以及该媒体已无 entry_media 引用这两个条件无法由单表约束
-- 表达，由未来写入事务在插入前校验。
--
-- removed_at 使用 timestamptz。到期时间由 removed_at + interval '720 hours'
-- （30×24 小时）推算，不新增 expires_at、状态或媒体元数据列。
CREATE TABLE media_recycle_bin (
  id uuid PRIMARY KEY,
  notebook_id uuid NOT NULL,
  media_id uuid NOT NULL UNIQUE,
  original_entry_id uuid NOT NULL,
  removed_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (notebook_id, media_id)
    REFERENCES media(notebook_id, id) ON DELETE RESTRICT
);

-- 列表按移入时间和 ID 倒序；到期清理也按 removed_at 扫描。复合索引同时支持
-- 两列的排序和范围条件。按上传人过滤仍通过 media 联结，不在本表复制上传人。
CREATE INDEX media_recycle_bin_removed_idx
  ON media_recycle_bin(removed_at DESC, id DESC);

-- Down Migration

-- 回滚前停止服务端与 worker 写入并备份目标库。回滚会删除本表及全部当前
-- 回收站条目；已移入的附件不再有回收站记录，media 行和对象不因本迁移直接
-- 修改，但此后不能按原条目恢复。
DROP TABLE media_recycle_bin;
