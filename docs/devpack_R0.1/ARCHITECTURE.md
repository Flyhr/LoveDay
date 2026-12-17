# 系统架构与数据边界

## 服务端与客户端

Android 通过统一 API client 访问 `/api/v1`。NestJS 服务端采用模块化单体，Controller 处理协议适配，service 在读写处检查资源归属、成员资格和操作权限，数据访问集中在 repository。跨模块通过公开 service 调用。Redis 承担缓存及限流；S3、邮件和媒体处理通过明确的外部调用边界接入。长任务交给 worker。客户端 drift 持久化草稿与缓存；冲突按服务端版本处理。[仓库约束 §4–7](../../AGENTS.md)

## 数据与事务

| 数据表 | 业务约束 |
|---|---|
| `users`、`verification_codes`、`sessions` | 规范化邮箱唯一。验证码区分用途、到期和消费状态。会话记录 refresh 哈希、family 和滚动有效期。用户资料有整数版本。 |
| `notebooks`、`notebook_members`、`couple_invitations` | 个人本关联 owner；情侣本用成员表表达访问关系。接受邀请时原子校验双方活跃本、消费邀请码并建本。本子有整数版本，归档递增。 |
| `entries`、`entry_media` | 日记有作者、记录日期和版本；复合外键约束附件与日记同本。位置 0–19，同一篇内位置唯一。作者账号删除后的可读内容按本子权限处理。 |
| `media` | 记录上传人、私有对象键、大小、SHA-256、媒体状态与独立的缩略图状态。媒体有整数版本，complete、worker 状态和缩略图状态变化均递增。 |
| `media_recycle_bin` | 每个媒体至多一条当前回收站记录。只保存条目 UUID、日记本、媒体、原日记 UUID 和移入时间；上传人、原始字节数和媒体元数据从 `media` 读取。组合外键保证媒体同本；`original_entry_id` 不设外键，原日记物理清理后来源仍保留且不被阻止。 |
| `entry_media_recycle_confirmations` | 首次移除附件超出回收站配额时的确认挑战。保存应用 UUID、用户/日记本/原日记与原版本、原编辑与请求摘要、首次幂等键、受阻附件快照、配额用量与 15 分钟/24 小时时间字段；不保存令牌明文或签名 URL，成功确认写 `used_at` 失效。 |
| `idempotency_keys`、`account_exports` | 幂等记录按用户与键区分请求；导出任务保留清单。 |
| `registration_idempotency` | 未认证注册按 challengeId 与 Idempotency-Key 绑定；只保存服务端密钥保护的请求摘要、会话关联、到期与认证加密响应，不保存密码、验证码或令牌明文。 |
| `email_outbox`、`jobs` | 发件箱与验证码挑战一对一，只保存应用生成的 UUID、认证加密邮件信封和创建时间，不保存明文邮箱或验证码；投递复用 `jobs` 的 PENDING/RUNNING/DONE/FAILED、租约、重试和轮询索引。 |

独立资源使用应用生成的 UUID v4。时间用 UTC，记录日期单独用 date。多表写入在事务内完成；已应用的迁移只追加，破坏性迁移先备份并说明回滚。基线 [DDL](../../schema.sql) 仍没有独立的附件回收站表，`jobs.kind` 仍只列出媒体校验、媒体删除、账号导出和账号删除。M1 的增量迁移另建 `email_outbox` 并扩展 `SEND_EMAIL`；M4-1 的增量迁移新增 `media_recycle_bin` 和媒体首次就绪/绑定时间；M4-4 的增量迁移把 `jobs.kind` 扩展为七种并新增 `THUMBNAIL_MEDIA` 与 `CLEANUP_QUARANTINE`；2026-12-16 M4-5 前置增量迁移新增 `entry_media_recycle_confirmations`；上述迁移都未改基线。M1、M4-1 与 M4-5 前置迁移均已在一次性隔离库完成执行和回滚验证；M4-4 迁移已在一次性 PostgreSQL 16 隔离库验证升级、未使用新增任务时回滚和再次升级。存在新增任务记录时，回滚按预期被拒绝，任务和约束均保留。共享开发库与生产未应用。日记创建/编辑已支持媒体绑定、显式替换/清空、移除最后引用入回收站、回收站配额与首次 413 确认/永久删除；回收站列表、恢复和 30 天到期物理清理尚未实现，不能把契约行为记为已实现。

## 版本、幂等与注册重放

`users`、`notebooks`、`media` 与 `entries` 使用整数 `version`，最小 1。读接口返回当前值；修改在真正执行读写的 service 处校验当前用户、成员资格、资源归属和版本，成功后在同一事务递增。归档已归档且版本一致时返回当前状态，不产生额外副作用；媒体 complete、worker 状态与缩略图状态变化、取消或删除均递增媒体版本。过期版本返回 VERSION_CONFLICT，状态不允许时保留 MEDIA_STATE_CONFLICT 或 MEDIA_IN_USE。

注册成功事务一致写入账号、消费一次验证码、创建一个会话和一条 `registration_idempotency` 记录。记录以 challengeId 与 Idempotency-Key 为键，`request_hmac` 由服务端密钥计算，`response_ciphertext` 为认证加密信封（nonce/tag 与密文一起保存），明文仅为原 201 TokenPair。重放只在原挑战有效期内且引用会话未撤销、未轮换、未失效时返回原会话与令牌，不延长期限；否则不重放令牌，按 EMAIL_TAKEN 提示客户端登录。未认证注册不使用以 user_id 为作用域的 `idempotency_keys`；普通已认证写操作的幂等记录仍按用户与键保存。

## 迁移与回滚边界

`schema.sql` 是当前支持基线，已包含 M0 收口的 `users`、`notebooks`、`media` 版本列与 `registration_idempotency`。M0 收口前的旧库未提供增量迁移，也不在本阶段支持范围；需要升级旧库时另行审批并补迁移与回滚方案。破坏性迁移按仓库规则另行审批并说明停机窗口。

### M1 邮件发件箱增量迁移（共享环境未应用）

`server/migrations/1796369287925_email-outbox.sql` 以当前 `schema.sql` 为基线，新增 `email_outbox` 与 `jobs.email_outbox_id`，并把 `jobs.kind` 扩为五种。`email_outbox.id` 由应用生成；`challenge_id` 唯一且外键指向 `verification_codes(id)`，挑战清理时级联删除发件箱及其作业；`envelope` 是包含收件地址、验证码和渲染字段的认证加密信封，nonce/tag 与密文同列保存，不另存明文邮箱或验证码。只增加 `created_at`、挑战一对一、非空密文约束，以及防止同一发件箱出现多个 PENDING/RUNNING 作业的唯一部分索引；状态、`run_after`、`locked_until`、`attempts` 和轮询索引沿用 `jobs`，不建第二套调度表。

已有库执行前需停止写入新字段的服务端与 worker，核对基线为 13 张表、`jobs` 仍只有原四种 kind，且约束名称为 `jobs_kind_check` 和 `jobs_check`，并对目标库做可恢复备份。新的开发库先应用 `schema.sql`，再按时间顺序执行 `node-pg-migrate up`；已有库核对 M0 对齐后执行同一迁移。node-pg-migrate 9.0.1 已加入 `server` 开发依赖并提供 `npm run migrate` 本地入口；2026-12-06 已在一次性隔离库完成 up/down 验收，但尚未应用到共享开发库或生产，实际执行仍需另行授权。

