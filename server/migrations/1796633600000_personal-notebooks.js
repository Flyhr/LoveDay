// 向前补建个人本。仅处理尚未有个人本、且未请求注销的账号；已有本
// 的 ID、版本和归档状态保持不变。
//
// 该迁移可以重复执行：NOT EXISTS 跳过已有个人本的账号，
// ON CONFLICT (owner_user_id) 抵抗补建与并发注册交错产生的重复。
// UUID v4 由应用生成并通过参数传入，不使用数据库扩展或 gen_random_uuid()。
//
// 部署时序：先切换到会在注册事务中创建个人本的新版本，或暂停旧版注册，
// 再执行本迁移；不要让旧版本在补建完成后继续接受注册，否则这些账号会缺少个人本。
//
// 回滚：不删除任何个人本或日记。本迁移只补建缺失行，回滚保留已补建数据。

const { randomUUID } = require('node:crypto');

const up = async (pgm) => {
  const { rows } = await pgm.db.query(
    `SELECT users.id
       FROM users
      WHERE users.deletion_requested_at IS NULL
        AND NOT EXISTS (
          SELECT 1
            FROM notebooks
           WHERE notebooks.owner_user_id = users.id
        )
      ORDER BY users.created_at, users.id`,
  );

  for (const row of rows) {
    await pgm.db.query(
      `INSERT INTO notebooks (id, kind, owner_user_id, version, created_at, archived_at)
       VALUES ($1, 'PERSONAL', $2, 1, now(), NULL)
       ON CONFLICT (owner_user_id) DO NOTHING`,
      [randomUUID(), row.id],
    );
  }
};

const down = async () => {
  // 个人本可能已经包含日记或其他关联数据，回滚不能删除它们。
};

module.exports = { up, down };