`down` 先删除所有 `SEND_EMAIL` 作业（包括已发送与待发送记录），再移除 `jobs.email_outbox_id`、恢复原四种 kind 和原组合约束，最后删除 `email_outbox`。因此回滚会丢弃尚未投递的密文和全部邮件作业记录；已发送邮件无法撤回。执行回滚前必须先停止 worker、确认没有运行中的邮件租约，并备份需要保留的作业诊断信息；回滚后不能重试这些邮件。原四种作业数据和索引不受影响，`email_outbox` 之外的原表数据不重写。

### M4-1 媒体首次就绪与绑定时间增量迁移（共享环境未应用）

`server/migrations/1797099022513_media-first-ready-bound.sql` 以当前 `schema.sql` 为基线，只给 `media` 增加可空 `first_ready_at` 和 `first_bound_at`，并增加 `media_first_times_check`：两个非空时间都不早于 `created_at`，两者都非空时要求 `first_ready_at <= first_bound_at`。旧行可能只有 `first_bound_at` 已知（迁移后首次绑定），因此不要求 `first_bound_at` 非空时 `first_ready_at` 也必须非空。`first_ready_at` 表示媒体第一次进入 READY 的服务端时间，`first_bound_at` 表示媒体第一次被 `entry_media` 引用的时间；两者都只在第一次事件时写入，重新处理、缩略图变化、解绑后重新绑定都不更新已有值。未绑定媒体的 7 天期限仍从 `first_ready_at` 计算，首次绑定后停止计时；RESERVED 的 24 小时期限继续使用既有 `created_at`，不新增截止字段。

迁移前的旧行保留两个 NULL，不按 `updated_at`、迁移执行时间或其他近似值回填。旧行的真实首次就绪和首次绑定时间不可知，清理和配额逻辑不得把 NULL 当作到期依据，也不得据此提前释放配额或删除对象；需要处理旧行时另行核对。已有库执行前停止服务端与 worker 写入，停写窗口从备份前开始并持续到 `up` 成功且核对列与约束后；期间做可恢复备份，再按时间顺序执行 `node-pg-migrate up`。回滚同样先停写并备份，`down` 后核对再恢复写入；`down` 只删除约束和两列，已记录的首次时间随之丢失，其他数据和历史迁移不变。PostgreSQL 16 隔离库已验证迁移、回滚和再次执行。旧行两列保持为空，时间顺序约束生效。只在首次事件写入的行为仍需后续服务端逻辑保证。

### M4-1 附件回收站数据基础增量迁移（共享环境未应用）

`server/migrations/1797100317380_media-recycle-bin.sql` 以当前 `schema.sql` 为基线，新增 `media_recycle_bin`，只表达当前回收站条目。`id` 为应用生成 UUID v4 主键；`notebook_id`、`media_id`、`original_entry_id` 与 `removed_at` 必填，`media_id` 唯一，保证每个媒体至多一条。上传人、原始字节数、类型、MIME、显示名、尺寸和缩略图状态全部从 `media` 读取，不复制，也不保存签名 URL。`(notebook_id, media_id)` 组合外键指向 `media(notebook_id, id)`，保证条目与媒体同本，并限制删除仍被回收站引用的媒体。`original_entry_id` 只留存来源 UUID，不设外键，原日记物理清理后来源仍保留且清理不被阻止；原日记与媒体同本、以及该媒体已无 `entry_media` 引用的条件由未来写入事务在插入前校验，不由本表约束表达。`removed_at` 使用 `timestamptz`，到期时间按 `removed_at + interval '720 hours'`（30×24 小时）推算，不新增 `expires_at`、状态或媒体元数据列。列表按移入时间和 ID 倒序、到期清理按 `removed_at` 扫描，因此建立 `(removed_at DESC, id DESC)` 索引；按上传人过滤通过 `media` 联结，未在本表复制上传人。

本阶段只完成表和索引，不实现 `GET /me/media/recycle-bin`、恢复、回收站配额计算、永久删除、到期清理或 worker/`jobs` 变更。已有库执行前停止服务端与 worker 写入，停写窗口从备份前持续到 `up` 成功并核对表、唯一约束、外键和索引；期间做可恢复备份，再按时间顺序执行 `node-pg-migrate up`。回滚同样先停写并备份；`down` 删除整张表及全部当前回收站条目，已移入的附件不再有回收站记录，`media` 行和对象不因本迁移直接修改，但此后不能按原条目恢复。PostgreSQL 16 隔离库已验证唯一约束、同本外键、索引及来源保留。回滚后再次执行迁移只重建空表，原条目须从备份恢复。详见[隔离验证报告](../test/m41-report.md)。

### M4-4 缩略图与隔离清理作业增量迁移（共享环境未应用）

`server/migrations/1797145829856_media-thumbnail-cleanup-jobs.sql` 以 M1 邮件发件箱迁移后的 `jobs_kind_check` 和 `jobs_check` 为基础，只扩展 `jobs.kind` 与组合约束：保留 `VALIDATE_MEDIA`、`DELETE_MEDIA`、`EXPORT_ACCOUNT`、`DELETE_ACCOUNT`、`SEND_EMAIL` 五种任务和 `email_outbox_id` 的原有字段限制，新增 `THUMBNAIL_MEDIA` 与 `CLEANUP_QUARANTINE`。两类新任务与 `VALIDATE_MEDIA` 使用相同的关联约束：`media_id` 非空，`user_id`、`export_id`、`email_outbox_id` 为空。`media` 表、`schema.sql`、历史迁移和索引均不变；`jobs_poll_idx`、`jobs_media_active_unique` 与 `jobs_email_outbox_active_unique` 继续沿用，现有按 `(media_id, kind)` 的活动任务唯一性允许同一媒体同时存在不同类型的处理或清理任务。

已有库执行前先停止服务端与 worker 写入，确认目标库为当前 `schema.sql` 并已按顺序应用 M1 邮件发件箱迁移，核对 `jobs` 仍为五种 kind、`jobs_kind_check` 与 `jobs_check` 名称和定义符合预期；停写窗口从备份前开始，持续到 `up` 成功并核对七种 kind、两类新任务的关联约束和原有 `email_outbox_id` 限制。执行前必须做可恢复备份，然后运行 `node-pg-migrate up`。本阶段只允许在一次性隔离库执行，不在共享开发库或生产执行。迁移事务失败时整体回滚，不保留部分约束。

回滚同样先停止服务端与 worker 写入并做可恢复备份。`down` 在删除约束前统计 `THUMBNAIL_MEDIA` 与 `CLEANUP_QUARANTINE` 作业；只要仍有记录就抛出异常并终止回滚，不修改约束、不删除任何作业。操作者必须先停写、备份，并人工处理这些新增任务记录后再重试；迁移本身绝不自动删除作业。没有新增任务记录时，`down` 恢复 M1 后的五种 kind 与 `jobs_check`，保留 `SEND_EMAIL` 和 `email_outbox_id` 限制；`media`、历史迁移和索引不变。回滚并恢复写入前需重新核对约束定义。

### M4-5 前置：回收站确认挑战增量迁移（共享环境未应用）

`server/migrations/1797380000000_entry-media-recycle-confirmations.sql` 以现有迁移链为基础，新增 `entry_media_recycle_confirmations`：保存应用生成 UUID v4 主键、用户、日记本/原日记 UUID、原日记版本、原编辑摘要 `edit_hash`、原请求摘要 `request_hash`、首次请求 `idempotency_key`、受阻附件 JSONB 快照、当时已用/剩余回收站字节、创建时间、15 分钟令牌到期、24 小时记录保留截止与 `used_at`。确认令牌不保存明文，由 `ACCESS_TOKEN_KEY_BASE64` 通过 HKDF 派生子密钥后对挑战 UUID 计算 HMAC，服务端按同一规则重算验证；外键约束关联用户与同本日记，约束保证时间顺序与受阻附件为 1–20 项数组。原日记与媒体关联/回收站表不变，本迁移只新增确认挑战表与按用户/幂等键及保留截止的索引。

执行前停止服务端写入并做可恢复备份；新库先应用 `schema.sql`，再按时间顺序执行 `node-pg-migrate up`。`down` 删除整张确认挑战表，已发出的确认令牌全部失效；原日记、媒体关联和回收站记录不因本迁移改变。一次性 PostgreSQL 16 隔离库已验证升级、回滚与再次升级；共享开发库与生产未应用。

### M1 A1 发码与邮件投递运行时（已实现，隔离验收完成）

`POST /api/v1/auth/codes` 只接受 `REGISTER` 与 `RESET_PASSWORD`。先按规范化邮箱、用途和直连 socket 地址做 Redis 原子限流：同一邮箱与用途冷却 60 秒，同一邮箱每小时最多 5 次，同一 IP 每小时最多 10 次；冷却与计数在同一 Lua 脚本内设置 TTL，Redis 键使用独立 HMAC 密钥派生，不写入明文邮箱。来源地址只取 `request.socket.remoteAddress`，不读取 `X-Forwarded-For` 等代理头；当前边界是应用直连，部署反向代理后需另行定义可信代理。限流之后、资格分支之前统一检查三个现用密钥、数据库连接及 `users`、`verification_codes`、`email_outbox`、`jobs` 的必需列、约束与读写权限。权限按实际使用逐项检查：`users` 为 SELECT；`verification_codes` 为 SELECT、INSERT、UPDATE；`email_outbox` 为 SELECT、INSERT；`jobs` 为 SELECT、INSERT、UPDATE，每项独立判真后 AND，不能依赖 PostgreSQL 将逗号权限串按 OR 解释。配置缺失或迁移未应用时两类邮箱都得到通用 503，健康探针语义不变。

资格按已确认产品规则判断：`REGISTER` 仅对未注册邮箱、`RESET_PASSWORD` 仅对已注册邮箱实际投递；不合资格时仍返回同形 HTTP 202 与随机 `challengeId`，照常计入限流，但不创建有效挑战、不发件箱、不入队、不发信，避免通过响应枚举账号。合资格时，验证码 HMAC、AES-256-GCM 邮件信封和 `SEND_EMAIL` 作业在同一个 PostgreSQL 事务内提交后才返回 202；同事务把该邮箱与用途下旧的未消费验证码标记为已消费，并把旧码对应的 `PENDING` 邮件作业置为终态失败，事务失败回滚并保留旧码。已在 `RUNNING` 或 `DONE` 的旧邮件可能已被 SMTP 接受，只保留为残留记录，不能撤回；旧验证码仍然无效。请求线程不调用 SMTP。

验证码为 6 位随机数字，10 分钟有效，最多 5 次校验尝试；校验与消费逻辑属于 A2。HMAC 使用 `VERIFICATION_CODE_HMAC_KEY_BASE64`，输入为 `verification-code:v1:<challengeId>:<code>`，输出 base64url，A2 必须按同一格式复核并做常量时间比较。AES-256-GCM 使用独立的 `EMAIL_ENCRYPTION_KEY_BASE64`，限流键使用第三个独立密钥 `RATE_LIMIT_HMAC_KEY_BASE64`。信封为版本字节、12 字节随机 IV、16 字节认证标签和密文的二进制格式，版本 1 的 AAD 绑定 `challengeId`，版本字节同时保留为 `keyVersion`。本轮只支持各自单独的现用密钥，不加双钥机制；轮换前先排空邮件队列并等待旧挑战过期，再切换现用密钥，避免旧信封或旧 HMAC 失去验证能力。密钥只从环境读取，不写入代码、示例真实值或日志。

邮件 worker 是独立进程，复用 `jobs` 的 `PENDING/RUNNING/DONE/FAILED`、`run_after`、`locked_until`、`attempts` 和 `FOR UPDATE SKIP LOCKED` 领取语义，只处理 `SEND_EMAIL`。领取时把 `attempts` 加一并设置租约；处理前检查验证码未消费、未过期、尝试次数未耗尽，并用解密出的验证码复核数据库 HMAC；过期、已消费或 HMAC 不一致只标记终态失败，不重新生成验证码。传输类或临时 SMTP 4xx 错误最多尝试 3 次：首次立即，第一次失败后 30 秒，第二次失败后 2 分钟；永久 5xx、认证失败、信封损坏或达到上限标记 `FAILED`。租约恢复与待领取路径也执行同一总次数上限：`RUNNING` 租约过期且 attempts 1/2 时按旧租约到期时间加 30/120 秒计算最早 `run_after`（`locked_until` 为 NULL 时以当前时间为基准），attempts 已达上限时直接终态失败；`PENDING` 已达上限时不可再领取，恢复不改写 attempts。领取后的 `DONE`/`FAILED`/重试写回都要求本次 `attempts` 且租约仍有效，旧 worker 不能覆盖新领取。SMTP 已接受但作业结果未落库时，租约恢复可能再次发送同一封邮件；投递语义是至少一次，不承诺恰好一次。挑战清理尚未接入调度；未来任何清理必须排除仍存在 `PENDING`/`RUNNING` 邮件作业的挑战，因为删除挑战会级联删除发件箱及作业。

存活检查仍不依赖外部服务；就绪检查仍只检查 PostgreSQL、Redis 与对象存储，不加入 MailHog。开发邮件继续使用本地 MailHog，服务器默认连接 `127.0.0.1` 与 `MAILHOG_SMTP_PORT`（默认 1025），不改变 Compose 的服务绑定。

### M1 A2 认证与会话运行时（已实现，定向验收完成）

A2 在 A1 的验证码、PostgreSQL/Kysely、Redis、pino 和现有 schema 上增加认证业务，未改 `schema.sql` 或已审核迁移。密码使用 Argon2id，参数为用户已确认的 19 MiB（19456 KiB）、2 次迭代、并行度 1；登录对不存在的账号也执行一次同参数 Argon2 校验以减小时间差，但不改变统一错误码。

访问令牌使用 HS256，签名密钥只从 `ACCESS_TOKEN_KEY_BASE64` 读取 32 字节；令牌头固定 `kid=loveday-access-v1`，声明含 `iss=loveday-api`、`aud=loveday-mobile`、`sub`（用户 UUID）和 `sid`（会话 UUID），有效期 900 秒。校验严格限定 HS256、kid、iss、aud 和过期时间；保护端点还在 PostgreSQL 中核对 `sid` 对应会话仍属于该用户、未撤销、未轮换、未超过 `expires_at`，且用户未请求注销。PostgreSQL 是会话撤销的准确来源，不使用 Redis 作为会话有效性的替代。

刷新凭据为 32 字节密码学随机值（base64url），数据库只保存其 SHA-256 哈希（`sessions.refresh_hash`）。首次签发与每次成功轮换都从服务端 `now()` 起算 30×24h，并把 `expires_at` 与兼容列 `absolute_expires_at` 同写为同一到期时间。轮换在同一事务内先锁用户（`FOR UPDATE`）再锁会话（`FOR UPDATE`），把旧行写为 `revoked_at`/`rotated_at`，新行沿用 `family_id`，到期时间滚到 `now()+30 天`。`expires_at` 是会话有效性的唯一权威；`absolute_expires_at` 只为旧行、旧服务版本和回滚兼容保留，读取不再以其为准。事务先拒绝 `expires_at <= now` 的会话，不续期也不复活过期行；已撤销或已轮换的凭据按重放处理。与登录、密码重置保持用户行先行的锁顺序；重放撤销排在并发轮换提交之后，能看到并撤销刚插入的新会话。发现已撤销或已轮换的刷新凭据重放时，事务撤销整个 family 并提交后才返回 `INVALID_REFRESH_TOKEN`；过期只返回同一错误码，不额外撤销。登出只撤销当前 `sid`，重复调用返回 401。登录和密码重置都先锁用户行：登录在事务内复核已验证的密码哈希未变化，重置在同一事务内更新密码并撤销该用户全部会话，避免并发刷新或登录在重置后留下新会话。

注册成功事务同时创建账号、消费一次验证码、创建一个会话并写入一条 `registration_idempotency`。该表以 `challengeId` 与 `Idempotency-Key` 为键，`request_hmac` 是服务端密钥计算的 32 字节请求摘要，`response_ciphertext` 是只含原 201 `TokenPair` 的 AES-256-GCM 认证加密信封。`ACCESS_TOKEN_KEY_BASE64` 之外的 `REGISTRATION_REPLAY_KEY_BASE64` 也是独立 32 字节环境密钥；服务端用 HKDF-SHA256 分别派生请求 HMAC 与响应加密子密钥，AAD 绑定 `challengeId` 与幂等键。重放只在原挑战未过期且引用会话未撤销、未轮换、未超过 `expires_at` 时返回原令牌，不延长期限；否则按契约返回 `EMAIL_TAKEN`。验证码错误先在事务内递增 `attempts` 并提交，再返回 `INVALID_CODE`；未验证挑战不返回账号是否存在的信息。

端点限流继续使用 `RATE_LIMIT_HMAC_KEY_BASE64`，Redis 键只保存服务端 HMAC 派生值：注册和重置分别按邮箱每小时 5 次、IP 每小时 20 次；登录按邮箱每 15 分钟 5 次失败、IP 每 15 分钟 30 次失败；刷新按 family 每分钟 10 次、IP 每分钟 60 次；`GET /me` 按用户每分钟 120 次。登录用单个 Lua 脚本同时检查并预占邮箱/IP 两个失败计数槽，每次尝试带唯一令牌；错误密码保留该令牌，成功登录只移除本次令牌，既有失败计数和后续窗口不受影响。通用计数在达到上限且剩余 TTL 为 0 时只返回剩余 1 秒，不重置完整窗口。超限返回 429 与至少 1 秒的 `Retry-After`。A1 发码限流、202 行为和存活/就绪探针保持不变。

本轮只新增 `infra/.env.example` 占位：`ACCESS_TOKEN_KEY_BASE64` 与 `REGISTRATION_REPLAY_KEY_BASE64`，均要求各自 32 字节随机值的 base64。密钥轮换前应使旧访问令牌、刷新会话或注册重放记录自然过期；本轮不实现双钥或在线轮换。A2 支持基线为当前 M0 收口后的 `schema.sql`（含版本列与 `registration_idempotency`）再应用 A1 邮件发件箱迁移；M0 收口前旧库升级不在支持范围。缺表、缺列或缺少权限时认证端点按依赖不可用返回 503。日志只记录 requestId、用户/会话/family/challenge 的 UUID 等必要标识，不记录密码、验证码、令牌、完整邮箱、正文或连接串。

### M2-1 个人本（已实现，隔离验收完成）

个人本在注册成功事务中创建：账号插入后立即插入 `notebooks` 行，`kind=PERSONAL`、`owner_user_id=新用户`、`version=1`、`created_at` 取同一事务时间、`archived_at=NULL`，UUID v4 由 Node `randomUUID()` 生成。幂等重放路径在进入注册事务前返回原 TokenPair，因此同一 `challengeId` 与 `Idempotency-Key` 不会创建第二本；验证码消费、会话或重放记录任一步失败时，账号和个人本一并回滚。

已有有效 M1 账号由 `server/migrations/1796633600000_personal-notebooks.js` 补建。迁移只选取 `deletion_requested_at IS NULL` 且尚无 owner 个人本的用户，逐行以 `$1`/`$2` 参数插入应用生成的 UUID v4，并用 `ON CONFLICT (owner_user_id) DO NOTHING` 吸收重复与并发；不更新已有本，所以已有 ID、`version` 和归档状态保持不变。迁移可重复执行；`down` 不删除任何本或日记。部署时先切换到注册即建本的新版本，或暂停旧版注册，再执行补建；不能让旧版注册在补建完成后继续接受注册，否则这些账号会缺少个人本。共享开发库与生产未应用。

`GET /api/v1/notebooks` 复用 M1 的 Bearer token 与 active `sid` 会话校验，在 service 内按当前用户过滤：个人本按 `owner_user_id`，情侣本按 `notebook_members` 成员关系，已归档情侣本仍按成员关系展示；不返回他人资源，也不在本阶段提供邀请、归档、创建情侣本或日记端点。列表按个人本、活跃情侣本、已归档情侣本的顺序，再按 `created_at` 与 `id` 升序稳定排序；游标为版本化 JSON 的 base64url 编码加 HMAC，签名子密钥由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-notebook-cursor:v1` 派生，并绑定当前用户 ID，跨用户、篡改或格式无效统一返回 400 `INVALID_CURSOR`。端点使用独立的 120 次/分钟/用户 Redis 桶，不占用 `GET /me` 的预算。

### M2-2 个人文字日记读取（已实现，统一隔离验收完成）

`GET /api/v1/entries`、`GET /api/v1/entries/deleted`、`GET /api/v1/entries/{id}` 与 `GET /api/v1/calendar` 只覆盖当前用户拥有的 `PERSONAL` 本中的文字日记；情侣本、媒体附件、创建/编辑/软删除/恢复不在本切片。四个端点复用 M1 Bearer token 与 active `sid` 校验，并在认证后使用独立的 120 次/分钟/用户 Redis 桶；数据库异常仍映射为 503 `SERVICE_UNAVAILABLE`。

归属和可读性在 SQL 查询路径内判断：notebook 必须 `kind='PERSONAL'`、`owner_user_id` 为当前用户且未归档；entry 必须属于该 notebook、作者为当前用户且未删除。详情对不存在、他人、情侣本或墓碑统一返回 404 `NOT_FOUND`，列表/月历对不可读 notebook 同样 404。查询使用 `inner join` 忽略 author/notebook 为空或无效的关联。

列表接受 `notebookId`、`from`、`to`、`q`、`cursor`、`limit`：日期为 `YYYY-MM-DD` 且 `from <= to`，`limit` 默认 20、最大 100，按 `record_date` 与 ID 降序。`q` 通过参数化 `strpos(lower(title/body), lower(q))` 做文字子串匹配，输入中的 `%`、`_` 不具通配含义。响应只读取摘要所需的 `left(body,200)` 作为 `bodyPreview`，`media` 固定为空数组。详情返回完整 `body`。

游标为 base64url 编码的版本化 JSON 加 HMAC，签名子密钥由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 以 `loveday-entry-cursor:v1` 派生。活跃列表游标绑定当前用户、notebook、from/to/q、查询类型以及 `record_date`+ID 位置；最近删除游标绑定当前用户、notebook、查询类型以及 `deleted_at`+ID 位置。过滤条件变化、跨用户、查询类型不符或签名无效统一 400 `INVALID_CURSOR`。

最近删除仅返回作者为当前用户、`deleted_at IS NOT NULL` 且 `purge_after > now()` 的 30 天内记录，按 `deleted_at`、ID 降序；为避免 PostgreSQL 微秒与 JavaScript 毫秒精度差，`deletedAt`/`purgeAfter` 与游标均使用 UTC 六位微秒文本，并用同一精度做元组比较。月历按所选月份的首日到下一月首日统计未删除日记，按 `record_date` 分组，只返回非零日期。接口日期从 SQL `date` 以 `to_char(...,'YYYY-MM-DD')` 读出，输入按 SQL `date` 比较，不经过本地时区 `Date`。

本轮未改 `schema.sql`、迁移、`openapi.yaml`、错误码表或依赖；只补 entries 的 Kysely 类型。媒体和情侣本读取留给后续切片；写入切片见下节。日志不得包含正文、查询词或凭据。

### M2-2 个人文字日记离线缓存读取（服务端已实现）

新增 `GET /api/v1/entries/offline`，为客户端整本个人文字缓存提供读取入口，复用 Bearer token 与 active `sid` 校验、entries 的 120 次/分钟/用户 Redis 桶和数据库异常映射。必传 `notebookId` UUID，可选 `cursor`，`limit` 默认 25、范围 1–50。

归属和可读性在 SQL 查询内判断：notebook 必须 `kind='PERSONAL'`、`owner_user_id` 为当前用户且未归档；entry 必须属于该 notebook、作者为当前用户且 `deleted_at IS NULL`。不可读 notebook 返回 404 `NOT_FOUND`，墓碑不进入结果，详情接口同样不可读取。分页按不可变 `entries.id ASC` keyset，读取 `limit+1` 判定下一页。游标沿用版本化 JSON 的 base64url 编码加 HMAC，签名子密钥仍由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-entry-cursor:v1` 派生，并绑定当前用户、notebook、`offline` 查询类型和最后一条 ID；跨账户、跨本、查询类型不符、篡改或格式无效统一返回 400 `INVALID_CURSOR`。

200 响应固定为 `{items:[{id,notebookId,recordDate,title,body,version,createdAt,updatedAt,isAuthor}],nextCursor:string|null}`：`recordDate` 为 `YYYY-MM-DD`，`createdAt`/`updatedAt` 为 ISO 8601 UTC，`version >= 1`，`isAuthor` 按记录作者与已鉴权用户比较。接口只返回纯文字字段，不返回附件、媒体关联、摘要或作者昵称，也不读取 `media`/`entry_media`。该切片未改表结构、迁移或依赖。

### M2-2 个人文字日记写入（已实现，统一隔离验收完成）

`POST /api/v1/entries`、`PUT /api/v1/entries/{id}`、`DELETE /api/v1/entries/{id}`、`POST /api/v1/entries/{id}/restore` 只覆盖当前用户拥有的 `PERSONAL` 本中的文字日记，复用 Bearer token 与 active `sid` 校验、entries 独立 120 次/分钟/用户 Redis 桶和数据库异常映射。创建返回 201，编辑与恢复返回 200，删除返回 204；成功响应的 `media` 固定为空数组。标题允许空串，正文必须包含非空白文字并按原样保存（不 trim），`recordDate` 按 `YYYY-MM-DD` 字符串写入 SQL `date`，ID 由 Node `randomUUID()` 生成 v4。

归属和作者资格在写事务内重新查询：notebook 必须 `kind='PERSONAL'`、`owner_user_id` 为当前用户且未归档；entry 必须属于该 notebook 且 `author_user_id` 为当前用户。创建在插入前校验可写个人本；编辑、删除、恢复在更新语句内同时带作者与个人本 `EXISTS` 条件，失效或他人资源统一 404。编辑要求 `version` 与当前一致，成功时 `version+1` 并更新 `updated_at`；墓碑对编辑/删除按不存在处理返回 404，旧版本返回 409 `VERSION_CONFLICT`。

删除在单个事务内执行一条更新，同时写 `deleted_at=now()`、`purge_after=now()+interval '30 days'`、`version+1` 和 `updated_at=now()`，保留标题、正文、日期、作者和附件关联；不执行物理删除。恢复要求作者资格、`deleted_at IS NOT NULL`、`purge_after > now()` 且 `version` 一致，成功后清空两个墓碑字段并 `version+1`；未删除返回 409 `ENTRY_NOT_DELETED`，`purge_after <= now()` 返回 410 `PURGE_EXPIRED`，版本不一致返回 409 `VERSION_CONFLICT`。正常列表、详情和月历继续排除墓碑；最近删除只返回 `purge_after > now()` 的条目。30 天边界统一以数据库 `now()` 和 `>`/`<=` 判断，删除时两个时间戳在同一事务内生成，差值精确为 30 天。

文字阶段拒绝附件输入而不是静默忽略：创建或编辑携带非空 `mediaIds`，或编辑携带非空 `permanentDeleteMediaIds`，返回 409 `MEDIA_NOT_READY`；仅携带 `confirmationToken` 返回 409 `CONFIRMATION_INVALID`；不写 `entry_media`，不修改已有附件，不新增附件功能。（历史文字阶段记录；已由 2026-12-16 日记媒体绑定与显式替换切片取代，现行规则见本文件“媒体与清理”及“M4-5 前置”章节。）

写入幂等复用现有 `idempotency_keys` 表（`PRIMARY KEY(user_id,key)`），与业务写入在同一事务内完成。请求指纹为服务端 HMAC-SHA256，输入为规范化的操作、目标、版本和实际文本/媒体内容数组，签名子密钥由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-entry-idempotency:v1` 派生，不新增环境变量或依赖；`request_hash` 只保存不可逆摘要。同用户同键先取事务级 PostgreSQL advisory lock（`pg_advisory_xact_lock`）再 `SELECT ... FOR UPDATE`，保证并发同键只执行一次写入、只递增一次版本。未命中时执行业务写入并保存 `response_status` 与 `response_body` 快照；命中且指纹一致时重放原状态与响应，指纹不一致返回 409 `IDEMPOTENCY_CONFLICT`。DELETE 快照为状态 204、响应体为 null。写入失败（404、409、413/410、数据库错误）回滚整个事务，不留下业务改动或幂等记录。重放前仍执行作者与个人本访问资格检查，但不以当前 `version`、`deleted_at` 或 `purge_after` 拒绝原操作已产生的结果，因此更新、删除、恢复后的同键重放不会被自身版本递增或墓碑误判。用户已确认成功写入的幂等结果保留 30 天：`expires_at=now()+interval '30 days'`；30 天内有效记录可重放，超过后记录视为逻辑过期，下一次同键请求按新请求替换该行，物理清理留给后续清理作业。日志只记录用户、日记、操作和是否重放，不记录正文、标题、查询词、幂等键、请求摘要、快照、凭据或邮箱。2026-12-16 媒体绑定切片补充：回收站配额不足的首次 413 不写业务改动和幂等快照，但将原请求摘要与确认挑战保存在 `entry_media_recycle_confirmations` 24 小时；同键同请求重放原 413 快照，同键不同请求返回 409 `IDEMPOTENCY_CONFLICT`，确认使用新幂等键并在成功时保存 200 快照。

本轮未改 `schema.sql`、迁移、`openapi.yaml`、错误码表和依赖；只补 `idempotency_keys` 的 Kysely 类型。未新增物理清理作业、账户删除联动、媒体、情侣本写入或 Android 变更。

### M3-1 情侣本邀请、接受与归档（已实现，隔离验收完成）

新增 `POST /api/v1/couple/invitations`、`POST /api/v1/couple/invitations/accept` 和 `POST /api/v1/notebooks/{id}/archive`。三者复用 M1 Bearer token 与 active `sid` 会话校验、严格 Zod DTO、统一错误信封和现有 `idempotency_keys` 表；新增独立 120 次/分钟/用户 Redis 桶，归档也使用该桶。未改 `schema.sql`、迁移、依赖、Android 或情侣日记读写；使用基线已有的 `couple_invitations`、`notebooks`、`notebook_members`。

邀请码由 Node `randomBytes(32).toString('base64url')` 生成，响应返回 43 字符；数据库只保存 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-couple-invitation-code:v1` 派生子密钥后的 HMAC-SHA256。邀请 `created_at` 与 `expires_at` 在同一插入内由数据库 `now()` 生成，`expires_at` 固定为 `now()+24h`，创建后不延长；新邀请必须使用新幂等键，同一发起人的不同键可各自生成有效邀请。

接受邀请在 READ COMMITTED 单事务内执行：先取得事务级 advisory lock，再按 `code_hash` 查出发起人；按 UUID 升序逐行 `SELECT ... FOR UPDATE` 锁发起人与当前用户，随后 `SELECT ... FOR UPDATE` 锁邀请行。取得邀请锁后另查 `expires_at <= clock_timestamp()`，保证等待锁期间到期也返回 404；等于截止时间按过期处理。随后复核两个账号 `deletion_requested_at IS NULL`，并检查双方是否已有 `kind='COUPLE'` 且 `archived_at IS NULL` 的成员本。任一方已有活跃本时返回 409 `ACTIVE_COUPLE_NOTEBOOK_EXISTS`，不透露哪一方、不写 `consumed_at`。通过后在同一个事务内写 `consumed_at=now()`、插入一个 `COUPLE` 本（`version=1`、`owner_user_id=NULL`）和两条 `notebook_members`；任一步失败全部回滚。不存在、已消费、自邀、账号不可用或过期统一 404 `NOT_FOUND`。

归档先读取目标 `COUPLE` 本成员并要求当前用户是成员且成员恰为两人；取得事务级幂等 advisory lock 后按与接受相同的 UUID 升序锁两名用户，再 `SELECT ... FOR UPDATE` 锁目标本并重新检查成员、状态和版本。版本不一致返回 409 `VERSION_CONFLICT`；已归档且版本一致返回当前 Notebook；首次归档在同一事务写 `archived_at=now()`、`version+1`，保留两名成员，不改变个人本。归档重放仍先检查当前用户成员资格，失去资格返回 404。

三个端点共用现有 `idempotency_keys` 的 `(user_id,key)` 主键和成功结果 30 天保留。请求指纹使用 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-couple-idempotency:v1` 派生的子密钥计算 HMAC；响应快照使用独立域 `loveday-couple-idempotency-response:v1` 派生的 AES-256-GCM 子密钥加密后写入 `response_body`，AAD 绑定版本、用户、幂等键和请求摘要，不把邀请码或响应明文落库。与 `entries.service.ts` 共用 `entry-write:v1:${userId}:${key}` 的 `pg_advisory_xact_lock`，锁顺序为事务幂等锁、账号行、业务资源行，避免跨端点同键并发首次写入触发 23505。日志只记录操作、用户/本子 UUID 和是否重放，不记录邀请码、哈希、幂等键、请求摘要、快照或凭据。

2026-12-12 在一次性隔离 PostgreSQL 16/Redis 7 完成 97 项定向断言，类型检查与构建退出 0；共享环境、真实部署、Android 接入和独立复核尚未进行。运行记录见[交付](DELIVERY.md#m3-1-情侣本服务端闭环实现与隔离验收2026-12-12)。

### M3-2 情侣文字日记读写（已实现，定向隔离验收完成）

`EntriesService` 的列表、详情、月历、创建、编辑、软删除、恢复和最近删除扩展到 `COUPLE` 本，`GET /entries/offline` 仍只读当前用户个人本。读路径按本类型授权：`PERSONAL` 要求 `owner_user_id` 为当前用户且条目作者为本人；`COUPLE` 要求存在当前用户的 `notebook_members` 记录，归档后成员仍可读。写路径要求本未归档且当前用户是个人本所有者或情侣本成员；编辑、软删除和恢复额外要求 `entries.author_user_id` 为当前用户。非成员、非所有者、不可写本、非作者和未知资源统一 404 `NOT_FOUND`。列表一次 join 作者昵称，不逐条查询。

创建在事务内先取得与 M3-1 共用的幂等 advisory lock，再 `SELECT ... FOR UPDATE` 锁定目标 `notebooks` 行并复核归档状态与成员/所有者资格，然后插入日记。编辑、删除和恢复同样先锁定事务幂等键，再以 `entries.notebook_id` 锁定目标本行，复核写资格后才检查幂等快照或执行业务更新。归档事务先取得自己的幂等锁、按 UUID 升序锁两名用户，再锁定同一本行；因此日记写入与归档在 notebook 行上串行，归档提交后到达的写入看到 `archived_at` 非空并返回 404，不会写入已归档本。日记写入之间也按本行串行，版本和幂等仍保持原语义。

`GET /calendar` 对个人本只统计作者为当前用户的日记，对情侣本统计双方日记，因此双方同日各写一篇返回计数 2。最近删除只返回作者为当前用户、所在个人本或活跃情侣本可写且未超过 `purge_after` 的条目；归档本整本返回 404。条目游标继续绑定当前用户、目标本、查询类型和过滤条件，账号切换、跨本复用和重新绑定后的旧游标均失败为 400 `INVALID_CURSOR`。

30 天成功幂等快照、版本 409、墓碑 410、会话与 120 次/分钟/用户限流均沿用既有实现；`writeIdempotently` 新增写资格复核回调，在读取幂等快照前执行，因此归档或失去写资格后不重放旧结果，而原写入产生的版本递增或墓碑状态不影响同键重放。本轮未改 `schema.sql`、迁移、依赖、错误码、Android 或媒体链路。

## 鉴权与隐私

- 密码使用 Argon2id，用户已确认内存 19 MiB、2 次迭代、并行度 1。验证码 10 分钟有效、至多 5 次尝试；发码按规范化邮箱与用途冷却 60 秒、同一邮箱每小时 5 次、同一 IP 每小时 10 次。登录、注册、重置、刷新和 `GET /me` 的已确认限流规则见[技术决策](DECISIONS.md#m1-a2-认证与会话)。
- access token 有效 15 分钟；refresh token 有效期 30 天，从最近一次成功在线会话验证（注册、密码登录初次签发或成功 refresh 轮换）的服务端时间滚动计算，轮换即延长。轮换撤销旧令牌，重放撤销整个 family；过期后需重新登录。离线期间客户端可继续使用本地缓存，服务器确认过期后才要求重新登录。JWT 校验签名、iss、aud、kid 和到期时间。
- 授权覆盖详情、写入、下载、缩略图和导出。未授权的资源访问统一 404。版本、幂等状态和资源归属在同一执行处校验，不能只在路由层判断。签名 URL 不入库，不写日志；日志也不得含验证码、凭据、完整邮箱、正文、媒体和连接串。每个请求或任务可由 requestId 或 jobId 关联。

## 媒体与清理

`POST /media` 按上传账号独立限流，每分钟 60 次，含重试。超限返回 429 `RATE_LIMITED` 并携带 `Retry-After`。首次初始化在可写日记本预留上传人日常配额 24 小时。幂等记录按上传账号和 `Idempotency-Key` 保留 30 天，关联原媒体 ID，不保存签名 URL。同键异请求返回 409 `IDEMPOTENCY_CONFLICT`。

`GET /media/{id}`、`GET /media/{id}/download`、`POST /media/{id}/complete` 与 `DELETE /media/{id}` 分别使用独立的 120/120/60/60 次/分钟/账号 Redis 桶，重试也计数，超限返回 429 `RATE_LIMITED` 并携带 `Retry-After`。complete 与 delete 的幂等记录保留 30 天；同键同请求在读取快照前先复核上传人和可写本权限，成功重放原 202，失去资格返回 404；换新键提交旧版本返回 409 `VERSION_CONFLICT`，取消提交当前版本且媒体已处于 `DELETING` 或 `DELETED` 时返回 409 `MEDIA_STATE_CONFLICT`，不重复清理。`GET /media/{id}` 的未绑定 `DELETING` 仅仍有访问资格的上传人可查询，`DELETED` 返回 404 `NOT_FOUND`。

上传签名使用服务端独立环境变量 `S3_UPLOAD_ACCESS_KEY` 和 `S3_UPLOAD_SECRET_KEY`，权限限于目标私有桶上传所需写入。任一凭据缺失时上传初始化返回 503 `SERVICE_UNAVAILABLE` 并携带 `Retry-After`。禁止回退到管理或只读凭据。原有 `loveday-app` 继续以只读权限执行 HeadBucket，该检查不能证明上传签名身份可用。

SeaweedFS 4.56 的 `Write` 同时包含删除权限。一次性私有桶已验证上传和清理两个身份的 IAM actions 均为空，桶策略按主体分别仅允许 `s3:PutObject` 和 `s3:DeleteObject`。上传身份无法删除，清理身份无法写入，两者均无法读取对象或列桶。独立只读身份可通过 HEAD 核对大小、类型和 SHA-256。详见[隔离验证记录](../test/m43-policy-report.md)。未验证跨桶权限或重启持久化，共享与生产权限不变。

M4-4 仅处理图片。处理身份使用 `S3_PROCESSING_ACCESS_KEY` 和 `S3_PROCESSING_SECRET_KEY`，仅可读取 `quarantine/` 并写入 `images/` 和 `thumbnails/`。下载身份使用 `S3_DOWNLOAD_ACCESS_KEY` 和 `S3_DOWNLOAD_SECRET_KEY`，仅可为正式图片和缩略图签发有效期 300 秒的 GET 链接。两者均不回退到其他身份。

删除适配器只使用 `S3_CLEANUP_ACCESS_KEY` 和 `S3_CLEANUP_SECRET_KEY`。上层传入已校验的日记本和媒体 UUID，适配器按清理任务的范围生成隔离原件、正式图片或缩略图的固定对象键。每次调用只发一次签名 DELETE，超时 2 秒，不跟随重定向。仅 204 表示成功。缺少清理凭据、网络异常和其他响应均按依赖不可用处理，由后台任务控制重试。

同键同请求重试时先复核日记本写权限，失去权限返回 404 `NOT_FOUND`。原预留已过期或媒体状态不再是 `RESERVED` 时返回 409 `MEDIA_STATE_CONFLICT`。原预留仍有效且状态为 `RESERVED` 时返回 201，复用原媒体 ID 并重新签发 PUT URL，不延长预留、不重复扣减配额。首次签发和重新签发的链接最长有效 900 秒，且不得晚于原预留截止时间到期。`MediaUpload.expiresIn` 返回本次签发的实际有效秒数，取值为 1–900 的整数。

上传人通过 PUT URL 将对象传到私有隔离区。complete 仅允许上传人在可写日记本执行，非上传人或失去写权限返回 404 NOT_FOUND。仍为 RESERVED 的预留自创建满 24 小时即不能 complete，返回 409 MEDIA_STATE_CONFLICT，也不能再绑定，返回 404 NOT_FOUND；截止时刻起立即退出上传人日常配额计算，不依赖后台清理。已受理并处于 PROCESSING 的媒体不受预留截止限制。初始化已预留配额，complete 不再核额，不返回 QUOTA_EXCEEDED。complete 只核对对象存在、大小、声明类型和 checksum：对象未到返回 409 MEDIA_STATE_CONFLICT；对象存在时先按实际大小核对该 kind 上限，超过返回 413 FILE_TOO_LARGE；未超限但大小或声明类型不符、SHA-256 不匹配时返回 409 MEDIA_STATE_CONFLICT，保留原预留和截止时间，允许在原期限内重新上传；对象存储等依赖不可用返回 503 SERVICE_UNAVAILABLE。受理在单事务内递增 media.version、转 PROCESSING 并插入至多一个活动 VALIDATE_MEDIA 作业，返回 202；complete 不执行实际内容校验、不返回 415。worker 异步校验实际内容，处理最终失败时媒体转为 FAILED 并立即且仅一次释放日常配额；处理中的暂时失败和独立缩略图失败不释放配额。后台只清理未引用对象，不重复释放额度；已成功的 complete 同键同请求仍重放原结果。初始化只对声明格式、容器或文件扩展名不支持返回 415。图片等清除 EXIF GPS；普通文件保留校验后的显示名。对象键用日记本和媒体 UUID。媒体处理状态为 RESERVED、PROCESSING、READY、FAILED、DELETING、DELETED；缩略图状态为 PENDING、READY、FAILED、NOT_APPLICABLE。

图片初始化保持原始上传格式和字节数。正式对象中 JPEG、PNG、WebP 保持原格式；带透明通道的 HEIC、HEIF 转 PNG 并保留透明度；不带透明通道的 HEIC、HEIF 在通过宽高与总像素校验后，宽或高超过 65500 像素时转 PNG 并保留完整分辨率，宽和高均不超过 65500 像素（含恰好 65500）时转质量 92 的 JPEG。JPEG 重编码质量 92；仅处理静态图片，动态 WebP、APNG 等多帧内容不在支持范围；宽、高各最多 100,000 像素且总像素最多 40,000,000（4000 万），上传上限仍为 20 MiB；正式图片编码后最多 134,217,728 字节（128 MiB）。以上均为含等号上限，恰好等于允许，超出才失败。输出纠正方向、保留原始分辨率并清除 EXIF GPS 等敏感元数据；不得为满足上限或规避 JPEG 单边 65500 像素限制丢弃透明度、改用不透明格式、降级为 JPEG 或降低正式图片分辨率。单边或总像素超限时媒体转 `FAILED`，`failureCode=PIXEL_LIMIT_EXCEEDED`；正式输出超限时 `failureCode=OUTPUT_TOO_LARGE`，对应提示“图片处理后超过 128 MiB，请缩小图片后重新上传”。异步失败码不是 HTTP 错误码，不改变响应字段；最终失败立即且仅一次释放日常配额，`sizeBytes` 仍为原始上传字节数。READY 图片的 `mimeType` 为实际正式对象格式，图片处理和缩略图不改变初始化声明的格式、大小或配额计量。

图片缩略图最长边 512px，等比缩小且不放大，输出 WebP，并保留透明度；视频取 1 秒或 10% 处帧，音频生成波形或封面，普通文件无缩略图。缩略图失败只写 thumbStatus=FAILED，不改变媒体状态、不释放日常配额。处理程序设置超时与资源限制，同一任务重复执行不得创建多份对象。

整篇日记删除时同时写入 deleted_at 和 purge_after。30 天内保留 entry_media、对象及日常配额；恢复只清墓碑字段。到期清理先删关联，再清未引用媒体，最后释放配额。从未绑定媒体自首次进入 READY 起保留 7 天，满 7 天即不能绑定或签发下载 URL，返回 404 NOT_FOUND；满 24 小时的 RESERVED 同样不能再绑定。处理耗时不占用这 7 天，重试和缩略图变化不续期，首次绑定后停止计时。两类截止时刻起媒体立即退出上传人日常配额计算，不依赖后台进度；后台只清理未引用对象，不重复释放额度。已成功的同键绑定请求仍重放原结果，不受截止影响。上传取消成功或媒体最终处理失败时立即且仅一次释放日常配额，后台随后清理未引用对象；重试中的暂时失败和独立缩略图失败不触发释放，重复取消或清理不重复释放。编辑中移除附件时，只有移除最后一个引用才把媒体转入上传人的附件回收站，不再计入日常配额，改计入回收站配额；回收站自移入起 30 天，到期逻辑容量立即释放，物理对象随后清理。账号日常存储与上传人附件回收站各自独立，上限均为 10 GiB（10,737,418,240 字节），数值以[机器契约](../../openapi.yaml)的 `x-mediaPolicy.quotaBytes` 为准；日常配额按每个媒体 ID 原始上传字节数计一次，重复引用、缩略图和处理后文件大小变化不重复计，不按文件 hash 跨资源去重；恰好等于额度可用，超出才返回 413。从回收站恢复需重新检查日常配额。下载签名独立按账号每分钟限流 120 次，含重试；仅当前有权读取且 READY 的媒体可签发，URL 有效 300 秒，过期后客户端重新请求，不把过期 URL 存入数据库。M4-1 已新增 `media_recycle_bin` 数据表；2026-12-16 的 M4-5 前置切片已实现日记创建/编辑的媒体绑定与显式替换/清空、移除最后引用入回收站、回收站配额计算、首次 413 确认与确认后永久删除（转 `DELETING` 并提交 `DELETE_MEDIA` 任务）、以及 Entry/EntrySummary 的真实有序 `MediaSummary` 返回和列表批量查询。回收站列表 `GET /me/media/recycle-bin`、恢复端点与 30 天到期物理清理仍未实现，仍以契约为目标留待后续切片。删除整篇日记的 30 天墓碑期到期清理与回收站到期 worker 同样未在本切片实现。

取消/删除仅允许上传人在可写日记本执行，非上传人、失去写权限或未知媒体返回 404 `NOT_FOUND`，且媒体须未被 `entry_media` 引用、未进入回收站；引用它的日记即使已软删除并处于 30 天墓碑期，也返回 409 `MEDIA_IN_USE`。可取消 RESERVED、PROCESSING、READY、FAILED 的未引用媒体。受理在单事务内递增 `media.version`、转 `DELETING`，取消成功即立即且仅一次释放日常配额，并插入至多一个活动 `DELETE_MEDIA` 作业。取消后停止签发上传链接，也不接受新的 complete 请求；`DELETE_MEDIA` 最早执行时刻为 `min(取消时刻 + 15 分钟, 预留创建时刻 + 24 小时) + 15 分钟`，式中 min 取已签发 PUT 链接的最晚失效时刻，末尾 15 分钟用于等待在途 PUT。已到该时刻的可在删除前再次复核引用后立即清理。超长 PUT 可能超过该宽限并在对象删除后完成而留下孤立对象，后续补孤立对象巡检，本阶段不实现；`VALIDATE_MEDIA` 的迟到结果不得改变 `DELETING`/`DELETED`。换新键提交当前版本且已处于 `DELETING` 或 `DELETED` 时返回 409 `MEDIA_STATE_CONFLICT`，不重复清理。清理最多执行 5 次，逐次延长退避；最终失败保留媒体和任务记录并告警，不重复释放配额。

## 本地依赖、健康与部署

[开发 Compose](../../infra/compose.dev.yaml) 提供 PostgreSQL、Redis、MailHog 和 SeaweedFS，宿主端口绑定回环地址。[环境模板](../../infra/.env.example) 给出 S3_PORT（默认 8333）、S3_BUCKET（开发桶 loveday-dev-private）及凭据变量；SeaweedFS 关闭自动建桶。第三批确认本地应用使用 endpoint `http://127.0.0.1:8333`（随 S3_PORT）、region `us-east-1`、path-style 寻址；目标桶私有，由本地初始化流程建桶，并配置仅限该桶 `Read` 的 `loveday-app` 身份；SeaweedFS 4.56 的 HeadBucket 按 ACTION_READ 校验。初始化身份不用于应用。身份配置存于 SeaweedFS filer，不提交仓库；`down -v` 后需重新初始化。生产 S3 的 endpoint、region、寻址和权限来源仍按部署环境确定。

存活探针独立于外部依赖；第三批已实现就绪探针，检查 PostgreSQL、Redis 和对象存储，MailHog 不参与。就绪失败按契约返回 503 和 Retry-After。S3 服务进程在线不能证明应用有权访问目标桶。计划使用 Caddy 作为反向代理，生产密钥与开发密钥分离。当前 Compose 只覆盖开发依赖。

观测请求量、错误率、p95、队列积压、媒体失败率和配额异常。常规读接口在本地或 staging 的目标为 p95 小于 500ms，尚无本轮测量结果。
