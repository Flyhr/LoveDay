# 开发批次、验证与发布

## 里程碑

| 阶段 | 已有依据支持的范围 | 验收证据 |
|---|---|---|
| M0 | 本地依赖、Android 最小工程、契约与 DDL 核对、工作区集成 | 本地依赖与最小 Android 构建已有验证记录。服务端第二批已接收，存活接口通过一次实测。第三批就绪检查已接收。已核对四类本地场景、PostgreSQL 断连恢复及私有桶实际权限。M0 收口已通过独立复审。 |
| M1–M2 | 从注册到文字日记与日历的垂直切片 | 能注册登录、保存文字日记，并在对应日历日期找到它。两阶段各自的完整原清单待确认。 |
| M3 | 情侣本关系、共同记录与归档 | M3-5 模拟器最小联调与独立复核通过。 |
| M4 | 多媒体日记与附件管理，见[决策](DECISIONS.md) | M4-1 媒体契约与数据基础已通过隔离验证和独立复核。阶段收口需覆盖图文及混合附件、断网恢复、归属与归档、回收站、配额清理和独立复核。 |
| M5 | Android 侧载验收 | 签名 release 包的真实安装和冒烟记录；开放注册还须通过下列 P0 门禁。 |

## 当前 M0 服务端任务

1. **基线核对**。确认当前提交和工作树，能读取本目录；核对健康接口、错误码和本地依赖；列出工程工具的已决与待决项。使用本地 registry 候选清单不能替代安装、锁文件或传递依赖核查。
2. **最小启动与存活检查**。使用 npm、TypeScript 5.9.3 和项目内的 tsc，暂不引入 Vitest。范围为 server 工程、启动入口、类型检查和构建、请求日志、公开 GET /api/v1/health。由 Node.js 运行编译产物，接口成功返回 HTTP 200 和 `{"status":"ok"}`。未连接数据库、Redis 或对象存储时，已启动的进程仍应能回答该请求。交接分别记录类型检查、构建和实际 HTTP 验证情况。工具链见[决策](DECISIONS.md)，工作树安排见[入口](README.md)。
3. **真实就绪检查（第三批已接收）**。公开 GET /api/v1/health/ready。检查应用能访问数据库、Redis 和目标私有桶；任一依赖失败返回 503、SERVICE_UNAVAILABLE、requestId 和至少一秒的 Retry-After。核对全部可用、单项不可用、桶无访问权限、故障恢复四类场景。运行前遵守测试审批；勿中断共享依赖。开发桶初始化和应用身份配置见[技术决策](DECISIONS.md#第三批开发-s3-配置)。

**第二批已接收。** 实现模型报告类型检查和构建成功。其启动验收命令被拒绝后，由协调者启动同一编译入口，使用本批唯一一次 HTTP 请求验证公开的 `GET /api/v1/health`。响应为 HTTP 200、`application/json; charset=utf-8`、`{"status":"ok"}`，响应中的请求 ID 与同次 GET 的状态日志匹配，随后进程已退出。

独立审核复核了启动链、契约、日志和最终锁文件。10 项直接依赖的证据已补入[技术决策](DECISIONS.md)，最终复核任务 `task_97057376b9f3` 确认原阻塞项关闭。本批未运行自动化测试。

**第三批已接收。** 就绪检查使用 `pg`、`@redis/client` 和 `aws4fetch` 分别检查 PostgreSQL、Redis 和目标私有桶；依赖证据见[技术决策](DECISIONS.md)。`server/` 增加 `src/health/health.controller.ts` 与 `src/health/readiness.service.ts`，并在 `src/main.ts` 启用关闭钩子。未修改 OpenAPI、错误码、`API.md` 或客户端契约。

初次实施与手动验证在 Orca 自动发出自行决定提示后执行。用户随后确认保留现有实现与依赖，授权两处修复及必要的最小补测。

第三批实施验证记录：

- `npm run typecheck`、`npm run build` 均退出 0；`npm audit --omit=dev` 为 0 个漏洞；最终锁定树无安装脚本。
- PostgreSQL、Redis 和 `loveday-dev-private` 均可用时，`GET /api/v1/health` 与 `GET /api/v1/health/ready` 均返回 HTTP 200 和 `{"status":"ok"}`；就绪响应约 150–170ms。
- 将 `POSTGRES_PORT` 指向不可用端口：`/health` 仍返回 200；`/health/ready` 返回 503，正文含 `SERVICE_UNAVAILABLE`、安全中文 message 和 requestId，响应头 `Retry-After: 1`，日志 requestId 与响应一致。
- 将 `REDIS_PORT` 指向不可用端口：结果同上，仅 Redis 检查失败。
- 应用身份对临时桶无访问权限：结果同上，仅对象存储检查失败；同一进程临时授予该桶权限后恢复 200。验证后删除临时桶，并将应用身份恢复为仅目标桶 `Read`、`Write`、`List`。
- 目标桶匿名 HEAD 返回 403；验证期间未停止共享依赖，MailHog 未参与。未运行自动化测试。实施 Worker 在全部可用和部分依赖故障的场景均请求了 `/health`。

**2026-12-04 修复记录。** 为 pg Pool 的空闲连接 `error` 增加 pino 脱敏警告监听，pg-pool 会移除失效连接，下次就绪检查自然重连；已用隔离 PostgreSQL 单进程验证终止空闲后端后进程不退出、下一次检查恢复。按 SeaweedFS 4.56 的 HeadBucket→ACTION_READ 路由，将 `loveday-app` 权限收紧为目标桶 `Read`，取消 `Write`、`List`；上述第三批初期实测记录保留不改。

**独立审核与接收。** Run `run_03123237e923` 的独立审核任务 `task_f39e0128ff29` 核对了健康接口、契约、日志、依赖树和实施验证记录，并单独运行类型检查，退出 0。审核确认代码与契约一致，提出核实私有桶实际权限。协调者随后核实 `loveday-app` 只有 `Read:loveday-dev-private`，无附加策略或组权限，凭据与管理员分离。使用该身份签名的 HeadBucket 返回 200，同一桶的匿名 HEAD 返回 403。未重跑应用接口或全量测试。本结论适用于本地开发环境。

负责人界定范围和验收，功能实现模型逐批交付，独立审核模型核对契约、权限、边界和验证证据。每批交接列出变更文件、通过的验收条目、实际命令与结果、待验证项。审核建议由负责人决定是否进入实施范围。

## M0 收口审核

Run `run_e79a2f4b58ff` 的执行任务 `task_923be4a319bf` 完成契约、初始 DDL 和开发工作区静态核对。独立审核任务 `task_cc2379c2cf10` 复核了 34 个 OpenAPI 操作、26 个错误码、193 个错误响应和 12 张基线表，确认内部引用均可解析，错误码表与 API 文档一致。执行方的 Compose 配置检查、服务端类型检查和构建均退出 0。未应用 DDL、重跑 HTTP 场景或重建 Android。

首次收口审核提出五项待决问题。仓库约束 §5.2 要求修改和删除携带版本或 If-Match，可重试写操作携带幂等键。`PATCH /me` 和 `POST /notebooks/{id}/archive` 缺版本约束，`POST /media/{id}/complete` 与 `DELETE /media/{id}` 缺版本约束和幂等键，`POST /auth/register` 缺幂等键。该次审核时尚未修改机器契约和 DDL。各项修复和独立复审见下文。

### 收口契约修复计划

用户确认沿用日记的整数版本机制，并保留注册成功即签发会话和自动登录。

- 版本约束覆盖 `PATCH /me`、`POST /notebooks/{id}/archive`、`POST /media/{id}/complete` 与 `DELETE /media/{id}`。相关读写响应提供 `version`，包括媒体预留响应；过期版本返回 `VERSION_CONFLICT`。已有权限和业务状态校验继续适用。
- 上传确认和取消删除补幂等键；同键同请求重放原结果，换键提交旧版本时返回版本冲突。注册补幂等键，仍返回 `TokenPair`，仅在原验证码挑战有效期内对原请求重放加密保存的短期结果，并检查原会话仍有效。注册结果记录与普通已认证写操作的幂等响应分开保存。
- 同步 `openapi.yaml`、`contracts/error-codes.yaml`、`schema.sql` 和现有基线文档。只改初始 DDL，记录已有库需增量迁移的边界，不执行数据库操作。当前最小客户端未调用这些端点，更新客户端接入约定。
- 针对变更做静态核对，再由独立 Worker 检查版本、幂等、授权及契约和 DDL 的对应；审核通过后按类别提交，并推送到 `origin/dev`。

### 收口契约修复实施记录（2026-12-04）

承接审核 `task_cc2379c2cf10` 的收口待决项。用户确认整数版本机制与注册成功自动登录后，本轮只改契约、初始 DDL 和基线文档，未实现业务、未改 Flutter、未执行迁移。

- `openapi.yaml`：`PATCH /me` 请求体加必填 `version`；archive、media complete 与 media DELETE 加必填 query `version`；complete、media DELETE 和 register 加必填 `Idempotency-Key`。`User`、`UpdateUser`、`Notebook`、`Media` 与媒体初始化响应的 `MediaUpload` 均加整数 `version`（最小 1）。register 保留 201 `TokenPair`，补充重放与不可重放时返回 `EMAIL_TAKEN` 的说明。
- `contracts/error-codes.yaml`：仅补充上述端点对既有 `VERSION_CONFLICT`、`IDEMPOTENCY_CONFLICT` 的映射，未新增错误码。
- `schema.sql`：`users`、`notebooks`、`media` 加 `version integer NOT NULL DEFAULT 1 CHECK(version>=1)`；新增独立 `registration_idempotency`，按 challengeId 与幂等键绑定，保存服务端密钥保护的请求摘要、会话关联、到期和认证加密响应，不使用 `idempotency_keys.response_body`。已有库的增量迁移与回滚边界记入[架构](ARCHITECTURE.md#迁移与回滚边界)，本轮未连接或写入数据库。
- 文档：`API.md` 补版本、幂等、注册重放端点与 DTO 说明；`ARCHITECTURE.md`、`DECISIONS.md`、`PRODUCT.md`、`CLIENT.md` 同步版本、重放、自动登录及客户端接入约定；`STRUCTURE.md` 保留既有工作树改动，并将 `infra/` 表格语义对齐为“Compose、环境模板；Caddy 与部署配置待接入”。
- 静态核对：使用 npm 缓存中的 js-yaml 4.3.2 解析两份 YAML，确认 34 个操作、26 个错误码、245 个 `$ref` 均可解析，194 个错误响应与错误码端点映射一致；`API.md` 的 34 个端点、26 个错误码和 5 个 DTO 的 `version` 行与机器契约一致；`schema.sql` 有 entries 加 users、notebooks、media 共 4 个版本列及独立注册重放表（基线表由 12 增至 13）。
- 未执行：未启停 PostgreSQL、Redis、S3 等依赖，未应用 DDL 或迁移，未运行 HTTP、自动化或全量测试；当前 Flutter 最小客户端未调用受影响端点，因此不改客户端代码。

### 收口独立复审与接收

Run `run_e79a2f4b58ff` 的复审任务 `task_6530f9e7b368` 确认五项契约阻塞关闭，版本、幂等、注册自动登录与加密重放、错误码映射及初始 DDL 均与决定一致。核对现有最小客户端和服务端调用点，未发现需要同步修改的实现。已按复审补正 `CLIENT.md` 幂等键适用范围、锁文件 SDK 下限和 OpenAPI 实现状态说明。M0 收口接收，范围为静态契约、初始 DDL 和工作区集成核对。未应用 DDL，未实现或验证业务接口与加密重放运行时。

## M1 注册登录拆分

Run `run_9c0be989b60a`。基线为 `dev` 与 `origin/dev` 上的 `d72bb22`。以下是用户已确认的实施拆分。M1 包含服务端及 Android 的注册自动登录、密码登录、刷新、登出和密码重置，服务端先交付。个人日记本留到 M2。

| 顺序 | 任务 | 交付与验收 |
|---|---|---|
| 0 | 只读准备（已完成） | 核对认证契约、数据表、邮件发件箱、依赖候选与本机工具，已交付待决参数和最小验收建议。 |
| A1 | 服务端数据与发码 | 确认 PostgreSQL 基线、增量迁移与回滚方案，建立验证码与发件箱事务、开发 MailHog 投递及发码限流。 |
| A2 | 服务端账号与会话 | 在 A1 后完成注册自动登录和幂等重放、密码登录、刷新轮换、登出及本人资料读取；密码重置按用户确认的阶段范围安排。 |
| A3 | 服务端独立审核 | 核对认证契约、事务、重放、限流、日志脱敏与最小验证证据。通过后按内容提交并推送。 |
| B1 | Android 接入 | 在服务端接口稳定后接入发码、注册即登录、登录、刷新、登出、密码重置与最小账号页；验收用本机回环 API 与已授权 USB 真机。 |
| B2 | Android 独立审核 | 核对已批准流程、凭据存储与最小验证证据。通过后按内容提交并推送。 |

用户已确认 Argon2id 内存 19 MiB、迭代 2 次、并行度 1。发码按规范化邮箱和用途冷却 60 秒，同一邮箱每小时最多 5 次，同一 IP 每小时最多 10 次。验证码沿用 10 分钟有效、最多尝试 5 次。其他端点的限流值在对应批次实施前确认。各阶段的手动验证按授权取最小范围，开发邮件使用 MailHog。

只读准备任务 `task_4d37645105ac` 确认 M0 的服务端启动、PostgreSQL、Redis 和开发 MailHog 可复用。发码契约要求提交验证码与邮件发件箱后才返回 202。基线目前缺发件箱和发信任务，建议由发件箱保存加密邮件内容，并由现有 `jobs`/worker 模型承接邮件投递，避免出现独立的第二套领取队列；用户已确认该方案、增量迁移文件与回滚说明。实际数据库迁移需另行授权。A1 先交付迁移文件，再接入发码与投递。用户已批准锁定 `kysely@0.28.20`、`node-pg-migrate@9.0.1`、`zod@4.6.7`、`nestjs-zod@5.6.0` 和 `nodemailer@10.6.3`，引入前核对完整锁定依赖树。准备阶段未安装依赖、未改运行时、未执行迁移和测试。

### M1 A1 数据迁移切片（未应用）

2026-12-04 交付 `server/migrations/1796369287925_email-outbox.sql`。迁移新增 `email_outbox`：应用生成 UUID 主键、与 `verification_codes` 一对一、单个非空认证加密信封和创建时间；为 `jobs` 增加 `SEND_EMAIL`、`email_outbox_id`、五种 kind 的组合约束及活跃作业唯一部分索引。未建第二套调度表，未改基线 `schema.sql`、服务端运行时、infra、package/锁文件、契约或客户端，未安装依赖。

静态核对使用仓库现有 Node.js 对迁移文件做入口和约束检查：文件名符合 13 位时间戳，`-- Up Migration`/`-- Down Migration` 各一次且顺序正确；只新增 `email_outbox` 一张表；`id` 为 uuid 主键，`challenge_id` 唯一外键，`envelope` 为单个非空 bytea，发件箱无邮箱/验证码/主题/正文字段；`jobs.kind` 五个值和原四种字段组合保持；`down` 按“删邮件作业、删列、恢复约束、删发件箱”顺序执行；括号与引号平衡。七份基线文档的 42 个相对链接均可解析，受保护路径无改动，`git status` 仅显示未跟踪的 `server/migrations/`。

独立审核任务 `task_d741e767fdf8` 通过了迁移文件、原作业约束、索引以及回滚顺序的代码审核，允许接续发码运行时代码。邮件重试可能再次发送同一封邮件；验证码清理需等关联的发信作业到达终态。该审核时未连接数据库、应用 DDL、启动服务或发出 HTTP/邮件请求。node-pg-migrate 9.0.1 与本地入口已在下一节加入；2026-12-06 随后按用户授权在一次性隔离库完成 up/down 与 HTTP/SMTP 验收，见本节下方结果。回滚边界见[架构](ARCHITECTURE.md#m1-邮件发件箱增量迁移共享环境未应用)。

### M1 A1 发码与邮件投递初次实现记录

2026-12-04 在 `dev-3` 接续已审核迁移，实现 `POST /api/v1/auth/codes`、Redis 限流、加密发件箱入队和 `SEND_EMAIL` worker。实施前核对 Orca dispatch `ctx_880d99949755`：`agent=opencode`，请求与实际模型均为 `opencode-go/deepseek-v4.1-flash#max`，与用户指定一致。

已写文件：

- `server/package.json` 与 `server/package-lock.json`：加入经批准的 `kysely@0.28.20`、`node-pg-migrate@9.0.1`（开发）、`zod@4.6.7`、`nestjs-zod@5.6.0`、`nodemailer@10.6.3`；新增 `worker:email` 与 `migrate` 脚本。
- `server/src/auth/`：CodeRequest/CodeSent DTO、控制器、服务、Redis 原子限流、验证码 HMAC 与 AES-256-GCM 信封。
- `server/src/common/`、`server/src/config/`、`server/src/database/`、`server/src/redis/`：统一错误响应过滤、环境读取、Kysely/pg 数据访问与 Redis 客户端。
- `server/src/email/email-worker.ts`：复用 `jobs` 的领取、租约、重试与终态，处理 `SEND_EMAIL`；不生成新验证码，过期/已消费不投递。
- `server/src/migrations/run.ts`：从现有 `POSTGRES_*` 构造 `DATABASE_URL` 并调用 node-pg-migrate CLI；未执行迁移。
- `server/src/app.module.ts`：接入全局 zod 校验、统一异常过滤和发码模块；存活/就绪检查保持原状。
- `infra/.env.example`：只增加占位密钥、`SMTP_HOST`/`SMTP_PORT`/`MAIL_FROM`；未改实际 `.env`、Compose 或服务绑定。
- 七份基线文档的相关章节：README、PRODUCT、ARCHITECTURE、API、DELIVERY、DECISIONS 已更新 M1 状态、资格分支冲突、架构、接口实现说明、依赖决策和本交付记录；CLIENT 本轮未改。

实际命令与结果（均在 `server/` 执行）：

- `npm install --save-exact --ignore-scripts kysely@0.28.20 zod@4.6.7 nestjs-zod@5.6.0 nodemailer@10.6.3`：新增 4 个运行时包；`npm install --save-exact --save-dev --ignore-scripts node-pg-migrate@9.0.1`：新增 22 个包（含与既有依赖去重后的条目）。两次审计均为 0 漏洞。
- 锁定树：相对基线新增 26 个条目；最终 `package-lock.json` 有 159 个 `packages` 键（含根），`npm audit` 统计 158 个依赖（132 生产、26 开发，其中 1 个 optional）；`hasInstallScript` 0，安装脚本扫描 0，`*.node`/`binding.gyp` 0；新增许可仅 MIT、ISC、BlueOak-1.0.0。
- `npm audit --omit=dev --json`：0 漏洞；`npm audit --json`：0 漏洞；`npm ls --depth=0`：五个新版本正确、无 invalid/extraneous。
- `npm run typecheck`：退出 0；`npm run build`：退出 0。
- CJS 加载检查：kysely、zod、nestjs-zod、nodemailer 均可 `require`；node-pg-migrate 可 ESM 导入，仅作 CLI 使用。
- `$env:DATABASE_URL='postgres://localhost:5432/loveday_dev'; node dist/migrations/run.js --help`：输出 node-pg-migrate 帮助，未建立数据库连接。
- 未执行：未连接或写入 PostgreSQL/Redis，未应用或回滚迁移，未启动服务或 worker，未发 HTTP/SMTP，未运行自动化测试或手工验收，未提交/暂存/推送。

依赖和待确认事项见[决策](DECISIONS.md#m1-a1-发码与邮件投递依赖)与[已确认策略](DECISIONS.md#m1-a1-已确认策略)。首次协调询问未得到答复；2026-12-06 用户已明确确认注册已存在、重置不存在、worker 重试和密钥轮换策略，修复与一次性隔离验收另行接续。

#### 独立代码审核与已授权修复

独立审核任务 `task_1e110c34e319` 未放行 A1。当前有三组策略待用户确认，即不符合发信资格的 202 副作用、SMTP 重试和密钥轮换。实现中来自 Orca 自动提示的暂定值不能作为用户授权。

- 发码接口须在账号资格分支前统一检查发码密钥和必需的数据表，避免缺密钥或迁移未应用时用 202 与 503 区分邮箱是否已注册。此检查留在发码路径，保留 M0 健康探针契约。
- 邮件 worker 须以领取时的尝试序号和有效租约约束状态写回；已失去租约的 worker 不覆盖新领取的结果。
- 次数上限须同时覆盖 SMTP 失败、租约恢复与可继续领取的异常路径。具体次数和退避等用户确认。
- 重发事务应取消已作废验证码的待发作业。已经交给 SMTP 的旧邮件无法撤回，旧验证码依然无效。

用户已批准下列策略、上述四处修复及一次性隔离验收。提交和推送以验证结果及独立复审为条件。

已确认：注册邮箱已存在、重置邮箱不存在时都返回同形 202 并计入限流，不建有效挑战、不入队、不发信。邮件最多尝试 3 次，临时失败后间隔 30 秒、再失败间隔 2 分钟；已作废、过期或永久拒绝停止投递。邮件加密与验证码 HMAC 各使用独立现用密钥，密钥轮换前排空待发邮件并等待旧验证码到期。验收限一次性 PostgreSQL、Redis 和 MailHog，预计 20–30 分钟。

#### 最小隔离迁移验收（已完成，2026-12-06）

1. 使用一次性隔离 PostgreSQL 16 数据库，不连接当前开发库；先应用 `schema.sql`，核对 13 张表、`jobs` 四种原 kind、约束名 `jobs_kind_check`/`jobs_check`，并记录可恢复备份点。
2. 在 `server/` 运行 `npm run build`，对隔离库运行 `npm run migrate -- up`；核对 `email_outbox`、`jobs.email_outbox_id`、五种 kind、组合约束、活跃作业唯一部分索引和 `pgmigrations` 记录。
3. 验证失败回滚：制造约束不匹配时迁移应整体回滚且不留下半成品；随后在同一隔离库运行 `npm run migrate -- down`，核对 `SEND_EMAIL` 作业、发件箱和新列均已按文档移除。
4. 清理一次性库与临时凭据；记录实际命令、耗时和结果。该计划需要另行授权，且不得在共享开发库执行。

#### 最小 HTTP/SMTP 验收（已完成，2026-12-06）

1. 在隔离环境启动 PostgreSQL、Redis 与本地 MailHog，设置占位示例对应的测试密钥和 `MAIL_FROM`，启动服务端与邮件 worker；不连接生产 SMTP。
2. 用合成邮箱调用 `POST /api/v1/auth/codes` 的 `REGISTER` 与 `RESET_PASSWORD`，核对公开 202 形状、`challengeId` UUID、`expiresIn=600`、错误响应固定形状与 429/503 的 `Retry-After`；核对不合资格分支不产生挑战/发件箱/作业。
3. 在数据库中核对验证码 HMAC、加密信封不可读、`SEND_EMAIL` 作业同事务存在，旧未消费验证码已失效；让 worker 处理一次，确认 MailHog 收到同一验证码且 jobs 变为 `DONE`。
4. 覆盖重复请求冷却、邮箱小时上限、IP 小时上限、验证码过期/已消费/尝试耗尽、SMTP 临时失败后的退避与永久失败终态；记录“重试可能重复同一邮件”的实际观察，不宣称恰好一次。
5. 验收后停止临时进程并清理隔离数据；不得使用真实邮箱、真实日记或生产凭据。

验收环境：隔离前缀 `loveday-a1fix-1206-02`，仅本任务创建的 PostgreSQL 16.16、Redis 7.4.12-alpine、MailHog v1.0.1 容器；回环端口 55432/56379/58025/58026；一次性数据库 `loveday_a1fix`；合成邮箱、一次性密钥和临时 `.env.ps1` 均未进入仓库。未启动现有 Compose，未接触共享数据库或真实邮件服务。

修复文件：`server/src/auth/code-send-readiness.service.ts`（新增发码配置/表/权限检查；2026-12-06 改为逐项 SELECT/INSERT/UPDATE 判断后 AND）、`server/src/auth/auth-codes.service.ts`（限流后 readiness、重发作废旧码并取消旧 PENDING 作业）、`server/src/email/email-worker.ts`（3 次上限、30 秒/2 分钟退避、attempt+租约条件、租约恢复按旧到期时间退避、PENDING 上限）、`server/src/app.module.ts`（注册 readiness provider）；同步 `openapi.yaml`、`contracts/error-codes.yaml` 与 `README/PRODUCT/ARCHITECTURE/API/DECISIONS/DELIVERY` 的 202、503、重试和上限说明。修复后 `npm run typecheck`、`npm run build` 均退出 0，`npm audit --omit=dev` 与完整 `npm audit` 均为 0 漏洞。

实际结果：

- 迁移：`schema.sql` 应用后 13 张表；`npm run migrate -- up` 创建 `email_outbox`、`jobs.email_outbox_id`、五种 kind、组合约束、活跃作业唯一索引和 `pgmigrations` 记录；`npm run migrate -- down` 后恢复四种 kind、移除新列和发件箱表，随后再次 up 供 HTTP 验收。
- 发码：有效 `REGISTER` 返回 202、UUID challengeId、`expiresIn=600`，数据库同一事务存在未消费验证码、非空 HMAC/加密信封和 `PENDING` 作业；worker 后 MailHog 收到同一收件人邮件，作业 `DONE`、attempts 1。有效 `RESET_PASSWORD` 返回 202、作业 `DONE`、MailHog 总数增加，但前次未单独解码核对第二封的收件人和正文，记为未执行，本轮未重跑完整 SMTP。
- 防枚举：已存在邮箱的 `REGISTER` 与不存在邮箱的 `RESET_PASSWORD` 都返回 202 CodeSent，数据库中验证码/发件箱/作业计数均为 0。
- 503：迁移 down 后两类邮箱均为 503 + `SERVICE_UNAVAILABLE` + `Retry-After: 1`；缺少 `EMAIL_ENCRYPTION_KEY_BASE64` 时同为 503 + `Retry-After: 1`，且不产生挑战。前次仅覆盖合资格分支；两类不合资格分支未执行，本轮补测见下。当前实现的实测观察为 503 后同一邮箱再次请求返回 429 + `Retry-After: 60`。用户随后确认保留已计次数和 60 秒冷却。
- 重发：同邮箱同用途第二次 202 使旧 challenge 标记 consumed、旧 `PENDING` 作业 `FAILED` + `SUPERSEDED_BY_NEW_CODE`；旧 `RUNNING` 作业保持 `RUNNING`/原 attempts，作为已可能交给 SMTP 的残留。
- worker 重试：SMTP 传输失败后 attempt 1 记录 30 秒、attempt 2 记录 120 秒、attempt 3 成功 `DONE`；连续失败第 3 次为 `FAILED`、attempts 3，没有第 4 次。伪 SMTP 550 永久拒绝在 attempt 1 直接 `FAILED` + `SMTP_PERMANENT`。过期/已消费验证码均 `FAILED` 且 MailHog 数量不增加。
- 上限：`RUNNING` attempts 3 的过期租约和 `PENDING` attempts 3 都被终态为 `MAX_ATTEMPTS_EXCEEDED`，attempts 保持 3；领取查询不允许 `attempts >= 3`。直接 SQL 条件核验 `attempts` 不匹配的旧写回 0 行、有效 attempt+租约写回 1 行、过期租约写回 0 行。租约恢复的 30/120 秒退避前次未执行，本轮补测见下。
- 错误形状：非法邮箱返回 400 `VALIDATION_ERROR`、requestId 和 issues，无 `Retry-After`；202 无 `Retry-After`。
- 清理：已停止本任务启动的 node 进程，`docker rm -f` 删除三个临时容器，删除临时目录和一次性环境文件；未影响既有 Compose、真实 `.env` 或生产服务。

未验证边界：邮箱/IP 小时上限的完整 5/10 次窗口（已有静态实现和重复冷却实测，不重复扩展）、临时 SMTP 4xx 单独构造场景（传输故障与永久 550 已实测，4xx 分类静态覆盖）、双 worker 真实并发竞争（以同一 SQL 条件和状态机核验）、生产 SMTP 认证/TLS、代理边界、密钥轮换、挑战清理和 A2 校验消费逻辑。

#### 第二次复审补测（2026-12-06）

仅补前轮缺失证据，未重跑完整 SMTP/MailHog。实际命令：`npm run typecheck`、`npm run build`；一次性 PostgreSQL 16.16 与 Redis 7.4.12；`npm run migrate -- up` 对独立失败库和租约库；`psql` 创建 SELECT-only 角色并授权；服务端 `node dist/main.js` 与 worker `node dist/email/email-worker.js` 仅用于本补测。

- 权限检查：`code-send-readiness.service.ts` 改为逐项检查 `users: SELECT`、`verification_codes: SELECT/INSERT/UPDATE`、`email_outbox: SELECT/INSERT`、`jobs: SELECT/INSERT/UPDATE`，每项独立判断后 AND。SELECT-only 角色对 REGISTER 合资格、REGISTER 不合资格、RESET 合资格、RESET 不合资格四个分支均返回 503 + `Retry-After: 1`，数据库验证码/发件箱/作业为 0；授予实际所需 INSERT/UPDATE 后，合资格 REGISTER 返回 202，验证码/发件箱/作业各 1 行。
- 缺迁移/缺密钥的不合资格分支：未迁移时 REGISTER 已存在邮箱、RESET 不存在邮箱均为 503 + `Retry-After: 1`，无记录；迁移后缺少 `EMAIL_ENCRYPTION_KEY_BASE64` 时另两个不合资格分支同样 503 + `Retry-After: 1`，无记录。未重发前轮已验证的合资格请求。
- 迁移失败回滚：独立合成库 `loveday_a1fix_fail`，确认基线 13 张表及 `jobs_kind_check`/`jobs_check`，生成 `pg_dump -Fc` 备份（`pg_restore --list` 96 项），将 `jobs_kind_check` 改名为 `jobs_kind_check_probe` 制造已知约束名不匹配；`npm run migrate -- up` 退出 1，`email_outbox` 和 `jobs.email_outbox_id` 均不存在，`jobs_check` 与 `jobs_kind_check_probe` 保留原约束，`pgmigrations` 记录 0 行，无迁移半成品。
- 租约恢复退避：受控过期租约 attempts 1 恢复为 `PENDING`，`run_after` 相对旧租约到期时间为 30 秒；attempts 2 为 120 秒；attempts 3 终态 `FAILED` + `MAX_ATTEMPTS_EXCEEDED`，attempts 保持 3；`locked_until` 为 NULL 的 attempts 1 以当前时间为基准 `run_after` 约 30 秒。未实际等待完整退避窗口，未产生新的验证码或 SMTP 请求。
- 清理：停止服务端/worker，删除一次性数据库、SELECT-only 角色、失败备份、PG/Redis 容器和临时目录；未触碰共享依赖、真实邮箱或密钥。`git status` 仅包含既有 A1 工作树改动，未暂存、提交或推送。

#### 权限修复独立复核

独立复核 `task_bfa6adf8dce2` 确认权限逐项判断、只读角色下响应一致、迁移失败回滚及租约恢复退避的代码和定向证据。独立类型检查通过，构建到临时目录退出 0。复核未重跑迁移、HTTP 或 SMTP。用户随后确认发码在计入限流后返回 503 时保留次数和 60 秒冷却。该决定与已复核的实现及上述实测一致，无需改动运行时代码。A1 的代码与隔离验收已接收。`6c37d01` 邮件发件箱迁移、`28b431d` 发码与投递实现、`a153db8` 契约说明已推送至 `origin/dev`，本地 HEAD 与远端一致。

### M1 A2 注册、登录与会话实施

承接已推送的 A1，基线 `a153db8`。本阶段服务端覆盖注册自动登录及加密幂等重放、密码登录、刷新轮换与会话族撤销、登出、本人资料读取和密码重置。个人日记本创建留到 M2，Android 接入按 B1 交付。沿用验证码 10 分钟、最多 5 次尝试、访问令牌 15 分钟和刷新会话 30 天绝对期限。

1. 先实现认证端点请求 DTO、已有数据库类型与验证码验证的最小复用边界。保持发码已验收行为。
2. 在前置切片交付后，实现已确认的注册、登录、会话与重置业务，保证验证码消费、会话轮换和撤销、注册幂等结果对应事务原子完成。
3. 记录通过的类型检查和构建，提交必要的最小隔离验收建议。实际运行验收按仓库授权办理。独立审核通过后按内容提交并推送至 `origin/dev`。

用户已确认 A2 新增依赖、JWT、刷新与撤销规则和各端点限流阈值。具体参数见[技术决策](DECISIONS.md#m1-a2-认证与会话)。用户确认仅在挑战仍有效、未消费、尝试未耗尽且邮箱与用途匹配时，输错验证码才扣减一次。进入验证码校验后，挑战过期、已消费、次数耗尽或邮箱、用途不匹配时统一返回 `INVALID_CODE`，保留原尝试计数。注册幂等重放仍按既有接口契约返回原 201 或相应的 409，且不扣次数。

### M1 A2 服务端认证实现记录（2026-12-06）

承接已推送的 A1 `a153db8` 与前置切片 `task_563907be947e` 的未提交工作树。实施前用 Orca `worker-show` 核对实际派发：agent `opencode`，请求与生效模型均为 `opencode-go/deepseek-v4.1-flash#max`，与用户指定一致。本轮只改服务端认证、依赖/锁文件、开发环境占位和七份本地文档相应章节；未暂存、提交或推送。

已写/已改文件：

- `server/package.json`、`server/package-lock.json`：新增经批准的 `@node-rs/argon2@2.2.2` 与 `@nestjs/jwt@11.0.2`；未新增其他直接依赖。
- `server/src/auth/`：新增 `access-token.service.ts`、`auth-rate-limit.service.ts`、`auth.controller.ts`、`auth.service.ts`、`me.controller.ts`、`password-hasher.service.ts`、`registration-replay.service.ts`、`session.service.ts`；承接前置切片的 `auth.dto.ts`、`verification-code.verifier.ts`，并导出 A1 邮箱规范化 schema；`auth-codes.controller.ts` 改用共享的直连地址辅助函数，行为不变。
- `server/src/common/`：`api-error.ts` 补齐 A2 错误码与构造器；`api-exception.filter.ts` 补齐安全中文消息；新增 `database-error.ts`，把数据库连接、缺表/缺列/权限、Redis 等依赖错误映射为 503，唯一约束单独识别。
- `server/src/app.module.ts`：接入 JWT 模块、A2 控制器和 provider；存活/就绪控制器与 A1 发码 provider 保持原状。
- `server/src/database/schema.ts`：承接前置切片已补的 `sessions` 与 `registration_idempotency` Kysely 类型。
- `infra/.env.example`：只增加 `ACCESS_TOKEN_KEY_BASE64` 与 `REGISTRATION_REPLAY_KEY_BASE64` 占位，均为 32 字节 base64。
- 本地文档：README、ARCHITECTURE、API、DELIVERY、DECISIONS 更新 A2 状态、实现说明、依赖证据、限流/重放/密钥边界与验收建议；PRODUCT、CLIENT 本轮无需改动。

依赖与兼容证据（`server/`，Node 24.18.0、npm 11.16.0）：

- `npm install --save-exact --ignore-scripts @node-rs/argon2@2.2.2 @nestjs/jwt@11.0.2`：新增 19 个安装包；锁文件 `packages` 从 159 增至 190，新增 31 个条目、移除 0、版本变化 0；14 个可选平台包；全树 `hasInstallScript` 0。
- 许可：新增条目为 MIT、ISC、BSD-3-Clause、Apache-2.0，无 GPL/AGPL；`@nestjs/jwt` 的传递依赖 `jsonwebtoken@9.0.3`、`jws@4.0.1`、`jwa@2.0.1`、`semver@7.8.6` 等均含许可。
- 安装脚本：两个直接包及新增传递包均无 `preinstall`/`install`/`postinstall`；`@nestjs/jwt` registry 元数据含 `prepare`，但锁定条目未标记 `hasInstallScript`，registry 安装未执行。仅 `@node-rs/argon2-win32-x64-msvc` 带 `argon2.win32-x64-msvc.node`（609,280 字节），无 `binding.gyp`。
- 兼容：`@node-rs/argon2` 在 Node 24.18.0 下 CJS 加载成功，Argon2id `m=19456,t=2,p=1` 的 hash/verify 结果正确；`@nestjs/jwt` peer 支持 Nest ^11，当前 11.2.12，HS256 + kid + iss + aud + 900 秒签发/校验成功。
- 漏洞：`npm audit` 与 `npm audit --omit=dev` 均为 0 个已知漏洞；`npm ls --depth=0` 无 invalid/extraneous。该结果只覆盖 registry 漏洞库与本次静态/加载核对。
- `npm run typecheck` 退出 0；`npm run build` 退出 0；生成 `dist/auth/`、`dist/common/database-error.js` 等产物。

实现行为：

- 注册：Argon2id 哈希后在同一事务内验证并消费 REGISTER 验证码、创建账号、创建新 family 会话、签发 TokenPair、写入 `registration_idempotency`；请求摘要为服务端 HMAC，响应为只含 TokenPair 的 AES-256-GCM 信封。相同 challengeId+Idempotency-Key+请求摘要且原挑战/会话有效时重放原 201 与原令牌；摘要不同返回 IDEMPOTENCY_CONFLICT；挑战过期、会话撤销/轮换/绝对过期或信封不可读返回 EMAIL_TAKEN；验证码错误先提交 attempts 再返回 INVALID_CODE；未验证挑战不查询账号存在性。
- 登录：用单个 Lua 原子检查并预占邮箱/IP 两个失败计数槽（每次尝试唯一令牌），再查用户并 Argon2 校验（不存在账号做同参数 dummy 校验）；错误密码保留本次令牌并统一返回 INVALID_CREDENTIALS，成功登录只释放本次令牌、不清除既有失败计数。成功后在事务内锁定用户、复核密码哈希未变化、创建新 family 会话并签发令牌，避免与重置并发；校验前的数据库/Redis 依赖故障释放本次预占并返回 503，不按密码错误计次。
- 刷新：按 IP 限流、查 refresh 哈希、按 family 限流；事务内先锁用户（FOR UPDATE）再锁会话（FOR UPDATE），与登录和密码重置保持同一锁顺序。有效则旧行写 revoked_at/rotated_at，新行继承 family 与原绝对期限；已撤销/已轮换凭据重放撤销整个 family 并提交后返回 401，重放分支在用户锁之后执行，能看到并发轮换刚提交的新会话并一并撤销；绝对过期返回 401。
- 登出：校验 access token 的 HS256/kid/iss/aud/exp 与 sid 会话有效性，撤销当前 sid；重复调用返回 401，不撤销其他 family。
- 重置：按邮箱/IP 限流，Argon2 哈希新密码；事务内验证并消费 RESET_PASSWORD 验证码、更新 password_hash/updated_at、撤销该用户全部会话；错误验证码先提交 attempts 再返回 INVALID_CODE。
- `GET /me`：校验完整 access token 与 sid 会话有效性，按用户 120 次/分钟限流，返回 User（email 为规范化邮箱，version 为当前值，createdAt 为 ISO 时间）。
- 限流：注册/重置邮箱 5 次/小时、IP 20 次/小时；登录邮箱 5 次失败/15 分钟、IP 30 次失败/15 分钟；刷新 family 10 次/分钟、IP 60 次/分钟；`GET /me` 用户 120 次/分钟；429 与 503 均带至少 1 秒 `Retry-After`。

本轮实现记录当时未连接或写入 PostgreSQL/Redis，未启动服务或 worker，未发出 HTTP/SMTP 请求，未应用/回滚迁移，未运行自动化测试或手工验收，未提交/暂存/推送。A2 支持基线为当前 M0 收口后的 `schema.sql`（含版本列与 `registration_idempotency`）再应用 A1 邮件发件箱迁移；M0 收口前旧库升级不在支持范围，缺表、缺列或权限不足时认证端点返回 503。

最小隔离验收建议（需另行授权，预计 30–45 分钟）：

1. 只使用一次性 PostgreSQL 16、Redis 7 与本地 MailHog，不连接共享开发库；先应用 `schema.sql` 与 A1 迁移 `up`，核对 `users.version`、`sessions`、`registration_idempotency`、`email_outbox` 及权限，记录可恢复备份点。
2. 设置一次性 A1/A2 测试密钥，启动服务端与邮件 worker；用合成邮箱走 `/auth/codes` 取得 REGISTER/RESET_PASSWORD 验证码，核对 MailHog 与数据库密文/摘要不可读。
3. 注册幂等：同一 challengeId+Idempotency-Key+同一请求重复 201 返回原 TokenPair 与原会话，不重复建号/会话；同键换请求体 409 IDEMPOTENCY_CONFLICT；刷新或登出后重放 409 EMAIL_TAKEN；错误验证码连续 5 次后第 6 次 INVALID_CODE 且 attempts=5 已提交；未验证挑战不泄露邮箱是否存在。
4. 登录：正确密码 200；账号不存在与错误密码均 401 INVALID_CREDENTIALS；同邮箱第 6 次失败 429、IP 第 31 次失败 429，`Retry-After` 为整数。
5. 刷新：有效刷新 200 且旧 refresh 失效；旧凭据重放撤销整个 family 并 401；绝对期限不因轮换延后；并发刷新只允许一个 family 活跃，重放路径提交撤销。
6. 登出/重置：登出后当前 access token 的 `/me` 401、重复登出 401；重置后旧密码登录 401、新密码 200、旧 access/refresh 均失效且全部会话 revoked_at 非空。
7. `GET /me`：有效 200、撤销/轮换 sid 401、第 121 次/分钟 429；429/503 均带 `Retry-After`；检查日志不含密码、验证码、令牌、完整邮箱、连接串。
8. 停止本任务启动的进程，删除一次性数据库/Redis 容器、临时密钥与测试数据；不触碰共享依赖或真实邮箱。验收完成后按内容拆分提交并推送 `origin/dev`，提交前逐文件检查。

### M1 A2 独立审核（2026-12-06）

独立审核任务 `task_feb1e9f2d78b` 使用 `opencode-go/deepseek-v4.1-flash#max`，静态复核了六个端点与机器契约、验证码计数的事务提交、注册幂等、JWT 与依赖。审核方类型检查通过。验收结论为暂缓，当前工作树未提交、未推送。

- A2 登录的限流检查与计数分两次执行，并发失败可能超过每邮箱 5 次、每 IP 30 次。A2 限流另有剩余不足 1 秒时延长窗口的问题。
- 旧 refresh 凭据重放与活跃凭据轮换并发时，会话族撤销可能漏掉刚插入的会话。
- 实施记录中的构建产物早于最终源码，修复后需对最终工作树重建。当前仓库包含 M0 收口后的初始 DDL 和 A1 邮件迁移，缺少 M0 收口前的数据库升级路径。后续用户已明确本阶段不兼容旧库。
- 用户已确认验证码扣次条件，当前实现与决定一致。随后批准修复和最小范围隔离验收，确认成功登录保留已累计的失败次数。A2 支持按当前 M0 收口后的基线与 A1 迁移初始化的数据库，M0 收口前旧库升级不在支持范围。独立审核时未执行隔离验收。

### M1 A2 并发修复与隔离验收（2026-12-06）

承接 `task_2f1f466ba23b`，修复独立审核 `task_feb1e9f2d78b` 的 A2 阻断。实施前用 Orca `worker-show` 核对本轮派发为 agent `opencode`、请求与生效模型均为 `opencode-go/deepseek-v4.1-flash#max`；OpenCode `session_v2` 的 `model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`。本轮只改 A2 并发实现与本地七文档，未改接口、字段、错误码、迁移或依赖，未暂存、提交、推送。

已改文件：

- `server/src/auth/auth-rate-limit.service.ts`：登录改为单个 Lua 原子检查并预占邮箱/IP 两个失败计数槽；每次尝试生成唯一令牌，错误密码保留，成功登录仅移除本次令牌；窗口按令牌到期时间清理。通用 consume 脚本只在 `TTL<0` 时补 TTL，`TTL=0` 返回 1 秒且不重置窗口。
- `server/src/auth/auth.service.ts`：登录接入预占/归还，依赖故障释放本次预占并保持 503；刷新事务的用户锁由 `FOR SHARE` 改为 `FOR UPDATE`，先用户后会话，与登录、密码重置一致。
- `docs/devpack_R0.1_rebuilt/` 的 README、ARCHITECTURE、DELIVERY、DECISIONS：同步实现、支持基线与验收证据；未新增平行文档。

实际命令与证据（`server/`，Node 24.18.0、npm 11.16.0）：

- `npm run typecheck` 退出 0；`npm run build` 退出 0；`dist/common/database-error.js` 含 `'28000'` 与 `'28P01'`。
- 一次性隔离环境：Docker Desktop 本机引擎，镜像 `postgres:16.16`、`redis:7.4.12-alpine`；容器使用唯一名称，仅绑定 `127.0.0.1` 高位端口，未连接共享 Compose 的 5432/6379。应用当前 `schema.sql` 成功；`node dist/migrations/run.js up` 成功应用 `1796369287925_email-outbox`；核对 `pgmigrations` 1 条、`jobs.email_outbox_id` 存在。
- 用合成密钥、合成账号与合成验证码夹具启动 `node dist/main.js`；HTTP 定向 harness 共 43 项断言全部通过，另执行 1 项 Redis 不可达检查。

精确场景与结果：

- 注册到 /me：合成 REGISTER 挑战注册返回 201 TokenPair；`GET /me` 返回 200，邮箱为规范化合成地址，version=1。
- 同邮箱并发：10 个错误密码并发，恰好 5×401 `INVALID_CREDENTIALS`、5×429 `RATE_LIMITED`；顺序第 6 次 429，`Retry-After: 900`；Redis 邮箱/IP 占位各 5。
- 同 IP 并发：40 个不同合成邮箱并发错误密码，恰好 30×401、10×429；Redis IP 占位 30；所有 429 的 `Retry-After` 为正整数。
- 成功保留失败：2 次错误密码后成功登录 200，邮箱/IP 占位仍为 2；第 3 次错误后为 3；再次成功 200 后仍为 3。模拟 15 分钟窗口到期后成功登录 200，新窗口占位 0；新窗口错误 1 次后成功 200，占位仍为 1，只释放本次占位。
- TTL=0：`/me` 计数置满且剩余 TTL=0 时返回 429 `RATE_LIMITED`、`Retry-After: 1`；Redis TTL 保持 0，未重置为 60 秒，随后按计划过期，下一次 `/me` 200。
- 刷新并发：在隔离库为目标 family 安装临时 `BEFORE INSERT` `pg_sleep(3)` 触发器作屏障；确认轮换插入处于 `PgSleep`、旧令牌重放请求等待用户行 `Lock` 后释放屏障。轮换返回 200，旧令牌重放返回 401 `INVALID_REFRESH_TOKEN`；该 family 活跃会话数为 0，轮换新会话 `revoked_at` 非空、`rotated_at` 为空；轮换返回的 access token 访问 `/me` 为 401。
- 同一 refresh token 并发：恰好 1×200、1×401；该 family 活跃会话数为 0。
- 依赖故障：API 指向不可达 Redis 端口时，登录返回 503 `SERVICE_UNAVAILABLE`、`Retry-After: 1`，不是 401 `INVALID_CREDENTIALS`。

未验证/未执行：未启动邮件 worker、MailHog 或 SMTP，未重跑 A1 发码全链路；未做压力、基准、全量回归、浏览器或 Android 验证；未验证锁等待超时、生产密钥轮换、PostgreSQL/Redis 进程崩溃后的恢复；未连接或迁移共享开发库/生产，未修改 Compose 或生产配置。本机 Docker Desktop 为运行一次性容器而启动，启动时既有共享容器自动恢复，但本任务未连接、未迁移或写入这些容器。

资源清理：停止 API 与 harness 进程；`docker rm -f` 删除本次创建的两个唯一命名容器；删除本次临时目录、合成密钥、配置与结果日志；未删除共享容器、卷、Compose 或其他仓库外资源。

### M1 A2 独立复审与交付（2026-12-06）

独立复审任务 `task_5352edcae7d5` 使用实际 `opencode-go/deepseek-v4.1-flash#max`，判定通过且无阻塞。复核了最终源码、构建证据和隔离验收结果。首次限流 TTL 边界断言受秒级观测影响，未改代码重跑后 43 项全部通过；另验证 Redis 不可达返回 503。初始 DDL 末尾关于绝对过期时撤销会话族的注释与当前实现措辞有出入，复审列为非阻塞。本阶段未复跑 A1 邮件全链路或全量测试，未迁移共享数据库。

提交 `69031c9` 锁定密码哈希与访问令牌依赖，提交 `9287b5e` 实现注册登录与会话管理。两个提交已推送至 `origin/dev`，本阶段接收。

### M1 B1 Android 认证接入前置切片（2026-12-07）

承接已推送的 A2 `9287b5e`，`dev` 与 `origin/dev` 一致，工作树初始干净。本切片只做 Android Manifest/调试网络静态配置、工具与依赖候选只读核对、B1 拆分和真机验收建议；未接入 Flutter 网络代码，未改 `mobile/pubspec.yaml` 或 `mobile/pubspec.lock`，未安装依赖或 APK，未启动服务/依赖，未发 HTTP/SMTP，未迁移，未暂存、提交或推送。

实施前用 Orca `worker-show` 核对派发 `ctx_98652c7cfcaa`：requested/effective 均为 `agent=opencode`、`model=opencode-go/deepseek-v4.1-flash#max`；OpenCode 会话导出 `model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`，与用户指定一致。

用户已确认 B1 范围：登录后最小账号页显示当前账号并可退出登录；认证界面暖白背景、`#7566D8` 紫色主色、系统字体；最终用已通过 USB 授权的 Android 真机 ADB 验收。B1 含发码、注册即登录、登录、刷新、登出、密码重置和最小账号页，不含个人日记本、日历、媒体、drift、workmanager 或 iOS。

已改文件：

- `mobile/android/app/src/main/AndroidManifest.xml`：加 `INTERNET` 与 `android:allowBackup="false"`；未改 applicationId、debug 签名、minSdk/compileSdk/targetSdk。
- `mobile/android/app/src/debug/AndroidManifest.xml`：仅 debug 加 `android:networkSecurityConfig="@xml/network_security_config"`，保留既有 debug `INTERNET`。
- `mobile/android/app/src/debug/res/xml/network_security_config.xml`：`base-config cleartextTrafficPermitted="false"`，仅 `127.0.0.1` 的 domain-config 允许明文；未设置全局 `usesCleartextTraffic`，未改 profile/release。
- `docs/devpack_R0.1_rebuilt/DELIVERY.md`、`DECISIONS.md`：本记录、工具基线、参数与依赖候选。

工具与静态检查（只读；未改机器 PATH、Flutter 全局配置或 SDK 安装）：

- `git status --short` 初始无输出；`git log --oneline -1` 为 `9287b5e feat：实现注册登录与会话管理`；`git branch --show-current` 为 `dev`。
- `& 'D:/softWare/flutter-3.50.1/bin/flutter.bat' --version`：Flutter 3.50.1 stable、Dart 3.14.0、DevTools 2.61.0、framework `ae9b586f34`（2026-11-18）。
- 未设置进程环境时 `flutter doctor -v` 报无法定位 Android SDK；在进程内设置 `JAVA_HOME=D:\softWare\jdk21`、`ANDROID_HOME`/`ANDROID_SDK_ROOT=D:\softWare\android-sdk` 后重跑：Android toolchain 通过，SDK 36.0.0、platform android-36、build-tools 36.0.0、许可已接受、JDK 21.0.12.1；设备识别为 Android 16/API 36 arm64。未记录序列号。
- `& 'D:/softWare/jdk21/bin/java.exe' -version`：Temurin 21.0.12.1 LTS。`adb version`：1.0.41 / 36.0.0。`adb devices -l`：单台 USB device。`adb shell pm list packages com.loveday.loveday`：无输出。`adb shell getprop ro.build.version.sdk`：36；`ro.product.cpu.abi`：arm64-v8a。
- `mobile/android/local.properties`、`gradlew`、`gradle-wrapper.jar` 本地不存在且均被 gitignore；Gradle 9.5.0-all 分发包缓存存在。Flutter 3.50.1 的 `gradle_utils.dart` 会在构建时注入 wrapper，`local.properties` 由 Flutter 生成；本轮未生成、未运行 Gradle。
- PowerShell `[xml]` 解析三份 XML：主 Manifest `INTERNET=True`、`allowBackup=false`；debug `networkSecurityConfig=@xml/network_security_config`；network config `base_cleartext=false`、唯一 domain `127.0.0.1`、`domain_cleartext=true`、`includeSubdomains=false`；三份 Manifest 均无 `usesCleartextTraffic`。
- `git diff --check` 无输出；`git diff --stat` 只列出两份 Manifest，`git status --short` 另有未跟踪的 `mobile/android/app/src/debug/res/`；`mobile/android/app/build.gradle.kts`、`pubspec.yaml`、`pubspec.lock` 无差异。
- 依赖核对命令（只读）：`Invoke-RestMethod https://pub.dev/api/packages/<name>` 取 latest 版本、SDK/Flutter 约束和依赖；`Invoke-RestMethod https://pub.dev/api/packages/<name>/score` 取发布者与平台标签；`Invoke-WebRequest https://pub.dev/api/archives/<name>-<version>.tar.gz` 后 `tar -xzf` 读取 `LICENSE`/`pubspec.yaml`；`Invoke-RestMethod -Method Post https://api.osv.dev/v1/query`（`{package:{name,ecosystem:"Pub"}}`）查已知漏洞；Tink 用 `Invoke-RestMethod https://repo1.maven.org/maven2/com/google/crypto/tink/tink-android/1.23.0/tink-android-1.23.0.pom` 和 HEAD jar 核对许可/依赖/字节。
- 本机 pub 缓存未发现这四个候选的已安装副本；依赖核对只用上述 pub.dev API、对应版本归档和 OSV 查询，未运行 `flutter pub get`、`flutter analyze`、构建或安装；精确版本、许可、归档字节、兼容与风险见[决策](DECISIONS.md#m1-b1-android-认证接入前置与依赖候选)。

API URL 注入方案（下一切片实现，不在本轮代码中）：

- 统一读取编译期常量 `LOVEDAY_API_BASE_URL`，构建参数为 `--dart-define=LOVEDAY_API_BASE_URL=...`；该值只含 scheme/host/port，不含 `/api/v1` 或查询串，请求路径统一加 `/api/v1`。只在参数中放非敏感地址，不放 token、账号或密钥。
- debug 真机回环：`--dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:3000`，配合 `adb reverse tcp:3000 tcp:3000`；服务端当前监听 3000。
- 正式构建：`--dart-define=LOVEDAY_API_BASE_URL=https://<部署域名>`；具体域名待部署确定，不写死占位生产地址。
- 解析时校验绝对 URI、无 userinfo/query/fragment；release 拒绝非 HTTPS；debug 仅允许 HTTPS 或 host 恰为 `127.0.0.1` 的 HTTP。缺省或启动失败策略在下一切片实现时明确。
- `flutter test --dart-define=LOVEDAY_API_BASE_URL=...` 可使用同一参数；接口测试和真机测试均不把地址或 token 写入仓库。

### B1 最小代码拆分（2026-12-07 已按此实施）

| 顺序 | 文件/层 | 最小内容 |
|---|---|---|
| 1 | `mobile/pubspec.yaml`、`mobile/pubspec.lock` | 经用户批准后加入 `flutter_riverpod`、`dio`、`go_router`、`flutter_secure_storage` 的精确版本；不引入 drift/workmanager，不改其他依赖 |
| 2 | `mobile/lib/core/config/app_config.dart` | 读取并校验 `LOVEDAY_API_BASE_URL`；release 仅 HTTPS，debug 仅 HTTPS 或 `127.0.0.1` HTTP |
| 3 | `mobile/lib/core/network/api_client.dart` | Dio `BaseOptions`、超时、JSON、Authorization、401 单飞刷新、只重试一次、429/503 读取 `Retry-After`、错误码到用户提示的集中映射 |
| 4 | `mobile/lib/features/auth/auth_api.dart` | `/auth/codes`、`/auth/register`、`/auth/login`、`/auth/refresh`、`/auth/logout`、`/auth/password/reset` 请求与 DTO；注册请求带客户端生成的 16–128 字符 `Idempotency-Key` |
| 5 | `mobile/lib/features/auth/session_store.dart` | `flutter_secure_storage` 保存刷新凭据、注册幂等键/challengeId；access token 只在内存；登出、刷新失败或 `resetOnError` 清空后回到未登录 |
| 6 | `mobile/lib/features/auth/auth_controller.dart` + providers | 启动恢复、登录、注册即登录、密码重置、登出、单飞刷新和 `unauthenticated/authenticating/authenticated/error` 状态 |
| 7 | `mobile/lib/app/theme.dart` | 暖白背景、`#7566D8` 装饰、白字正文 `#6A5BC8`、系统字体（不设 `fontFamily`）、48dp 触控目标；不引入外部字体 |
| 8 | `mobile/lib/app/router.dart` | `go_router` 的 `/auth` 与 `/account`，按登录态 redirect；不做深链、不把 token 放 URL |
| 9 | `mobile/lib/features/auth/auth_page.dart` | 登录/注册/重置最小表单，加载、错误、重试状态；placeholder 只写动作，不加格式说明或辅助文案 |
| 10 | `mobile/lib/features/account/account_page.dart` | `GET /me` 显示当前账号（规范化邮箱）、加载/错误/重试、退出登录 |
| 11 | `mobile/lib/main.dart` | `WidgetsFlutterBinding.ensureInitialized()`、`ProviderScope`、应用入口；不保留计数器示例 |

注册重试复用同一幂等键；`EMAIL_TAKEN` 保留邮箱并引导登录，`IDEMPOTENCY_CONFLICT` 换新键并提示重新加载，`INVALID_CODE` 保留已输入内容。不纳入 B1：个人日记本、日历、媒体、drift、workmanager、账号删除/导出、iOS、后台任务、全局明文、未确认的设置项或入口。

### B1 真机最小验收建议（未执行，需另行授权）

预计 30–45 分钟；使用一次性隔离 PostgreSQL/Redis/MailHog、合成账号和本机回环 API，不连接共享 Compose、共享库、真实邮箱或生产 SMTP。

1. 以唯一容器名启动一次性 PostgreSQL 16、Redis 7、MailHog，仅绑定 `127.0.0.1` 高位端口；对一次性库应用当前 `schema.sql` 与 A1 邮件迁移，设置一次性合成密钥、`MAIL_FROM`，启动 API 与邮件 worker，核对 readiness。记录可恢复备份点，不触碰现有 5432/6379。
2. `adb reverse tcp:3000 tcp:3000`；用 `--dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:3000` 构建并安装 debug APK。确认暖白背景、紫色主色、系统字体、加载/错误状态，不出现白屏。
3. 发码/注册即登录：用合成邮箱请求 `REGISTER` 验证码，从 MailHog 读取验证码，输入密码完成注册；确认 201 TokenPair 后直接进入账号页，服务端只建一个账号一个会话，MailHog 只收到该合成邮件。
4. 账号页：`GET /me` 返回的规范化邮箱与注册邮箱一致；确认加载、错误、重试路径，页面不显示密码、验证码、token 或内部错误码；检查服务端日志不含密码、验证码、token 或完整邮箱。
5. 重开恢复：强制停止并重开应用；确认从安全存储读取刷新凭据、只发一次刷新请求后恢复账号页，不闪现登录页；`run-as` 检查应用数据时只记录键名/是否存在，不输出 token 明文。
6. 单次刷新：冷启动和重开各只发一次 `/auth/refresh`，不出现同一启动两次刷新；刷新后旧 access token 不再使用。服务端轮换与旧刷新凭据重放已由 A2 隔离验收覆盖，B1 不手工复制或输出 token；若账号页提供下拉/重试，可在访问令牌 15 分钟过期后快速连续触发两次受保护请求，确认只发一次刷新，15 分钟等待需单独批准。
7. 登出与登录：点击退出登录；确认服务端撤销当前会话、应用清空安全存储并回到登录页，返回键不能恢复账号页；再用同一合成账号和密码登录，确认账号页恢复。旧刷新凭据重放由 A2 覆盖，不在真机上复制 token。
8. 重置：请求 `RESET_PASSWORD` 验证码，从 MailHog 读取并设置新密码；确认服务端撤销全部会话、应用回到登录页，旧密码失败、新密码成功，旧访问/刷新凭据失效。
9. 负向检查：debug 构建若把地址改成 `http://<局域网 IP>:3000`，明文应被 network security config 拒绝；release 构建使用 `http://` 应被应用配置或系统拒绝。该负向检查只用于验收，不写入正式配置。
10. 清理：`adb reverse --remove tcp:3000`，卸载测试 APK，停止 API/worker，删除一次性容器、数据库、合成邮件和临时密钥；不删除共享容器、卷或其他应用数据；不输出完整邮箱、token、序列号或密钥。

### B1 所缺授权与待验证项

本节记录 2026-12-07 前置切片当时的授权边界；四个精确版本、`pubspec.yaml`/锁文件、`flutter pub get`、`flutter analyze` 和 debug 构建已在同日 B1 实施切片获得批准并完成，证据见下文“M1 B1 Android 认证实施”。仍未获授权或未执行：`adb reverse`、安装 APK、操作 USB 真机、启动一次性 PG/Redis/MailHog、应用迁移、启动 API/worker、发送合成 HTTP/SMTP、超过 10 分钟的真机测试、在 `test/` 新建测试子目录或运行全量测试。

- 未验证：`adb reverse` 回环链路和负向明文拒绝；Android 12+ 设备迁移与 `allowBackup=false` 的实际效果；Keystore 失效/`resetOnError` 的真实行为；单飞刷新并发；系统字体、对比度、字体缩放和触控目标；真实 APK 安装与全部页面流程。
- 前置切片明确未做：未启动服务、PG/Redis/MailHog，未迁移，未发码/发请求/发邮件，未安装 APK，未添加 `adb reverse`，未触碰共享环境或其他 App 数据，未暂存、提交或推送。

### M1 B1 API 配置与认证响应模型切片（2026-12-07）

承接 `9287b5e` 与未提交的 B1 Android 前置配置（两份 Manifest 与 `debug/res/xml/network_security_config.xml`），保持这些改动不变。本切片只新增 `mobile/lib/core/config/app_config.dart` 与 `mobile/lib/features/auth/auth_models.dart`，未写网络、路由、Widget、共享服务端或测试脚手架；未改 `mobile/pubspec.yaml`/`mobile/pubspec.lock`，未安装依赖或 APK，未启动服务/依赖，未发 HTTP/SMTP，未迁移，未操作真机，未暂存、提交或推送。

实施前核对派发 `ctx_55bfb65558fd`：`orca orchestration worker-show --dispatch ctx_55bfb65558fd --json --full` 的 `startOptions.launch.requested/effective` 均为 `agent=opencode`、`model=opencode-go/deepseek-v4.1-flash#max`；`orca agent list --json` 中本会话 `dca557c9-1ea8-42a5-93ea-82bed3b7de0a` 为 `agent=opencode`。本机 OpenCode `session_v2` 中目录为 `dev-3`、标题为“LoveDay B1 配置与认证模型”的 `ses_db1f12892ffemRv5eMVMxLTEZr`，其 `model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`；该表 `agent` 列为空，agent 身份取自 Orca 记录。

已新增：

- `app_config.dart`：`lovedayApiBaseUrl` 由 `String.fromEnvironment('LOVEDAY_API_BASE_URL')` 读取，缺省为空；`AppConfig.fromEnvironment()` 只接受绝对 origin，拒绝缺少 scheme/authority/host、userinfo、query、fragment、任何非空路径（含 `/`）和越界端口。任何构建允许 HTTPS；仅 debug 构建允许 host 恰为 `127.0.0.1` 的 HTTP；其余配置抛出不带地址或值的 `AppConfigException`，由后续入口统一处理。`apiBaseUrl` 保持 origin，`/api/v1` 仍由后续 API client 拼接。
- `auth_models.dart`：新增不可变 `CodeSent`、`TokenPair`、`User` 及各自唯一的 `fromJson` 边界解析；字段严格对应 `openapi.yaml` 与 server DTO（`CodeSent` 的 `expiresIn=600`，`TokenPair` 的 `tokenType=Bearer`、`expiresIn=900`，`User` 的 `version>=1` 与 ISO 8601 `createdAt` 转为 `DateTime`）。解析失败只抛通用 `FormatException`，不含 token、邮箱或原始响应；未添加 `toString`，不输出 token 或账号。

静态检查（只读）：

- `& 'D:/softWare/flutter-3.50.1/bin/cache/dart-sdk/bin/dart.exe' format lib/core/config/app_config.dart lib/features/auth/auth_models.dart` 退出 0，格式化 2 个文件（1 个有调整）；因缺 `mobile/.dart_tool/package_config.json`，仅警告无法解析 `analysis_options.yaml` 的 `package:flutter_lints/flutter.yaml`。
- `& 'D:/softWare/flutter-3.50.1/bin/cache/dart-sdk/bin/dart.exe' analyze lib/core/config/app_config.dart lib/features/auth/auth_models.dart` 退出 0，`No issues found!`；两个文件只依赖 Dart 核心库，不受缺失 Flutter 包配置影响。作为对照，`dart analyze lib/main.dart` 因 `package:material_ui` 无法解析报 34 项，证明现有依赖尚未安装/解析；未运行 `pub get`。
- 按本切片任务口径，四个依赖的精确版本与隔离联调时长仍待用户回复；本切片未引入新依赖，未改锁文件。

剩余：`api_client`、`auth_api`、`session_store`、`auth_controller`、主题、路由、认证/账号页面和入口接入；入口需捕获 `AppConfigException` 并显示无敏感信息的失败状态；依赖获批后仍需 `pub get`、构建与真机验收。上述代码、依赖、`analyze` 与 debug 构建已由 2026-12-07 实施切片完成；真机验收仍待后续授权。

### M1 B1 Android 认证实施（2026-12-07）

承接 `task_236f8c8a1656`、派发 `ctx_81d0960591ba`，基线 `9287b5e` 与未提交的前置 B1 Android 配置、`AppConfig`/认证响应模型切片。实施前用 Orca `worker-show --dispatch ctx_81d0960591ba --json --full` 核对 `startOptions.launch.requested/effective` 均为 `agent=opencode`、`model=opencode-go/deepseek-v4.1-flash#max`；`orca agent list --json` 中本会话 `1dce5d2b-3ea9-44bb-9bcb-edc6157a1e8b` 为 `agent=opencode`；本机 OpenCode `session_v2` 中标题“实施 M1 B1 Android 认证”、目录 `dev-3` 的 `ses_db1e7f609ffeI6lhniwoBoL7BQ`，其 `model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`。

用户已批准 `mobile/pubspec.yaml`/`pubspec.lock` 精确锁定四个直接依赖，不新增 drift、workmanager、测试工具或额外插件，不升级原有依赖。本切片未改 `server/`、数据库契约、迁移、生产发布配置、`openapi.yaml` 或错误码表。

已写/已改文件：

- `mobile/pubspec.yaml`、`mobile/pubspec.lock`：新增 `flutter_riverpod: 3.5.0`、`dio: 5.11.1`、`go_router: 18.1.5`、`flutter_secure_storage: 11.2.0`；`material_ui` 与 `cupertino_icons` 保持原约束，锁文件未升级既有版本。锁文件从 32 增至 76 个条目，新增 44、移除 0、版本变化 0，`sdks` 仍为 Dart `>=3.14.0`、Flutter `>=3.47.0`。
- `mobile/lib/core/network/api_client.dart`、`api_exception.dart`：Dio `/api/v1/` 基础地址、超时、JSON、Authorization、401 单飞刷新与单次重放、晚到旧 access 比较、429/503 `Retry-After` 解析、错误码集中中文提示；不记录请求头、正文或凭据。
- `mobile/lib/features/auth/auth_api.dart`：发码、注册（`Idempotency-Key`）、登录、刷新、登出、密码重置和 `GET /me`；响应经既有 `auth_models.dart` 严格解析。
- `mobile/lib/features/auth/session_store.dart`：单个安全存储记录 `loveday.session.v1`，保存 refresh、`rotationPending` 和注册幂等元数据（key、challengeId、savedAt，10 分钟过期）；不保存 access、密码、验证码或邮箱；读写经串行队列，支持按 refresh 值条件清理。
- `mobile/lib/features/auth/auth_controller.dart`：启动恢复、注册即登录、登录、重置、登出、`GET /me`、单飞刷新、会话代号与互斥、`Retry-After` 状态；access 只在内存。
- `mobile/lib/features/auth/auth_page.dart`：登录/注册/重置最小表单，邮箱发码与 202 受理态、60 秒重发倒计时、加载/错误/重试/离线提示；保留注册重试输入；`EMAIL_TAKEN` 切登录、`IDEMPOTENCY_CONFLICT` 清键、`INVALID_CODE` 保留内容。
- `mobile/lib/features/account/account_page.dart`：`GET /me` 最小账号页，显示规范化邮箱与昵称，加载、错误、重试和退出登录；退出失败保留会话并显示可重试结果。
- `mobile/lib/app/theme.dart`、`router.dart`、`retry_action_button.dart`：暖白背景 `#FAF7F2`、装饰紫 `#7566D8`、白字主色 `#6A5BC8`、系统字体、48dp 控件；`/auth` 与 `/account` 按登录态 redirect，恢复期间显示加载态；`Retry-After` 倒计时按钮。
- `mobile/lib/app/app_providers.dart`、`mobile/lib/main.dart`：`ProviderScope`、配置注入、`AppConfigException` 受控错误页；移除计数器示例。

依赖与安全证据（`mobile/`，Flutter 3.50.1、Dart 3.14.0、Windows x64）：

- 43 个新增宿主包按锁定版本查询 OSV 均为 0 个已知通告；`dio 5.11.1` 的 OSV 版本查询为空，历史 CRLF 通告只影响 `<5.0.0`。新增许可为 BSD、MIT 或 Apache-2.0，未发现 GPL/AGPL；`flutter_web_plugins` 为 Flutter SDK 包。Pub 包不带 `preinstall`/`install`/`postinstall` 脚本。
- `flutter_secure_storage` 的 Android 依赖 `com.google.crypto.tink:tink-android:1.23.0`（Apache-2.0，JAR 3,320,451 字节）由 Gradle 缓存解析，OSV 0；AndroidX annotation、Gson、jsr305、error-prone 由 Gradle 传递解析，未做完整法律/供应链审计。
- Android 原生风险：`flutter_secure_storage_windows → path_provider → path_provider_android 2.3.1` 带入 `jni 1.2.1`/`jni_flutter 1.1.0`，二者被标记为 `native_build`，`jni` 的 Gradle 使用 CMake。构建前 NDK `28.2.13676358` 已存在，SDK 无 CMake。执行会话未收到单独授权，仅收到 Orca 的自动提示，构建由 AGP 自动安装 `CMake 3.22.1`（`D:\softWare\android-sdk\cmake\3.22.1`），未改 Gradle 9.5.0、AGP 9.3.1 或依赖版本。 用户在对话中明确允许此次官方 SDK 安装。PM 已发送授权，Orca 回报执行会话结束前未收到该消息。
- 最终 debug APK 含 `lib/arm64-v8a/libdartjni.so`、`lib/armeabi-v7a/libdartjni.so`、`lib/x86_64/libdartjni.so`；`libflutter.so` 只含 arm64。`--target-platform android-arm64` 未限制 jni 的三种 ABI 打包，release 体积/R8 未验证。

实际命令与结果：

- `flutter pub get`：成功，解析新增 44 个依赖；未运行 `pub upgrade`。
- `flutter analyze`：初次 1 条 `prefer_initializing_formals`，修复后 `No issues found!`；会话安全收口和字段清理后再次对最终代码运行，`No issues found!`（约 14 秒）。未运行自动化测试，未新增 `test/` 目录。
- `flutter build apk --debug --no-pub --target-platform android-arm64 --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000`：第一次 `assembleDebug` 265.7 秒，期间自动安装 CMake 3.22.1；最终源码增量重建 28.2 秒，退出 0。
- 最终 APK：`mobile/build/app/outputs/flutter-apk/app-debug.apk`，97,877,821 字节，SHA-256 `5A269DD98F7884AF266DBBE8E45AE52D1FCFDB2B65BECA6B173AEA68C15494B3`。
- Manifest 合并静态核对（`packaged_manifests/debug/processDebugManifestForPackage/AndroidManifest.xml`）：package `com.loveday.loveday`，minSdk 26，targetSdk 36，`INTERNET` 存在，`allowBackup=false`，`networkSecurityConfig=@xml/network_security_config`，无 `usesCleartextTraffic`。对 APK 内资源执行 `aapt2 dump xmltree --file res/xml/network_security_config.xml`：`base-config cleartextTrafficPermitted=false`，唯一 domain-config 为 `127.0.0.1`、`cleartextTrafficPermitted=true`、`includeSubdomains=false`。
- `git status` 只包含本切片及前置切片的预期未跟踪/修改文件；未暂存、提交或推送。

已实现行为：

- 发码：POST `/auth/codes`，202 显示“验证码请求已受理”，60 秒重发倒计时；不假设邮件已到达。
- 注册：保存 32 字符随机幂等键与 challengeId；同一挑战重试复用键；201 自动登录；`EMAIL_TAKEN` 清键、保留邮箱并切登录；`IDEMPOTENCY_CONFLICT` 清键/验证码并要求重新发码；`INVALID_CODE` 保留输入。
- 登录/重置：登录成功 201/200 TokenPair 自动进入账号页；重置成功回登录并提示；登录、重置和注册失败保留可修改输入，429/503 按 `Retry-After` 禁用重试。
- 会话：启动读 refresh 只刷新一次，恢复期间不闪登录表单；并发受保护请求共享刷新；每请求最多重放一次；晚到旧 access 401 不重复刷新；无效 refresh 遣散会话；网络不确定不重试旧 refresh；429/503 保留会话并延后重试。
- 登出：成功或 401 清除安全存储并回登录；网络/429/503 保留会话、显示“服务器尚未确认退出”的可重试结果，不宣称服务器已撤销。
- 注册幂等键/challengeId 只存安全存储；不存密码或验证码；access 只在内存；不记录凭据、完整邮箱、验证码、敏感头/体。

未验证/未执行（本切片范围外）：

- 未安装 APK、未 `adb reverse`、未连接 USB 真机、未启动服务器或一次性 PG/Redis/MailHog、未发 HTTP/SMTP、未应用迁移、未运行 A1/A2 验收。
- 未在运行时验证页面视觉、系统字体缩放、48dp 触控、加载/离线/倒计时、Keystore 读写/`resetOnError`、并发刷新、晚到 401、Token 轮换替换、网络不确定遣散、退出失败重试和账号页/路由返回栈。
- 未构建 release、未验证 R8/混淆、`dataExtractionRules`、Android 12+ 设备迁移、正式签名；未验证 iOS；未新增测试或运行全量测试。
- B1 用户已授权的一次性后端 + USB 真机联调（含重开 App 验证轮换）由后续切片单独执行和记录；本切片不宣称已完成 B1 验收。

### M1 B1 真机最小联调验收（2026-12-07）

承接 `task_236f8c8a1656` 的最终 debug APK，按用户已批准的 30–45 分钟最小隔离范围执行。实施前用 Orca `worker-show --dispatch ctx_ac002d7d7dbd --json --full` 核对 `startOptions.launch.requested/effective` 均为 `agent=opencode`、`model=opencode-go/deepseek-v4.1-flash#max`；本机 OpenCode `session_v2` 中标题“dev-3 M1 B1 真机最小冒烟”的会话模型为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`。

环境与实际边界：

- 最终 APK 为 `mobile/build/app/outputs/flutter-apk/app-debug.apk`，97,877,821 字节，SHA-256 `5A269DD98F7884AF266DBBE8E45AE52D1FCFDB2B65BECA6B173AEA68C15494B3`，与 B1 实施记录一致。安装前 `pm list packages com.loveday.loveday` 无输出、`adb reverse --list` 为空；单台 USB 真机为 Android 16/API 36、arm64-v8a。仅在该包未安装时安装本次 APK，未覆盖已有实例或清数据。
- 一次性容器均使用唯一名称：`loveday-b1-1207-811b-pg`（postgres:16.16）、`loveday-b1-1207-811b-redis`（redis:7.4.12-alpine）、`loveday-b1-1207-811b-mailhog`（mailhog:v1.0.1），仅绑定 `127.0.0.1` 的 55432/56379/58025/58026 高位端口；数据库为 `loveday_b1_1207_811b`，应用 `schema.sql` 后 15 张表（含 `pgmigrations`），`node dist/migrations/run.js up` 成功应用 `1796369287925_email-outbox`，核对 `pgmigrations` 1 条、`email_outbox` 和 `jobs.email_outbox_id` 存在。一次性密钥、合成账号和配置仅存在临时目录，未进入仓库。
- API 与发信 worker 使用同一 `server/dist/app.module.js` 和中间件，由不进 Git 的临时入口仅把监听地址改为 `127.0.0.1:53043`；`GET /api/v1/health` 返回 200 和 `{"status":"ok"}`。未修改 `server/src`、共享服务、防火墙或生产配置；Docker Desktop 启动时既有共享容器自动恢复，但本任务未连接、未迁移或写入这些容器。
- Windows TCP 排除范围 52943–53042 包含 53000，直接绑定 `127.0.0.1:53000` 返回 `EACCES`；未修改排除范围或防火墙。验收使用 `adb -d reverse --no-rebind tcp:53000 tcp:53043`，设备侧仍访问 APK 内置的 `http://127.0.0.1:53000`，仅主机侧映射到 53043。

最小流程与结果：

- 发码与注册即登录：`REGISTER` 发码返回 202，MailHog 收到 1 封，数据库同一事务存在验证码、加密发件箱和 `SEND_EMAIL` 作业（worker 后 `DONE`、attempts 1）；注册返回 201 并直接进入账号页，`GET /me` 200，显示规范化合成邮箱。数据库 users 1、active sessions 1、registration_idempotency 1、已消费验证码 1。
- 重开恢复：强制停止并重开 App，从安全存储恢复账号页，早期画面仅见 Flutter 启动页、未闪现登录表单；服务端日志 `refresh token rotated` 恰好 1 次，`GET /me` 200。数据库 sessions 总数 2、活跃 1、已轮换 1、已撤销 1，两段会话绝对到期时间一致。
- 退出与密码登录：退出登录返回 204，App 回到登录页，活跃会话 0；同一合成账号用密码登录返回 200 并恢复账号页，活跃会话 1。
- 密码重置：`RESET_PASSWORD` 发码返回 202，MailHog 总数增至 3；重置返回 204，全部会话撤销（活跃 0），App 回到登录页并提示“密码已重置，请登录”。旧密码登录返回 401 并显示“邮箱或密码错误”，新密码登录返回 200 并恢复账号页。
- 汇总：最终 users 1、sessions 总数 4（活跃 1、已撤销 3）、verification_codes 3（全部已消费）、email_outbox 3、jobs 3 个 `DONE`、MailHog 3 封；API 日志 `user registered` 1、`user logged in` 2、`session logged out` 2、`password reset completed; sessions revoked` 1、`email delivered` 3。HTTP 状态计数为 200=8、201=1、202=3、204=3、401=1，无 5xx。登录、刷新、登出、重置和 `/me` 均按契约返回，账号页显示暖白背景、紫色主标题和系统字体。
- 日志核对：API 与 worker 日志未出现合成账号、密码、验证码、access/refresh token、Bearer 凭据或数据库连接串；日志只保留请求方法、状态、requestId 及必要的用户/会话/挑战标识。未主动制造 429/503 长窗口或压测，相关提示沿用既有 `Retry-After` 实现与 A2 隔离结果。

未验证/未执行：未运行 A1/A2 全量回归、自动化测试、release 构建、iOS、负向明文拒绝、Keystore 失效/`resetOnError`、15 分钟访问令牌过期、并发刷新、备份恢复或 Android 12+ 迁移；只覆盖单台 arm64 USB 真机和本任务的最小正向流程。429/503 的界面倒计时未在真机主动触发。

清理：已移除本任务新增的 `adb reverse tcp:53000`，卸载本次安装的测试 APK（卸载后 `pm list packages` 无该包），删除设备上的临时 UI dump；停止本任务启动的 API/worker，`docker rm -f -v` 删除三个一次性容器，删除临时目录、一次性密钥、合成数据、日志与截图。既有共享容器、卷和映射保留未动；Docker Desktop 保持运行。未暂存、提交或推送，`git status` 仍只包含既有 B1 工作树改动。

### M1 B2 独立审核与交付（2026-12-07）

独立审核任务 `task_87efb2ee2570` 实际使用 `opencode-go/deepseek-v4.1-flash#max`，结论为可接收、无阻塞。审核覆盖 19 个提交文件，复用最终 `flutter analyze`、debug APK、Manifest 合并和 USB 真机隔离证据。两批提交 `c6e7166`（锁定 Android 认证依赖）与 `4102fac`（接入 Android 注册登录与安全会话）已推送至 `origin/dev`。

已知非阻塞项，保留为后续修复：

- 应用进程退出后，安全存储仍有注册挑战与幂等键，但注册页未恢复该挑战。后续补进程退出并重开后的注册重试，确认复用原键、不重复建号。
- 已恢复可点的重试按钮遇到与前次相同的 Retry-After 值时，不会再次禁用。后续补两次相同 429 或 503 退避值的最小验证。

上述两项已由本节下方的修复记录处理。

本次未主动触发真机 429/503，未等访问令牌自然过期，未跑 release 或全量回归。正式签名、release R8、设备到设备迁移的数据提取规则及相关验证留待发布前。构建安装的 CMake 3.22.1 与授权消息的投递情况见实施记录。

### M1 B2 P2 修复与最小回归（2026-12-07）

承接 `task_07dac3b1e30e`、派发 `ctx_145a215d5d0b`，基线 `4102fac`。实施前用 Orca `worker-show --dispatch ctx_145a215d5d0b --json --full` 核对 `startOptions.launch.requested/effective` 均为 `agent=opencode`、`model=opencode-go/deepseek-v4.1-flash#max`；本机 OpenCode `session_v2` 的 `ses_db0806388ffeEfVK02y1eP6O9F` 记录 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`。本轮只改 Android 认证与重试调用链，未改接口、错误码、安全存储格式、数据库或依赖，未暂存、提交、推送。

已改文件：

- `mobile/lib/features/auth/auth_controller.dart`：新增读取持久化注册挑战的公开方法，复用既有待注册读取、10 分钟过期与清理逻辑，并加注册元数据代次，避免迟到读取覆盖新发码或清理结果；为恢复、资料、退出三条 `Retry-After` 路径分别记录响应代次。
- `mobile/lib/features/auth/auth_page.dart`：进入注册页时恢复有效挑战；新发码、切换模式、清空挑战和销毁组件递增代次，迟到读取不得覆盖；注册提交不再仅依赖同进程 `_registerChallengeId`，真实请求仍由控制器读取原 challengeId 与持久化幂等键。未存密码或验证码。
- `mobile/lib/app/retry_action_button.dart`、`mobile/lib/features/account/account_page.dart`：按钮除 `retryAfterSeconds` 外比较独立响应代次；普通重建、加载和计时回调不改变代次，同一 `Retry-After` 的新 429/503 会重新禁用。

验证（仅本轮授权的最小范围）：

- `docs/test/b2_p2_auth_regression_test.dart`（忽略目录内的临时单文件，未提交，执行后删除）：`flutter test ../docs/test/b2_p2_auth_regression_test.dart --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000`，2 个 `flutter_test` 用例通过（约 1 秒）。用例一销毁并重建 Provider 容器、保留合成安全存储记录，进入注册页后核对真实 UI 提交只发一次注册请求（无额外发码），复用原 challengeId 与原 Idempotency-Key；用例二对退出登录连续返回两次相同 `Retry-After: 2` 的 429，核对每次响应后按钮禁用、2 秒后恢复，普通重建不续期。未使用持久化测试框架、未新增依赖。
- `flutter analyze`：最终 `No issues found!`（18.4 秒，退出 0）。
- `flutter build apk --debug --no-pub --target-platform android-arm64 --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000`（JDK 21 / Android SDK 36 / 现有 CMake）：退出 0，增量 Gradle 96.3 秒；APK `mobile/build/app/outputs/flutter-apk/app-debug.apk`，132,150,027 字节，SHA-256 `8B38129239C20D95782D07E86F9169468109B5701B99149BD6E5F34ABFF14EE0`。未安装 APK、未做 release。

未验证/未执行：未连真实或共享服务，未在真机强制结束进程重开或触发真实 429/503，未跑完整、集成或全量测试，未验证服务端邮箱与挑战绑定行为，未构建 release。独立审核与逐文件提交由 PM 处理；本轮未暂存、提交或推送。

独立复审 `task_43334997a6c1`（`ctx_92cbf543aaa9`）实际使用 `opencode-go/deepseek-v4.1-flash#max`，结论通过、无阻塞。复核四个改动文件、两条定向用例、最终静态分析及 APK 散列，未重跑。真实进程结束后的 Keystore 恢复、真机 429/503 与资料和会话恢复入口的退避路径未补运行用例，按本轮最小范围保留边界。提交 `d659785` 已推送至 `origin/dev`，两项问题已关闭。

## M2 个人文字日记与月历

用户确认按个人本、日记与月历 API、Android 日记页面、本地草稿与前台同步、独立收口的顺序交付。承接 `dev@d659785`。Android 登录后默认进入时间线，月历和最近删除从个人本进入。恢复范围为删除后 30 天，过期拒绝恢复，物理清理与后续附件清理一起安排。真机开发与最小补测优先复用 USB ADB 和 Flutter 调试热重载，冷启动与原生变更按需重启或重建。

### M2-1 个人本

Run `run_72a18e598932`。先在注册事务中自动建唯一的个人本，再为已有有效 M1 账号补建，复用现有 notebooks 唯一所有者约束和 GET /notebooks 契约。补建不覆盖已有数据，回滚保留已建个人本。不引入新依赖，不在本阶段接入日记或 Android 页面。

验收优先用一次性隔离库的少量合成数据，确认新账号和注册重放仅有一个个人本、旧账号可重复补建而不改已有本、按登录账号隔离列表并校验游标。完成类型检查、构建和独立审核后，经提交清单核对推送 `origin/dev`。共享环境实际部署和迁移不在本轮范围。

### M2-1 个人本实现记录（2026-12-07）

承接已推送的 `dev@d659785`。实施前用 Orca `worker-show --dispatch ctx_7f8b9b16a201 --json --full` 核对本轮派发：requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；OpenCode 会话 `ses_db04d3565ffewNHQyQe8QZOFFv` 的 `session_v2.model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`，环境 `AI_AGENT=opencode`。本轮只改必要服务端与本地文档相关章节；未暂存、提交或推送。

已写/已改文件：

- `server/src/auth/auth.service.ts`：注册事务在账号后插入唯一 `PERSONAL` 本（Node UUID v4、`version=1`、`ACTIVE`）；既有注册重放路径不变；`authenticate` 改为可供 notebooks 服务复用。
- `server/src/database/schema.ts`、`server/src/app.module.ts`、`server/src/auth/auth-rate-limit.service.ts`、`server/src/common/api-error.ts`、`server/src/common/api-exception.filter.ts`：补 notebooks/notebook_members Kysely 类型、注册控制器与 provider、独立 120 次/分钟桶、`INVALID_CURSOR` 映射。
- `server/src/notebooks/`：新增只读 `GET /api/v1/notebooks` 的 DTO、service、controller；复用 Bearer + active `sid` 认证，按 owner/成员关系过滤，使用 HMAC 绑定当前用户的游标。
- `server/migrations/1796633600000_personal-notebooks.js`：node-pg-migrate CJS 迁移，应用生成 UUID、参数化插入、`NOT EXISTS` + `ON CONFLICT`，`down` 不删本或日记。
- 本地文档：README、ARCHITECTURE、API、DELIVERY、DECISIONS 更新 M2-1 状态、实现、回滚和证据；`schema.sql`、A1 邮件迁移、`openapi.yaml`、错误码表、依赖和锁文件未改。

实际命令与证据（`server/`，Node 24.18.0、npm 11.16.0）：

- `npm run typecheck` 退出 0；`npm run build` 退出 0。服务端没有 ESLint 配置或 lint script，`npm run lint --if-present` 无实际检查步骤，未把它记为 lint 通过。
- 一次性隔离环境：Docker Desktop 本机引擎，`postgres:16.16` 与 `redis:7.4.12-alpine` 唯一命名容器，仅绑定 `127.0.0.1` 高位端口（数据库 `loveday-m21-pg-9z36ytlz`/57972，Redis `loveday-m21-redis-9z36ytlz`/57973，库 `loveday_m21_9z36ytlz`），只使用合成数据。
- 先应用当前 `schema.sql`，再执行 `node dist/migrations/run.js up`，成功应用 A1 `1796369287925_email-outbox` 与 M2-1 `1796633600000_personal-notebooks`，`pgmigrations` 2 条。
- 补建：已有本保持原 ID `aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa` 与 `version=7`；无本的有效账号获得 UUID v4、`PERSONAL`、`version=1`、`ACTIVE`；已请求注销账号未建本；只有情侣本的账号仍获得个人本。执行 `node dist/migrations/run.js down 1` 再 `up` 后，个人本 owner、ID 与 version 均未变化，确认可重复。
- 定向 harness 使用进程内 Nest 认证/服务接口与受控验证码夹具，未启动 MailHog：35 行 PASS（含 1 行汇总）、无 FAIL。新注册 201 TokenPair；同键重放 201 且返回原 TokenPair，仅 1 个个人本、1 个会话、1 条重放记录。列表隔离：两用户各自只看到本人个人本与所属情侣本；归档情侣本显示 `ARCHIVED`，非成员本不可见；在个人本上插入异常成员行后另一用户仍不可见；`limit=1` 连续三页无重复；他人游标、伪造/篡改游标均 400 `INVALID_CURSOR`；未认证 401；`limit=101` 为 `VALIDATION_ERROR`。
- 事务失败：在隔离库临时创建 `notebooks` `BEFORE INSERT` 触发器使插入失败，注册返回 500 `INTERNAL_ERROR`；事后无账号、会话、重放记录，验证码仍未被消费，确认账号与个人本原子回滚。
- 限流：将当前用户的 notebooks 计数置满后请求返回 429 `RATE_LIMITED` 且 `Retry-After` 至少 1 秒；随后 `GET /me` 仍 200，me 桶计数继续增加，确认独立桶。日志定向检查未出现合成邮箱、测试密码、验证码、`accessToken` 或 `refreshToken` 字样。

未验证/未执行：未连接或迁移共享开发库/生产，未做真实部署；未启动 MailHog/SMTP、未重跑 A1 发码链路；未做 Android、全量/集成/压力测试；未验证旧版注册与补建的并发窗口，只按“先切新版或暂停旧注册再补建”的部署时序规避；未测试多实例迁移并发。独立审核由新 Worker 执行，PM 核对后按内容提交推送。资源清理：harness 关闭 API；`docker rm -f` 删除上述两个容器；删除一次性脚本、日志与合成数据，未触碰共享容器或真实数据。

### M2-1 独立审核与交付（2026-12-07）

独立审核任务 `task_210290e0d4e3`（`ctx_6f25a0b5055f`）核对实际 `opencode-go/deepseek-v4.1-flash#max`，结论通过、无阻塞。复核十个文件、类型检查、构建、隔离迁移、注册重放和事务回滚、列表隔离与限流证据。提交 `6d5bfbd` 已推送至 `origin/dev`，工作区干净。

未在 M2-1 单独运行 revoked/rotated sid 访问列表的 401、Redis 不可用时列表的 503 及 Retry-After 断言，独立审核列为非阻塞。共享和生产库未迁移，实际补建前须先切到新版注册或暂停旧版注册。

### M2-2 个人文字日记与月历 API

用户批准自 `dev@6d5bfbd` 开始 M2-2，仍用 M2 Run `run_72a18e598932`。先实现个人文字日记分页、详情、最近删除和月历，再接创建、编辑、软删除与恢复。保持已有鉴权、版本、幂等和隐私约定。30 天墓碑和到期拒绝恢复纳入本批，物理清理随附件阶段交付。

统一用一次最小隔离验收覆盖同键不重复创建、过期版本 409、越权 404、过期恢复 410，以及从补写昨天到月历定位、删除消失、恢复重现的主线。独立审核通过后提交推送。用户允许在 Android 最小调试中优先用当前 USB 连接热重载，非必要不重新打包部署。本阶段只改服务端，不运行 Android 构建或真机调试。

### M2-2 只读日记与月历实现记录（2026-12-08）

承接已推送的 `dev@6d5bfbd`。实施前用 Orca `worker-show --dispatch ctx_0395642870cf --json --full` 核对本轮派发：requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；OpenCode 会话 `ses_dacccc023ffeDklbMchMshLq02` 的 `session_v2.model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`，环境 `AI_AGENT=opencode`。本轮只实现个人文字日记的四个只读端点，未暂存、提交或推送。

已写/已改文件：

- `server/src/entries/`：新增 entries DTO、HMAC 游标、service、`GET /entries`、`GET /entries/deleted`、`GET /entries/{id}` 控制器与 `GET /calendar` 控制器。
- `server/src/database/schema.ts`：只补 entries Kysely 类型，`record_date` 按 `YYYY-MM-DD` 字符串建模。
- `server/src/auth/auth-rate-limit.service.ts`：新增 entries 独立 120 次/分钟/用户 Redis 桶。
- `server/src/common/api-error.ts`：新增既有错误码 `NOT_FOUND` 的构造 helper。
- `server/src/app.module.ts`：注册 entries/calendar 控制器与 service。
- 本地文档：README、ARCHITECTURE、DELIVERY、DECISIONS 记录实现与交接；`schema.sql`、`openapi.yaml`、错误码表、迁移、依赖和锁文件未改。

行为与边界：

- 四个端点只接受当前用户拥有的 `PERSONAL` 本；notebook/entry 归属条件写进 SQL，其他用户本、情侣本、已删除详情和未知资源统一 404 `NOT_FOUND`。未实现媒体、情侣本读取、创建、编辑、软删除或恢复。
- 列表按 `recordDate`、ID 降序；`q` 用参数化 `strpos(lower(...), lower(...))` 做标题/正文子串搜索，`%`、`_` 不当通配；`bodyPreview` 由 SQL `left(body, 200)` 截断，`media` 固定为空数组。
- 游标为 base64url JSON + HMAC，签名子密钥由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-entry-cursor:v1` 派生；绑定用户、notebook、from/to/q、查询类型和位置。过滤条件或查询类型变化、跨用户、篡改统一 400 `INVALID_CURSOR`。活跃列表位置用 `record_date` + ID；最近删除位置用带 6 位微秒的 UTC `deleted_at` 文本 + ID，并以同一精度做元组比较。
- 最近删除只返回作者为当前用户且 `purge_after > now()` 的墓碑，按 `deleted_at`、ID 降序；`deletedAt`/`purgeAfter` 返回 UTC 微秒。月历只统计当前用户个人本中未删除日记，按月首到下一月首分组，仅返回非零日期。
- 日期入参用 `z.iso.date()` 并排除 `0000`，校验 `from <= to`；月份按 `YYYY-MM` 与真实月份校验。响应日期一律 `YYYY-MM-DD`，不经过本地时区 `Date`。四个端点复用 Bearer + active `sid`、数据库异常映射和既有错误码；日志未新增正文、查询词或凭据。

静态检查：`server/` 执行 `npm run typecheck` 退出 0。按本轮授权未执行 `npm run build`、测试、集成、HTTP、共享服务、Android 或真机操作；临时会话导出已清理。

未验证/交接：运行期 SQL、游标分页在真实 PostgreSQL 上的行为、限流与 401/404/400 的集成结果均未验证。下一切片在完整功能接入后统一做一次最小隔离验收和 TypeScript 最终构建；写入端点另行开始，通用写入幂等结果保留期按独立记录处理。独立审核在完整功能与最小证据齐全后执行。

### M2-2 个人文字日记写入与统一隔离验收（2026-12-08）

承接只读实现 `task_4e62a317a06d` 与已推送 `dev@6d5bfbd`。派发 `ctx_a25f76931452` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；OpenCode 会话 `ses_dacc079e5ffe82EiTtRU288k6Q` 的 `session_v2.model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`，环境 `AI_AGENT=opencode`。本轮只改服务端与本地文档相关章节；未暂存、提交或推送。成功写入的幂等结果保留 30 天、超过 30 天客户端先核对结果且不自动换新键重发，按[决策](DECISIONS.md#m2-2-日记写入幂等保留期)执行。

已写/已改文件：

- `server/src/entries/entries.dto.ts`：新增严格 `EntryCreate`、`EntryUpdate` 和 `version` 查询 DTO；标题允许空串，正文必须含非空白文字，`mediaIds` 为唯一 UUID 数组，未知字段拒绝；新增 16–128 字符幂等键解析。
- `server/src/entries/entries.service.ts`：新增创建、编辑、软删除、恢复；写事务内重新校验个人本归属与作者；复用 `idempotency_keys`，以 HMAC 指纹、事务级 advisory lock、`FOR UPDATE` 和响应快照实现并发同键只写一次；删除写 30 天墓碑，恢复校验状态与到期；日志只记录用户、日记、操作和是否重放。
- `server/src/entries/entries.controller.ts`：注册四个写入端点，保持 201/200/204。
- `server/src/database/schema.ts`：补 `idempotency_keys` 的 Kysely 类型；`entries` 类型沿用只读切片。
- `server/src/common/api-error.ts`、`server/src/common/api-exception.filter.ts`：新增既有错误码 `VERSION_CONFLICT`、`MEDIA_NOT_READY`、`ENTRY_NOT_DELETED`、`PURGE_EXPIRED`、`CONFIRMATION_INVALID` 的 helper 与安全文案。
- 本地文档：README、ARCHITECTURE、API、DELIVERY、DECISIONS 记录写入行为、幂等保留期、命令、结果与未验证项。
- 未改 `schema.sql`、`openapi.yaml`、`contracts/error-codes.yaml`、迁移、依赖、锁文件或 Android；未新增附件、清理作业、物理删除或并行功能。

行为与边界：

- 写入只接受当前用户拥有的未归档 `PERSONAL` 本。创建 201，编辑/恢复 200，删除 204；响应 `media` 固定为空数组；标题可为空，正文按原样保存不 trim，`recordDate` 用 SQL `date`，ID 用 Node UUID v4。
- 文字阶段 `mediaIds` 非空返回 409 `MEDIA_NOT_READY`；`permanentDeleteMediaIds` 非空返回 409 `MEDIA_NOT_READY`；单独 `confirmationToken` 返回 409 `CONFIRMATION_INVALID`；不写 `entry_media`，不修改已有附件。
- 编辑按 `version` 校验，成功 `version+1`；墓碑、他人、未知资源 404；旧版本 409 `VERSION_CONFLICT`。删除在同一事务一条更新内写 `deleted_at=now()`、`purge_after=now()+interval '30 days'`、`version+1`、`updated_at=now()`，保留全部数据。恢复要求作者、`deleted_at IS NOT NULL`、`purge_after > now()` 且版本一致；未删除 409 `ENTRY_NOT_DELETED`，`purge_after <= now()` 410 `PURGE_EXPIRED`，旧版本 409 `VERSION_CONFLICT`。
- 幂等表按 `(user_id,key)` 复用；指纹为 HMAC-SHA256 覆盖操作、目标、版本和实际内容，子密钥由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF 按 `loveday-entry-idempotency:v1` 派生。30 天内同键同请求重放原状态与响应，不同请求 409 `IDEMPOTENCY_CONFLICT`；失败回滚，不留半成品或幂等记录；重放前仍校验作者与个人本资格，但不被自身产生的版本/墓碑误拒；DELETE 快照为 204 + null。超过 30 天的记录逻辑过期，下一次同键请求替换该行，物理清理留给后续作业。
- 正常列表、详情和月历继续排除墓碑；最近删除只返回 `purge_after > now()` 的条目。30 天边界统一用数据库 `now()` 和 `>`/`<=`，删除时两个时间戳同事务生成。

实际命令与证据（`server/`，2026-12-08，Node 24.18.0、npm 11.16.0）：

- `npm run typecheck` 退出 0；`npm run build` 退出 0。服务端仍无 ESLint 配置或 lint script，未记为 lint 通过。最终 DTO 冒烟：空标题通过，空白正文和含 NUL 字符正文被拒绝。
- 一次性隔离环境：Docker Desktop 本机引擎，`postgres:16.16` 容器 `loveday-m22w-pg-ec4214b9` 与 `redis:7.4.12-alpine` 容器 `loveday-m22w-redis-ec4214b9`，仅绑定 `127.0.0.1` 高位端口 54687/54688，数据库 `loveday_m22w_ec4214b9`；只使用合成账号、合成日记和合成时间戳。
- 先应用当前 `schema.sql`，再执行 `node dist/migrations/run.js up`，成功应用 A1 `1796369287925_email-outbox` 与 M2-1 `1796633600000_personal-notebooks`，`pgmigrations` 2 条；未应用其他迁移。
- 进程内 Nest 启动器监听 `127.0.0.1` 随机端口，注册用直接写入的合成验证码夹具，未启动 MailHog/SMTP；HTTP 断言与 `pg` 直查共用同一隔离库。harness 共 134 行 PASS、0 行 FAIL。
- 同键并发创建：两个并发 POST 均 201 且返回同一 Entry 快照，库内只有 1 篇、`version=1`；同键改标题返回 409 `IDEMPOTENCY_CONFLICT` 且不新增行。幂等记录 `response_status=201`、`request_hash` 为 43 字符 HMAC、`expires_at` 在 29–31 天窗口内、快照含原 Entry。
- 空标题写昨天：详情保留正文前后空格与换行、空标题、SQL 日期和 `version=1`；摘要 `bodyPreview`、`from/to` 日期筛选、`q` 搜索和月历计数均命中；`q=%` 按字面处理不匹配。另建两篇同日日记后 `limit=1` 分页无重复，游标换 `q` 返回 400 `INVALID_CURSOR`。
- 编辑：200、`version=2`、正文原样、时间有序；旧版本换新键 409 `VERSION_CONFLICT` 且不递增；同键重放 200 且不再递增。删除：204，墓碑精确 2,592,000 秒（`purge_after - deleted_at`），`version=3`，标题/正文/日期保留；同键重放 204 不递增；新键再删 404；详情/正常列表/月历排除墓碑；最近删除返回 1 条且 `purgeAfter > now()`。删除后重放编辑和创建分别返回原 200/201 快照，不被墓碑误拒。
- 恢复：200、`version=4`、墓碑清空、数据保留；详情/列表/月历恢复，最近删除移除；同键重放 200 不递增；对未删除条目换新键 409 `ENTRY_NOT_DELETED`。另一篇删除后旧版本恢复 409 `VERSION_CONFLICT`；把合成墓碑改为 `deleted_at=now()-31 days`、`purge_after=now()-1 day` 后恢复 410 `PURGE_EXPIRED`，行仍为墓碑。
- 第二账号：对第一篇详情的 GET/PUT/DELETE/restore、用第一篇的个人本创建、列表和月历均 404 `NOT_FOUND`；第二账号自己的列表为空。附件输入：编辑非空 `mediaIds`/`permanentDeleteMediaIds` 为 409 `MEDIA_NOT_READY`，单独 `confirmationToken` 为 409 `CONFIRMATION_INVALID`，版本不变，`entry_media` 为 0。
- entries 桶：第二账号连续请求后出现 429 `RATE_LIMITED` 且 `Retry-After >= 1`，随后 `GET /me` 仍 200，确认与 me 桶独立。日志抽样未出现正文、标题、查询词、密码、access token、幂等键或合成邮箱。
- 独立 DB 复核：`idempotency_keys` 共 7 行，状态 201×3、200×2、204×2，均未过期；201/200 有快照，204 快照为 null；失败请求没有对应行。`entries` 共 3 行：主日记 `version=4` 未删除，另一篇 `version=2` 为合成过期墓碑，第三篇 `version=1` 未删除。

清理：`docker rm -f loveday-m22w-pg-ec4214b9 loveday-m22w-redis-ec4214b9`，共享 `loveday-dev-*` 容器未触碰；删除 `docs/test/` 下的 harness、启动器和临时日志/环境文件，`docs/test/` 已移除；未改系统配置。

未验证/未执行：独立审核与提交推送尚未进行（按本轮要求不暂存、不提交、不推送）；未连接或迁移共享开发库/生产；未做 Android、APK、USB 或真机；未实现或验证媒体、附件、情侣本写入、账户删除/导出；未新增或运行物理清理作业；未用合成 `expires_at` 单独验证幂等记录 30 天逻辑过期后的替换路径（仅静态核对）；未真实等待 30 天，墓碑到期用合成时间戳调整；并发仅在同一 Nest 进程与单库上验证，未测多实例；未启动 MailHog/SMTP，注册使用合成验证码夹具；未重跑 M1、压力或全量测试；写入复用 entries 桶，429 只在读路径触发验证，未对写路径单独重复；未验证旧版本/过期幂等键与后续清理作业的交互。

### M2-2 独立审核与交付（2026-12-08）

独立审核任务 `task_88cd60e2df05`（`ctx_1b8feeca6ce5`）确认实际使用 `opencode-go/deepseek-v4.1-flash#max`，通过且无阻塞。核对十个服务端文件、契约、最终类型检查和构建、134 项隔离验收及资源清理。提交 `f6e1aff` 已推送至 `origin/dev`，本地工作区干净。

不同幂等键同时提交同一版本、幂等记录满 30 天后的替换、写路径 429 和物理清理后的 404/410 未单独实测，审核列为非阻塞。共享数据库、正式部署和 Android 均未操作。

### M2-3 Android 个人文字日记

用户批准自 `dev@f6e1aff` 开始，沿用 M2 Run `run_72a18e598932`。先接入个人本、日记和月历接口及响应模型，再接时间线、编辑器、详情、月历及最近删除。登录后默认到个人本时间线，沿用现有暖白、紫色主题与账号入口。当前编辑内容在版本冲突时保留，草稿持久化和前台重同步留到 M2-4。

最小验收使用 USB 真机与一轮 Flutter debug 会话。主线为登录、空标题补写昨天、月历定位、查看详情并返回、编辑、删除和恢复，核对日期和计数。纯 Dart/UI 改动优先热重载，无需反复打包。只使用一次性本机回环后端与合成账号，不操作共享或生产环境。独立审核通过后保持工作区未暂存、未提交、未推送，等待用户指令。

### M2-3 移动端数据层第一切片（2026-12-08）

承接已推送 `dev@f6e1aff`。派发 `ctx_e886e3163fa0` / `task_8d3ae660f98f` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；OpenCode 会话 `ses_dab8da47cffeDNQCQUVxEbelh2`（目录 `C:/Users/14485/orca/workspaces/LoveDay/dev-3`）的 `session_v2.model` 为 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`，环境 `AI_AGENT=opencode`。本切片只改移动端数据层与本地文档；未改开放接口、错误码表、后端、依赖、签名、Manifest、Gradle 或系统设置，未暂存、提交、推送。

已写/已改文件：

- `mobile/lib/core/network/api_client.dart`：`getJson`/`postJson` 增加可选查询参数，新增 `putJson` 与 `deleteNoContent`；全部仍走同一个 `_request`，401 时共享原有单飞刷新并携原请求头重放，查询参数和 `Idempotency-Key` 不变；补 `INVALID_CURSOR`、`VERSION_CONFLICT`、`ENTRY_NOT_DELETED`、`PURGE_EXPIRED` 的安全提示文案。
- `mobile/lib/core/network/api_exception.dart`：只新增上述四个既有错误码常量，未改错误响应形状或鉴权流程。
- `mobile/lib/features/auth/auth_controller.dart`：新增 `sharedApiClientProvider` 和只读 `apiClient` 入口，复用 `AuthController` 已创建的 `ApiClient`；access/refresh token 仍只在控制器内存与安全存储中，未暴露给页面，也未创建第二套认证客户端。
- `mobile/lib/features/diary/diary_models.dart`：新增 `Notebook`/`NotebookPage`、`EntrySummary`/`EntryPage`、`DeletedEntrySummary`/`DeletedEntryPage`、`Entry`、`CalendarDay`/`Calendar` 运行时响应模型；`recordDate`、月历日期和 `month` 使用校验过的纯日期 `IsoDate`/`IsoMonth`，不转本地时区 `DateTime`；`media` 暂要求为空数组，非空响应按无效响应拒绝。
- `mobile/lib/features/diary/diary_requests.dart`：新增列表、最近删除与月历查询输入，`EntryCreateRequest`/`EntryUpdateRequest` 固定发送 `mediaIds: []`；新增 `EntryIdempotencyKey.generate()`，沿用 24 字节 `Random.secure()` + base64url 的既有注册键格式。
- `mobile/lib/features/diary/diary_api.dart`：新增 `/notebooks`、`/entries` 创建/列表/详情/编辑/软删除/最近删除/恢复与 `/calendar` 的最小请求适配；创建、编辑、删除、恢复都要求显式幂等键。
- `mobile/lib/features/diary/diary_repository.dart`：新增 `personalDiaryRepositoryProvider`；`findActivePersonalNotebook()` 分页扫描 `/notebooks`，只返回 `kind=PERSONAL` 且 `status=ACTIVE` 的本人本，找不到时抛 `PersonalNotebookUnavailable`；其余方法保持薄转发，便于后续页面按现有分层调用。

给下一任务的使用约定：

- 页面只通过 `personalDiaryRepositoryProvider` 取数和写入，不直接持有 `ApiClient`、access token 或 refresh token；认证失效、401 重放、`Retry-After` 与错误码映射继续由现有 `AuthController`/`ApiClient` 统一处理。
- 进入时间线或月历前先取 `findActivePersonalNotebook()`；不要跨账号缓存结果，登录态变化后重新获取。列表只调用 `listEntries` 读取 `EntrySummary`，详情再调用 `getEntry`，不要为列表拉正文。
- 日期只传 `IsoDate`，月份只传 `IsoMonth`，`from`/`to` 使用同一格式；点选月历日期时用同一 `notebookId` 和当天 `from=to` 读取摘要。游标只原样回传，不自行拼接或解析；`INVALID_CURSOR` 时从第一页重新加载。
- 编辑使用 `Entry`/`EntrySummary` 的当前 `version`；删除与恢复把 `version` 放查询参数，编辑把 `version` 放请求体。`VERSION_CONFLICT` 时保留用户内容、重新加载并合并后换新幂等键再提交。
- 每个逻辑写操作只调用一次 `EntryIdempotencyKey.generate()`，网络失败、超时或用户重试同一请求时复用同一键；请求内容或版本变化后换新键，`ApiClient` 内部的 401 重放已自动复用原键。`IDEMPOTENCY_CONFLICT` 时换新键并保留内容；`ENTRY_NOT_DELETED` 表示无需恢复；`NOT_FOUND` 返回列表，`PURGE_EXPIRED` 表示不可恢复。429/503 读取 `ApiException.retryAfterSeconds`，不自动循环重试；超过 30 天的未确认写入先核对结果，不自动换新键重发（M2-4 接入）。
- 本切片按 M2-2 只支持文字日记，创建与编辑固定传空 `mediaIds`；附件、缩略图、媒体状态和情侣本仍由后续切片接入，页面不要提前依赖媒体字段。

静态检查：使用本机缓存 Flutter 3.50.1 / Dart 3.14.0；对 `mobile/lib/features/diary`、`mobile/lib/core/network`、`mobile/lib/features/auth` 分别执行 `dart analyze`，均为 0 问题；对本切片新增及修改 Dart 文件执行 `dart format`。按本轮授权未运行 `flutter analyze`、构建、测试、HTTP、真机、打包、共享服务或迁移；最终 `flutter analyze`、USB 真机最小联调与独立审核留到整合后。`docs/` 仍由 Git 忽略，本轮没有新增测试文件或依赖。

### M2-3 Android 个人文字日记页面（2026-12-08）

承接已推送 `dev@f6e1aff` 与未提交的 `task_8d3ae660f98f` 移动端数据层。派发 `ctx_6e4f628b9940` / `task_0af5335f9c55` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；OpenCode 会话 `ses_dab7c1b8effejbQRqtAqzvhY19`（目录 `C:/Users/14485/orca/workspaces/LoveDay/dev-3`）的 `session_v2.model` 为 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`。本轮只改移动端 UI、路由、日期访问器和本地文档；未改服务端、`openapi.yaml`、错误码表、DDL、迁移、Manifest、Gradle、签名、依赖或锁文件；未暂存、提交或推送。

FILES：

- 新增 `mobile/lib/features/diary/diary_signals.dart`：登录态会话代次与写入修订信号。
- 新增 `mobile/lib/features/diary/diary_format.dart`：本地日期、中文日期/月份/星期与剩余天数。
- 新增 `mobile/lib/features/diary/diary_month_grid.dart`：可复用月历网格与日期选择对话框。
- 新增 `mobile/lib/features/diary/diary_entry_list.dart`：摘要分页列表、日期分组、加载/空/错误/429/503 与重试。
- 新增 `mobile/lib/features/diary/diary_page.dart`：个人本时间线、账号/月历/最近删除入口与写日记按钮。
- 新增 `mobile/lib/features/diary/diary_editor_page.dart`：创建/编辑、归属与日期、空标题、非空正文、幂等重试、409 冲突和返回确认。
- 新增 `mobile/lib/features/diary/diary_detail_page.dart`：详情全文、版本编辑、删除确认与 404/429/503 反馈。
- 新增 `mobile/lib/features/diary/diary_calendar_page.dart`：当前个人本月历、切月、日期计数与当天分页列表。
- 新增 `mobile/lib/features/diary/deleted_entries_page.dart`：最近删除分页、剩余天数、逐条恢复与服务端过期处理。
- 修改 `mobile/lib/features/diary/diary_models.dart`：只为 `IsoDate`/`IsoMonth` 增加只读年/月/日访问器；其余数据层沿用前置切片。
- 修改 `mobile/lib/app/router.dart`：登录后默认 `/diary`；新增 `/diary/new`、`/diary/calendar`、`/diary/deleted`、`/diary/:id/edit`、`/diary/:id`；保留 `/account`。
- 修改 `mobile/lib/features/account/account_page.dart`：账号页可返回，加载态显示 AppBar。
- 修改 `mobile/lib/features/auth/auth_page.dart`：登录完成提示改为“正在进入”。
- 前置切片的未提交文件保持原状：`mobile/lib/core/network/api_client.dart`、`mobile/lib/core/network/api_exception.dart`、`mobile/lib/features/auth/auth_controller.dart`、`mobile/lib/features/diary/diary_api.dart`、`diary_repository.dart`、`diary_requests.dart`；其中 `diary_models.dart` 仅增加上述访问器。

行为与边界：

- 登录后默认进入 `/diary`，先取当前账号 `PERSONAL` 且 `ACTIVE` 的日记本；时间线按 `recordDate` 降序分组，只展示摘要并分页，接近底部自动加载，同时保留“加载更多”按钮。空、错误、429/503 均有明确状态和 `RetryActionButton`。
- 会话代次在认证状态变化时递增；日记状态只保存在页面内，注销、会话失效或账号变化时清空列表、详情、编辑器和月历状态。每个异步请求捕获会话代次与请求代次，迟到响应不写入新账号。
- 编辑器显示“归属：个人本 · 仅自己可见”和中文记录日期，日期选择对话框可补写任意日期；标题允许空串，正文按原样提交，仅校验非空白。详情才请求 `GET /entries/{id}` 全文；编辑按当前 `version` 提交。
- 创建、编辑、删除、恢复各自保存当前逻辑请求的幂等键；同一内容/版本/目标重试复用原键与原参数。网络或 500 的未知结果不自动重发；内容变更时明确提示可能产生重复日记。`VERSION_CONFLICT` 保留输入并提供“重新加载/继续编辑”；`IDEMPOTENCY_CONFLICT` 换新键；404/410 返回明确提示或移出列表，429/503 使用短中文提示和延后重试。
- 删除前二次确认并提示“删除后 30 天内可恢复”；最近删除显示按服务端 `purgeAfter` 计算的剩余天数与恢复按钮，本地只展示，不阻止到期恢复，410 由服务端判定后移除。
- 月历与时间线共用当前个人本；显示所选月份中文标题、日记日期与计数；可切月、点日期查看当天分页摘要。日历页保持在路由栈内，进入详情返回后保留月份、日期和列表位置。成功写入通过 `diaryRevisionProvider` 刷新仍挂载的时间线、详情、月历和最近删除；没有全局日记缓存。
- 视觉沿用暖白、紫色、系统字体、Material 组件和中文日期；日历格至少 48dp 并提供日期/计数语义，选中态同时使用背景、边框和字重，长文本在详情可滚动选择，编辑器支持键盘与系统返回确认。未接入 drift、持久草稿或回网队列，未新增依赖、测试目录或媒体能力。

静态检查（本轮实际命令，`mobile/` 内执行，Flutter 3.50.1 / Dart 3.14.0）：

- `dart format --output=none --set-exit-if-changed` 对上述 13 个本轮 Dart 文件：退出 0，`Formatted 13 files (0 changed)`。
- `flutter analyze`：退出 0，`No issues found! (ran in 5.2s)`。
- 按本轮授权未运行 `flutter build apk`、`flutter test`、安装/热重载、USB 真机、共享服务、HTTP、迁移或部署；未新增测试文件。最终 APK 和真机证据留给下一切片。

真机最小交接（下一切片）：

1. 优先复用当前 USB ADB 与 Flutter debug 热重载；纯 Dart/UI 改动不重新打包。仅在原生变更、热重载不可用或用户要求时重启或重建。
2. 使用一次性本机回环 API 与合成账号；`adb reverse` 与 `LOVEDAY_API_BASE_URL=http://127.0.0.1:<port>` 沿用 B1 方式。不连接共享或生产环境，不操作真实日记。
3. 主线：登录进入个人本时间线 → 空标题补写昨天 → 月历定位该日期与计数 → 打开详情再返回，月份/日期/列表位置不变 → 编辑并保存 → 删除并确认 → 最近删除查看剩余天数并恢复，核对时间线、详情、月历和最近删除同步。
4. 负向：断网/超时后的创建或编辑结果未确认提示；409 冲突保留输入与重新加载；429/503 倒计时重试；404/410 提示；注销后回到认证页，旧账号迟到响应不出现。
5. 未验证边界：真机热重载、实际页面视觉与 48dp/字体缩放/横屏/小屏、键盘遮挡、系统返回、真实 429/503、网络未知结果的幂等重放、跨账号迟到响应、30 天到期恢复、分页超过一屏、详情/月历返回位置。未构建 release，未跑全量回归。

用户要求审核通过后不暂存、不提交、不推送，等待用户指令；以上代码与文档仍保持工作区未暂存状态。

### M2-3 USB 真机最小验收（2026-12-08）

承接已推送 `dev@f6e1aff` 与 `task_8d3ae660f98f`、`task_0af5335f9c55` 的最终未提交工作树。派发 `ctx_4f5269ac810f` / `task_f8d0e08e8bab`，Orca 会话 `12c71370-9fa3-4dde-8aa0-511d55652016`。开工前用 `orca orchestration worker-show --dispatch ctx_4f5269ac810f --json --full` 核对 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；本机 OpenCode `session_v2` 中 `ses_dab54797effekl27rPEdmc4tXF`（目录 `C:/Users/14485/orca/workspaces/LoveDay/dev-3`，标题“M2-3 USB 真机最小验收”）的 `model` 为 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`，环境 `AI_AGENT=opencode`。本轮只做真机验收与必要的 UI 修正；未暂存、提交、推送，未生成签名或独立发布包。

设备口径（不记录序列号）：单台 USB ADB device，Android 16/API 36、arm64-v8a，物理 1080×2374、override density 480；开始前 `pm list packages com.loveday.loveday` 无该包、`adb reverse --list` 为空。未覆盖其他应用，未修改设备安全设置、防火墙或系统配置；验收期间前台原有应用未清理。

一次性后端：Docker Desktop 初始停止，按授权启动本机既有 Docker Desktop（server 29.8.1），启动后 `docker ps` 无共享容器，未连接、迁移或写入任何共享容器/卷。一次性容器 `loveday-m23usb-pg-cd59023a` 与 `loveday-m23usb-redis-cd59023a` 仅绑定 `127.0.0.1:54687` / `127.0.0.1:54688`，数据库 `loveday_m23usb_cd59023a`。先应用当前 `schema.sql`，再执行 `node dist/migrations/run.js up`，A1 `1796369287925_email-outbox` 与 M2-1 `1796633600000_personal-notebooks` 成功，`pgmigrations=2`；未启动 MailHog/SMTP，未重跑注册。用 `server/node_modules/@node-rs/argon2` 生成 Argon2id 哈希并写入 1 个合成用户与 1 个已存在 `PERSONAL` 本的最小夹具；合成账号/口令仅存于已删除的一次性状态文件，未写入本记录。后端复用 `server/dist`，临时启动器只把监听改为 `127.0.0.1:53043`，未改 `server/src`、正式入口或构建配置；`GET /api/v1/health` 返回 200 `{"status":"ok"}`。53043 现场复查未被占用，且不在 Windows 保留范围 52943–53042 内。

真机命令与产出：`adb -d reverse --no-rebind tcp:53000 tcp:53043` 建立设备到主机回环映射；`flutter run --debug --no-pub -d <唯一USB设备> --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000` 建立唯一调试会话。首次 `assembleDebug` 136.0 秒、安装 15.7 秒、同步 3.2 秒；未另跑 `flutter build apk`。调试过程中一次 `R` 热重启因 Flutter 工具临时文件 `app.dill` 丢失（`PathNotFoundException`）退出，未用于验证新代码；随后以同一调试目标重新启动 `flutter run`，增量构建/安装 4.6 秒、同步 569 毫秒。日期选择器缺陷修正后用 `r` 热重载一次，终端记录 `Reloaded 1 of 1977 libraries in 1,998ms (compile: 680 ms, reload: 377 ms, reassemble: 468 ms)`，未使用 `R` 或重新打包来验证该修正。

发现并修正的真实 UI 缺陷：打开“选择日期”后只出现遮罩，对话框不显示。调试日志为 `BoxConstraints forces an infinite width`，来源是 `FilledButton` 在对话框底部 `Row` 中继承了主题的 `minimumSize: Size.fromHeight(48)`（最小宽度为 infinity）。在 `mobile/lib/features/diary/diary_month_grid.dart` 的“确定”按钮上增加 `style: FilledButton.styleFrom(minimumSize: const Size(88, 48))`，`r` 热重载后关闭并重新打开对话框即正常显示。该文件属于未跟踪的 `mobile/lib/features/diary/`，与交接相比本轮唯一新增差异就是这一处按钮样式；`dart analyze lib/features/diary/diary_month_grid.dart` 输出 `No issues found!`。

主线结果（2026-12-08，UTC+8）：

1. 16:34 合成账号登录，进入“个人日记”时间线，显示“个人本”和“还没有日记”；通过。
2. 16:46 从时间线“写日记”进入编辑器，日期选择器选 2026-12-07（昨天），标题留空，填写合成正文并保存；返回时间线后 12-07 分组出现该摘要；通过。
3. 16:47 从“更多”→“月历”打开 2026 年 12 月，12-07 语义为“12月7日，1 篇日记”；点选后当天显示“2026年12月7日 周一”“1 篇”和摘要；进入详情后系统返回，月份、日期、计数和列表位置保持；通过。
4. 16:48 详情“编辑”追加合成文字并保存，详情显示更新后的正文；通过。
5. 16:48 详情“删除”二次确认（提示“删除后 30 天内可恢复”）后返回月历，12-07 变为“无日记”，当天计数为 0 且显示“这一天还没有日记”；“更多”→“最近删除”可见该条与“恢复”按钮；恢复后该页变为“没有可恢复的日记”，时间线和月历重新出现该条，12-07 计数回到 1；通过。剩余天数的精确文案未单独断言（精确匹配未命中），但删除项可见、恢复与计数变化均通过。
6. 接口状态（一次性 API 日志）：登录 200、创建 201、编辑 200、删除 204、恢复 200；其余列表/月历/详情 GET 200。数据库复核：`users=1`、`notebooks=1`、`entries=1`（未删除）、`idempotency_keys=4`（201×1、200×2、204×1）、`sessions=9`；主日记 `record_date=2026-12-07`、`title_len=0`、`body_len=22`、`version=4`、`deleted_at IS NULL`、`purge_after IS NULL`。这些计数只含合成夹具。
7. 16:31:41 在重复强制停止/重启应用以排查调试工具问题时出现一次 `POST 500`，耗时 14.3 秒；从当时应用状态推断为启动刷新请求，未复现，重新登录后主流程未再出现 5xx。列为残留风险，未据此改动服务端。

未执行/未验证：未精确断言最近删除的剩余天数文案；未主动触发真实 409/404/410、429/503、网络未知结果重放、跨账号迟到响应、30 天到期恢复、分页超过一屏、键盘遮挡、字体缩放、横屏/小屏或系统返回的全部组合；未跑 A1/A2/M1 全量、release、签名、iOS、共享/生产环境。409/404/410、幂等和限流继续引用 M2-2 隔离证据。

清理：已移除本任务新增的 `adb reverse tcp:53000` 与 8 条调试/VM service `adb forward`，`reverse --list` 与 `forward --list` 均为空；已卸载本次安装的 `com.loveday.loveday`（卸载后 `pm list packages` 无该包）；已删除设备端 `/sdcard/m23usb_ui.xml`；停止临时 API（53043 无监听），`docker rm -f -v` 删除两个一次性容器，`docker ps -a` 无本任务容器，其他容器未触碰；删除 `docs/test/` 下的启动器、状态、密钥、日志、UI 脚本与临时截图，删除本机临时 VM service 记录与截图。Docker Desktop 保持运行；未改共享容器、卷、防火墙、系统设置或其他应用。工作区仍未暂存、未提交、未推送，`git status` 仍只包含交接时的未提交改动与未跟踪的 `mobile/lib/features/diary/`。

### M2-3 独立审核通过，等待提交指令（2026-12-08）

独立审核任务 `task_974a26e58961`（`ctx_23479ff6348d`）核对实际使用 `opencode-go/deepseek-v4.1-flash#max`，结论通过、无阻塞。复核 19 个 Android 源码文件、静态分析、日期选择器热重载修复和 USB 真机主线记录。按用户要求，`dev` 仍在 `f6e1aff`，全部改动保留在工作区，未暂存、未提交、未推送，等待下一步指令。

非阻塞建议：恢复日记遇到幂等冲突时仍会提示重新获取验证码。日历字体缩放与选中日期计数对比度、编辑器确认按钮布局、恢复结果不明时的计数刷新尚待处理或确认。真机未分别触发 409、404、410、429、503，未运行字体缩放、横屏、键盘和跨账号迟到响应场景。日期选择器修复后跑了定向 Dart 分析，未重跑全量分析。启动调试时出现的一次 POST 500 未复现，原因未确定。

### M2-3 本地提交（2026-12-09）

用户要求提交工作区修改。M2-3 日记页面提交为 `fb28322`，同一工作区已有的客户端未用字段与图标依赖清理、服务端内部会话返回值清理，分别提交为 `8ee1b30`、`98e3bf3`。额外清理不在前次独立审核清单，提交前核对调用引用，最终 `flutter analyze --no-pub` 无问题、服务端 `npm run typecheck` 退出 0。未重跑 USB 真机或全量验收。工作区干净，三个提交仅在本地 `dev`，未推送。

### M2-4 只读准备：依赖、加密草稿与离线边界（2026-12-09）

承接已推送 `dev@98e3bf3`（`98e3bf312c698e3978349052d26b0376f42e12f7`），工作区干净。本轮只做只读准备：未安装或锁定依赖、未改源码或设置、未构建或安装 APK、未操作手机、未启动容器或服务、未向 LoveDay API 发请求、未迁移、未跑测试、未暂存/提交/推送。所有 pub 解析都在 `.tmp/m2-4-prep/` 的临时副本完成，完成后删除。

派发核对：`orca --version` 为 `1.4.297`，`opencode --version` 为 `v2.4.3`；`orca orchestration worker-show --dispatch ctx_c944adb4c60e --json --full` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；环境 `AI_AGENT=opencode`，OpenCode 会话 `ses_da77c4329ffeWjQkWrpfkGG0jP`。本机 Flutter `3.50.1` stable、Dart `3.14.0`；Android `minSdk 26`、`compileSdk 36`、`targetSdk 36`、AGP `9.3.1`、Gradle `9.5.0`、Kotlin `2.4.20`、Java 17；Manifest 已 `allowBackup="false"`。现有 `mobile/pubspec.lock` 的 SDK 行为 Dart `>=3.14.0 <4.0.0`、Flutter `>=3.47.0`；`path_provider 2.1.6` 已在锁定树中为传递依赖。

**依赖候选与 pub 证据**

| 包 | 角色 | 版本/环境 | 许可 | 发布/维护 | OSV |
|---|---|---|---|---|---|
| drift | 直接运行时 | 2.35.4；Dart >=3.10.0 <4.0.0；依赖 sqlite3 ^3.4.0 | MIT | 2026-11-08；simonbinder.eu；160 pub points | 无已知通告 |
| path_provider | 直接运行时 | 2.1.6；Dart ^3.10.0、Flutter >=3.38.0；已锁定 | BSD-3-Clause | 2026-06-15；Flutter 官方插件 | 无已知通告 |
| drift_dev | 开发 | 2.35.3；build >=3.0.0 <6.0.0；analyzer >=13.0.0 <15.0.0 | MIT | 2026-11-08；同 drift 仓库 | 无已知通告 |
| build_runner | 开发 | 2.16.2；Dart ^3.11.0；build ^4.0.9；build_config >=1.3.2 <1.4.0 | BSD-3-Clause | 2026-10-07；tools.dart.dev；160 pub points | 无已知通告 |
| sqlite3 | 传递（drift） | 实际解出 3.9.3；Dart >=3.10.0；hooks/code_assets/native_toolchain_c | MIT | 2026-12-06；simonbinder.eu；150 pub points | 无已知通告 |
| SQLite3MultipleCiphers | 预编译 native | 包 changelog 记录 3.9.2 更新到 2.7.0，3.9.3 未声明再次更新 | MIT；SQLite 公有领域 | 活跃 | OSV 不覆盖 C 代码，需构建后核对 |

- 归档字节与 SHA-256：drift 16,804,802 / `3eafa443…c853d4`（含示例与文档，不等于 APK 增量）；drift_dev 327,721 / `9a0fc61d…415671`；build_runner 311,274 / `6feadd32…ac9dc5`；path_provider 163,311 / `a7f4874f…884825`；sqlite3 190,427 / `8efa54b1…cb1e7d`。下载归档重算 SHA-256 与 pub 元数据一致；许可证取自归档 `LICENSE`。
- 只读解析：复制 `mobile/pubspec.yaml` 与 `mobile/pubspec.lock` 到 `.tmp/m2-4-prep/plain` 与 `.../cipher`，只在副本中加入候选依赖和 `hooks` 配置。设置 `FLUTTER_ROOT=D:\softWare\flutter-3.50.1` 后执行 `dart pub get --dry-run` 退出 0；`flutter pub get --dry-run` 完成解析但退出 1，因为 Flutter 包装器随后检查不存在的 `.dart_tool/package_config.json`（dry-run 不写该文件），不是解析失败。含/不含 `source: sqlite3mc` 的两份副本解析结果一致。
- 解析结果：`Would change 37 dependencies`，即 36 个新增包 + `path_provider` 由传递改直接；没有既有版本变化。关键解出：`sqlite3 3.9.3`、`build 4.0.11`、`build_config 1.3.3`、`analyzer 14.7.0`、`source_gen 4.3.1`、`dart_style 3.1.14`、`sqlparser 0.45.1`、`native_toolchain_c 0.19.6`。未出现 `drift_flutter`、`sqlite3_flutter_libs` 或 `workmanager`。
- 约束核对：`drift_dev 2.35.3` 的 `build >=3.0.0 <6.0.0` 与 `build_runner 2.16.2` 的 `build ^4.0.9` 交于 4.0.11；`build_config` 交于 1.3.3；`analyzer` 交于 14.7.0；Dart 3.14.0 满足三者 SDK 下限。官方 Drift setup 页面当前示例正是 drift 2.35.4 / drift_dev 2.35.3 / build_runner 2.16.2 / path_provider 2.1.6。
- 未升级/未选择：`build_runner 2.17.1`、`build 5.0.0`、`build_config 1.4.0` 等 8 个更新版本受现有约束不进入本次候选；未为了追新改约束。

**原生构建与体积影响（待首次构建验证）**

- `drift` 从 2.32.0 起在 Flutter 原生平台不再需要 `sqlite3_flutter_libs`；`sqlite3_flutter_libs` 0.6.0 已是 EOL 空包。候选明确不引入它。
- `sqlite3 3.9.3` 的 build hook 在 `source: sqlite3mc` 下走预编译分支，从 GitHub Releases 下载 `libsqlite3mc.<abi>.so` 并校验包内 SHA-256；默认不编译 C，不需要新增 NDK/AGP 插件。Android arm64 资产 2.09 MB（SHA-256 `a50c9218cfae18d6e182c485e9cdc3c2f932ae6ff3d508bd4578d432c23f6e89`）；上游 SQLite 为 1.80 MB；arm 2.14 MB、x64 2.21 MB（同一 release 页面）。多 ABI 打包时每 ABI 各带一份；实际 APK 增量未构建，不能以 pub 归档大小代替。
- 首次 `flutter run` 需要访问 GitHub Releases（或经批准的镜像）；下载/缓存后才进入正常构建。若网络阻断，构建会失败；运行期仍用 `PRAGMA cipher_version` 失败关闭，防止 native asset 加载失败时回退到系统 SQLite。可选的 `url_pattern` 镜像或 `source: source` 本地编译均需用户批准；后者会引入 C 编译时间和工具链要求，本轮不建议。
- 现有 Android 工具链（AGP 9.3.1/Gradle 9.5.0/Kotlin 2.4.20/Java 17、minSdk 26、compileSdk 36）不新增插件或 Manifest 权限；`path_provider` 提升为直接依赖不新增包/插件。首次构建仍需在真机调试前验证 Flutter 3.50.1 的 hooks/native assets 路径确实生效。
- 体积口径：Dart 侧新增包中大部分是 dev/build 工具，不进入 APK；运行时新增主要是 drift/sqlite3 的 Dart 代码和上述 native 库。未构建，不能给出 APK 精确增量；首次原生构建耗时也未测量。

**加密草稿与密钥方案（候选，待批准）**

- 每账号一个应用私有 SQLite 文件，建议位于 `getApplicationSupportDirectory()` 下的专用子目录，文件名用账号 ID 的 SHA-256 截断，不把账号/邮箱/正文写进文件名；若需要更强的文件名不可关联性，再评估随机 fileId + 安全存储映射。数据库用 Drift `NativeDatabase.createInBackground(File(...))`，在后台 isolate 打开，避免 UI 卡顿。
- 密钥为每账号 `Random.secure()` 生成的 32 字节随机值，base64url 编码后作为 passphrase 存储；不做口令派生、不复用 refresh token、不写日志。密钥存现有 `flutter_secure_storage` 的独立实例：`AndroidOptions(storageNamespace: 'loveday.drafts.v1', resetOnError: false)`；这样现有 `SessionStore` 的 `resetOnError: true`（默认命名空间）不会在会话存储出错时清掉草稿密钥。v11.2.0 的 `storageNamespace` 提供数据、算法标记和 Keystore alias 的隔离，已从本机插件源码核对。
- 打开顺序：读密钥 → `NativeDatabase.createInBackground` 的 `setup` 中先查 `PRAGMA cipher`/`PRAGMA cipher_version` 非空 → 固定 cipher（候选 `chacha20`，SQLite3MC 默认值；显式固定避免升级漂移）→ `PRAGMA key = '<base64url>'` → 执行一次 `SELECT ... FROM sqlite_master` 强制校验密钥 → 再建表/迁移。任何一步失败都抛出“本地草稿无法解锁”，不得降为明文、不得新建密钥覆盖旧库、不得 `deleteAll` 或静默清库。
- 密钥/文件组合：文件存在但密钥缺失 → 锁定并提示，保留文件；文件存在但密钥错误/损坏 → 提示，保留文件；文件不存在且密钥存在 → 可新建库；文件不存在且密钥不存在 → 新账号首次使用，生成密钥并建库。只有用户明确选择“删除本地草稿”并二次确认后才删文件/密钥；未同步草稿没有服务端草稿副本，若处于结果未确认状态，删除后可能无法追踪是否已写入。
- `allowBackup` 已为 false；加密库不会随 Android 备份恢复。若设备/Keystore 失效导致密钥不可读，按丢失处理，不清库、不降级。临时文件加密（`PRAGMA encrypt_temp_db`）和 cipher 固定值仍待安全评估/验收；未验证前不宣称“全盘/端到端加密”。
- 本地库只存草稿所需字段：`notebookId`、`entryId?`、`recordDate`（`YYYY-MM-DD` 文本，不做时区换算）、`title`、`body`、`baseVersion?`、幂等键、同步状态、首次/最近尝试时间、最后错误码、创建/更新时间；不存 access/refresh token、密码、验证码、完整邮箱、附件或真实媒体。每账号独立库，打开当前账号库时不查询其他账号文件。

**草稿保留、30 天幂等与前台同步规则**

- 本地未同步草稿没有 TTL：不因 30 天服务器幂等窗口到期、登录态变化、退出登录、账号切换、应用升级、重启或后台清理而删除。只有服务器确认写入（2xx）或用户手动删除（二次确认）才删除对应草稿/待同步项；服务器返回 404/409/410/429/503 都保留内容。
- 服务器已确认成功写入的幂等结果保留 30 天（M2-2 决策）。客户端在 30 天内对同一逻辑请求（同目标、同内容、同版本）复用同一幂等键；超过 30 天的“结果未确认”草稿不自动重发、不自动换键，标记为“需核对”，由用户先看时间线/详情确认，再选择标记已写入或明确重新提交（新键，提示可能重复）。从未提交过的草稿不受 30 天限制，可继续提交。
- 状态建议：`local`/`queued`（未发送）、`sending`（单飞中）、`uncertain`（请求可能已到服务器）、`conflict`（409 版本冲突）、`blocked`（404/410/校验失败）、`needsReview`（超过 30 天未确认）。保存 `firstAttemptAt`/`lastAttemptAt`；应用被杀时 `sending` 恢复为 `uncertain`。
- 回网且认证有效时，前台单飞按创建/排队顺序提交；网络/429/503 停止并保留，版本冲突保留输入并提供重新加载/继续编辑，幂等冲突换键前需用户确认。成功 2xx 后删除草稿/待同步项并刷新页面信号；不启动后台任务、定时器或 Workmanager，不做附件/跨端同步。若离线期间个人本归档/失效，按服务端 404/权限结果保留草稿并提示，不自动改归属或换本。
- 同一草稿提交期间编辑器只读或排队到下一轮；内容/版本变化生成新键。若上次 `uncertain`，用户修改内容前必须先核对或明确“另存为新草稿”，不得静默换键重发。`notebookId` 和 `lastPersonalNotebookId` 需本地保存，离线冷启动新建草稿时使用上次已知的个人本；没有已知本时提示需联网加载，不伪造本 ID。

**离线冷启动与会话边界**

- 当前 `AuthController` 的实际路径：`restoreSession` 在刷新网络错误/未知结果时调用 `_endSession` 并清空 `loveday.session.v1`，回到登录；`_performRefresh` 同样；`_onSessionRejected` 对 401 清会话；`rotationPending` 启动直接遣散；`logout` 网络失败保留会话。`SessionStore` 只有 refresh token/rotation/registration，没有账号 ID；`SessionStore` 使用默认安全存储和 `resetOnError: true`。因此现有代码在离线冷启动后无法知道“上次账号”，也没有本地草稿入口。
- 最小持久化方案：不改变“网络/刷新结果未知不自动重试旧 refresh、明确 401/撤销回登录”的边界；只在成功认证（`loadMe` 拿到 `user.id`）后把 `lastAccountId`、`locked=false`、`lastPersonalNotebookId` 写入独立草稿命名空间。显式登出成功/401、`_onSessionRejected`、重置密码、启动 `rotationPending` 时置 `locked=true`；刷新网络错误遣散会话时保持“未显式退出”的解锁状态，但会话仍按现有逻辑清除，不保留/不重发旧 refresh。
- 登录页在 `lastAccountId != null && !locked` 时提供“本地草稿”入口，走独立的 `/offline-drafts` 路由/页面，只读本地库，不调用 `/diary`、`/notebooks` 或任何 API，不把本地账号当成服务端鉴权。现有 `DiaryEditorPage._load` 先取 `/notebooks`（编辑时再取 `/entries/{id}`），复用它需要绕过多处网络路径；建议独立最小本地草稿列表/编辑页，只在实现时确认有复用收益再抽取共享文本表单，不在现有页面加无鉴权分支。同账号重新登录成功后解锁并前台同步；另一账号登录只打开自己的库，前账号的草稿保持锁定、不可读不可发，直到前账号再登录。入口位置/文案属于新 UI 决定，待产品确认；不擅自加到设置或主导航。
- 若离线冷启动时用户选择继续编辑，只写本地加密库；保存后提示“已保存本地草稿，联网并登录后同步”，不宣称服务器已保存。回网后若会话已按现有边界清除，需要同账号重新登录才能同步；不自动重发旧 refresh。会话恢复 429/503 时保留现有 `restoreFailure` 重试路径，本地草稿仍可打开。
- 迟到响应：同步控制器按账号/会话代次校验，旧账号的 API 结果不得写入新账号的草稿或界面；账号切换时先关闭旧库再开新库。

**USB 真机最小验证方案（待批准，本轮未执行）**

1. 一次性本机回环后端 + 合成账号；首次 `flutter run --debug` 走正常构建，观察 sqlite3 build hook 下载/缓存、安装和启动；确认 `PRAGMA cipher_version`/`cipher` 非空（只在调试日志/断言中，不记录密钥）。可用 `run-as` 读取应用私有库头 16 字节，确认不是 `SQLite format 3\0`（仅调试包，需用户批准设备命令）。
2. 登录账号 A，打开个人本/编辑器让 `lastPersonalNotebookId` 落地；用 `adb reverse --remove tcp:53000` 或等价方式断开一次性 API（不改系统网络设置），离线写合成正文、选昨天、空标题，保存本地草稿；确认提示是“本地草稿”而不是“服务器已保存”。
3. `adb shell am force-stop com.loveday.loveday` 彻底退出，从桌面重开（同一安装，不重新构建）；确认登录页出现本地草稿入口，打开后正文和日期仍在。此步验证磁盘持久化 + 加密库打开。
4. 恢复 `adb reverse`，用账号 A 重新登录（若会话已按现有边界清除；这是预期，不是失败）；前台同步只产生一篇：时间线该日期只多一条，草稿项消失；后端只收到一次成功创建（重试时同键）。
5. 可选账号隔离断言：离线草稿存在时登录账号 B，B 的时间线/草稿列表不可见该内容，B 不能发送；退出 B、登录 A 后草稿仍在并可同步。仅在主线通过且时间允许时做，不扩大为完整回归。
6. 纯 Dart UI 调整在同一调试会话 `r` 热重载；原生依赖/pubspec/Gradle 变化才重启或重建；不反复打包。失败时保留日志/截图（不含真实数据/密钥），清理临时账号、后端、`adb reverse`、安装包和合成数据。
7. 未覆盖：真实 30 天等待（用定向测试/合成时间另行批准）、release/签名、其他 ABI/设备、Keystore 失效、真实 429/503/409/404/410、全量回归。USB 只做最小主线，不操作共享/生产。

**授权更新与未验证边界**

- 准备任务交接时列出的事项：安装并锁定四个候选依赖；`sqlite3` 是否提升为直接版本钉（当前 3.9.3 为传递解出，发布仅 3 天；可选 3.9.2/3.9.1 复跑解析）；`source: sqlite3mc` 的 GitHub 下载/内网镜像；cipher 固定值、密钥丢失 UX、临时文件加密；离线草稿入口/路由/文案；生成代码是否入库；30 天边界定向测试；账号删除/卸载时本地草稿处置。M2-4 按已批准的四个依赖与保留规则启动；内网镜像、替换版本、扩展测试与账号注销保持原范围。
- 用户在准备任务运行期间明确批准四个精确版本、加密草稿保留规则及 USB 真机最小验收。该回复授权接续实施。准备任务继续按原任务只读执行，未安装或改锁文件。
- 未验证/未执行：未实际 `pub get`/安装、未构建/APK、未安装/操作手机、未启动容器/服务、未向 LoveDay API 发请求、未迁移、未跑测试、未改源码/设置、未暂存/提交/推送。以上为准备任务没有执行的事项；接续实施与真机验证以用户最新授权为准。

### M2-4 第一切片：加密草稿库与持久化待同步状态（2026-12-09）

承接已推送 `dev@98e3bf3` 与只读准备 `task_a96349e45e3b`。派发 `ctx_a5694c6f1c39` / `task_560161162146`；`orca --version` 1.4.297、`opencode --version` v2.4.3，`worker-show` 的 requested/effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；环境 `AI_AGENT=opencode`，OpenCode 会话 `ses_da767e123ffeEop9n6p81T7Ing`（目录 `C:/Users/14485/orca/workspaces/LoveDay/dev-3`）的 `session_v2.model` 为 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`。本切片只改移动端与本地文档；未改服务端、`openapi.yaml`、错误码表、DDL、迁移、Manifest、Gradle、签名或已批准版本；未暂存、提交或推送。

**范围与文件**

只实现数据层：加密草稿库、账号作用域、有序待同步队列状态和最小读写接口；退出/离线打开、同步控制器、页面入口和 UI 留给下一切片。

FILES：

- 新增 `mobile/lib/features/drafts/draft_database.dart`：Drift 表、schema v1、索引与唯一约束。
- 新增 `mobile/lib/features/drafts/draft_database.g.dart`：`drift_dev 2.35.3` 生成代码；生成器缓存不提交。
- 新增 `mobile/lib/features/drafts/draft_models.dart`：账号作用域、不可变请求快照、保存结果与异常。
- 新增 `mobile/lib/features/drafts/draft_ids.dart`：草稿/队列 UUID v4 生成。
- 新增 `mobile/lib/features/drafts/draft_key_store.dart`：`loveday.drafts.v1` 安全存储命名空间内的文件映射与 32 字节密钥索引。
- 新增 `mobile/lib/features/drafts/draft_store.dart`：SQLite3MultipleCiphers 打开顺序、草稿/队列事务与同步状态迁移。
- 新增 `mobile/lib/features/drafts/draft_registry.dart`：按账号打开/关闭应用私有库、目录与文件映射、失败关闭。
- 新增 `mobile/lib/features/drafts/draft_providers.dart`：`draftStoreRegistryProvider`。
- 修改 `mobile/pubspec.yaml`：四个直接依赖精确锁定与 `hooks.user_defines.sqlite3.source: sqlite3mc`。
- 修改 `mobile/pubspec.lock`：依赖解析结果。
- 修改本地 `docs/devpack_R0.1_rebuilt/DELIVERY.md`、`DECISIONS.md`、`CLIENT.md`（`docs/` 按仓库规则不提交）。

**依赖解析与许可**

`flutter pub get` 输出 `Changed 37 dependencies!`：36 个新增包 + `path_provider` 由传递改为直接；`mobile/pubspec.lock` 对比 `dev@98e3bf3` 为 36 新增、0 移除、0 个既有版本变化，`sdks` 仍为 Dart `>=3.14.0 <4.0.0`、Flutter `>=3.47.0`。四个直接依赖按批准版本精确锁定：`drift 2.35.4`、`path_provider 2.1.6`、`drift_dev 2.35.3`、`build_runner 2.16.2`；`sqlite3 3.9.3` 为 `drift` 的传递解析，不新增直接版本钉。未出现 `drift_flutter`、`sqlite3_flutter_libs` 或 `workmanager`；未升级 `build_runner 2.17.1`、`build 5.0.0`、`build_config 1.4.0` 等 8 个受现有约束排除的新版本。

关键解析树（`flutter pub deps --style=compact`）：

```text
drift 2.35.4 [async convert collection meta stream_channel sqlite3 path stack_trace web]
sqlite3 3.9.3 [collection ffi meta path web typed_data hooks code_assets native_toolchain_c crypto]
path_provider 2.1.6 [flutter path_provider_android path_provider_foundation path_provider_linux path_provider_platform_interface path_provider_windows]
build_runner 2.16.2 [analyzer args async build build_config build_daemon built_collection built_value ...]
drift_dev 2.35.3 [analyzer 14.7.0 build 4.0.11 build_config 1.3.3 source_gen 4.3.1 ...]
```

36 个新增包（版本）：`_fe_analyzer_shared 111.0.0`、`analyzer 14.7.0`、`build 4.0.11`、`build_config 1.3.3`、`build_daemon 4.1.7`、`build_runner 2.16.2`、`built_collection 5.1.2`、`built_value 8.13.1`、`charcode 1.4.0`、`checked_yaml 2.0.4`、`cli_util 0.6.2`、`convert 3.1.2`、`dart_style 3.1.14`、`drift 2.35.4`、`drift_dev 2.35.3`、`file 7.0.1`、`glob 2.2.0`、`graphs 2.3.2`、`http_multi_server 3.2.3`、`io 1.1.0`、`json_annotation 4.12.0`、`native_toolchain_c 0.19.6`、`pool 1.5.3`、`process 5.0.6`、`pubspec_parse 1.7.0`、`recase 4.1.0`、`shelf 1.4.3`、`shelf_web_socket 3.0.0`、`source_gen 4.3.1`、`sqlite3 3.9.3`、`sqlparser 0.45.1`、`stream_transform 2.1.2`、`watcher 1.2.1`、`web_socket 1.0.1`、`web_socket_channel 3.0.3`、`yaml_edit 2.2.4`。`path_provider 2.1.6` 已在原锁定树中，本轮只改依赖类型。

许可影响：36 个新增包全部为 BSD 或 MIT（`drift`/`drift_dev`/`sqlite3`/`sqlparser` MIT；`build_runner`/`path_provider` 及其余构建、工具包为 BSD 系列），未发现 GPL/AGPL/LGPL。`SQLite3MultipleCiphers` 原生库为 MIT、SQLite 为公有领域（依据准备任务归档与上游；本轮未下载原生库，未做二进制许可复核）。OSV 对 36 个新增包按锁定版本批量查询为 0 个已知通告；`path_provider 2.1.6` 沿用准备任务 0 通告。Pub 包未发现 npm `preinstall`/`install`/`postinstall` 脚本；`sqlite3 3.9.3` 有 Dart build hook，`source: sqlite3mc` 走预编译分支，从 GitHub Releases 下载并校验包内 SHA-256。本轮未执行该 hook，`.dart_tool/hooks_runner` 无 `sqlite3` 原生输出。

**表、索引与持久化接口**

`draft_account_states`（单行，`id=1`）：`account_id`、`api_origin`、`last_personal_notebook_id`、`created_at`。打开时校验单行元数据与当前 `DraftAccountScope` 完全一致；不一致按 `scopeMismatch` 失败关闭，不覆盖。

`drafts`：`id`（UUID v4）、`account_id`、`notebook_id`、`record_date`（`YYYY-MM-DD` 文本，不做时区换算）、`title`、`body`、`entry_id?`、`base_version?`、`local_revision`、`created_at`、`updated_at`。`entry_id` 唯一约束（SQLite 允许多个 NULL，支持多篇新建草稿）；`(account_id, updated_at)` 索引。

`pending_sync_items`：`id`（UUID v4）、`draft_id`、`draft_revision`、`operation`（`create`/`update`）、`notebook_id`、`entry_id?`、`base_version?`、`record_date`、`title`、`body`、`idempotency_key`、`request_snapshot`、`status`、`position`、`first_attempt_at?`、`last_attempt_at?`、`next_attempt_at?`、`retry_after_seconds?`、`last_error_code?`、`created_at`、`updated_at`。状态为 `queued`/`sending`/`waiting`/`uncertain`/`conflict`/`blocked`/`needsReview`；`(draft_id, position)` 与 `status` 索引。`request_snapshot` 是规范化 JSON（`method`、`path`、`entryId`、`baseVersion`、`body`），插入后无更新路径。

最小接口：`DraftStore.saveDraft`、`confirmSynced`、`markAttemptStarted`、`markUncertain`、`markWaiting`、`markConflict`、`markBlocked`、`markNeedsReview`、`findDraft`、`findDraftForEntry`、`listDrafts`/`watchDrafts`、`listPendingSyncItems`/`watchPendingSyncItems`、`saveLastPersonalNotebookId`/`readLastPersonalNotebookId`、`close`。`DraftStoreRegistry.open/close/closeAll` 管理按账号打开/关闭；`draftStoreRegistryProvider` 只提供注册表，不自动接入认证或 UI。

**事务与状态规则**

`saveDraft` 在单个 Drift 事务内完成：校验 `entryId`/`baseVersion` 成对、`notebook_id` 不可变、同一 `entry_id` 不重复；按当前内容生成规范化快照；若最新队列项的 `request_snapshot` 与 `draft_revision` 都与当前草稿一致，复用原幂等键且不产生新版本；否则递增 `local_revision`、更新草稿、删除同一草稿中从未尝试过的 `queued` 项，并插入新的 `queued` 项和新的 24 字节随机幂等键。

编辑既有日记时，提交中的旧版本成功但草稿已有新文字：`confirmSynced` 只删除 `id`、`draft_id`、`draft_revision` 匹配的队列项；仅当草稿 `local_revision` 也匹配时才删除草稿，因此迟到成功不会抹掉新文字。新建草稿在 `sending`/`waiting` 期间禁止改文（`DraftSubmitInProgressException`），避免迟到的创建成功与后续创建请求产生重复；编辑草稿允许排队下一轮。存在 `uncertain`/`needsReview` 项且内容变化时抛 `DraftNeedsReviewException`，不静默换键；同一内容保存则复用原项。

`markAttemptStarted` 只允许 `queued`/`waiting`，`waiting` 未到 `next_attempt_at` 时拒绝；草稿已不存在时拒绝，同一草稿存在 `uncertain`/`needsReview` 项时拒绝开始发送其他项，存在其他 `sending` 项或更早的 `queued`/`waiting` 项时也拒绝，保证同一草稿单飞且按 `position` 顺序发送。`sending` 期间进程被杀由下次打开恢复为 `uncertain`。`markUncertain`/`markWaiting`/`markConflict`/`markBlocked`/`markNeedsReview` 记录 `first_attempt_at`（仅首次）、`last_attempt_at`、`next_attempt_at`、`retry_after_seconds` 与 `last_error_code`。打开时把 `sending` 改为 `uncertain`；把 `first_attempt_at` 达到或超过 30 天的 `uncertain` 改为 `needsReview`，供下一切片核对。没有草稿 TTL，30 天只用于幂等结果核对，不删除未发送草稿；没有手动删除方法，留给经确认 UI。

**加密、密钥与账号作用域**

每账号一个 `getApplicationSupportDirectory()/drafts/draft_<fileId>.sqlite`，`fileId` 为 16 字节随机 base64url（22 字符），文件名不含账号、邮箱、标题或正文。密钥为每账号 `Random.secure()` 生成的 32 字节 base64url（43 字符），与 `fileId`、`apiOrigin`、`accountId` 一起存入现有 `flutter_secure_storage` 的独立实例：`AndroidOptions(storageNamespace: 'loveday.drafts.v1', resetOnError: false)`，记录名 `loveday.draft-keys.v1`，与会话 `loveday.session.v1` 的默认命名空间和 `resetOnError: true` 隔离。

账号作用域由 `DraftAccountScope.confirmed(apiOrigin, accountId)` 绑定规范化 origin 与经服务器确认的账号 ID；同一账号 ID 在不同 origin 下得到不同作用域、文件和密钥。文件映射采用随机 `fileId` + 安全存储索引，而不是准备建议的账号 ID SHA-256 截断：不新增直接 `crypto` 依赖，文件名不可关联，索引丢失时可通过“目录中存在未登记文件”失败关闭，避免静默重建。这是本切片的实现选择，待独立审核确认。

打开顺序：读取/创建密钥索引 → 若文件已存在，先读前 16 字节，发现明文 `SQLite format 3\0` 或过短头则 `wrongKeyOrCorrupt`，不打开 → `NativeDatabase.createInBackground`（`readPool: 0`，单连接）的 `setup` 中检查 `PRAGMA cipher`/`cipher_version` 非空 → `PRAGMA cipher = 'chacha20'` → `PRAGMA plaintext_header_size = 0` → `PRAGMA key = '<base64url>'` → `SELECT count(*) FROM sqlite_master` 校验密钥 → 检查活动的 `PRAGMA cipher` 为 `chacha20` → Drift schema v1 迁移 → 写入/校验作用域元数据 → 再次检查文件头不是明文。任一失败抛 `DraftStoreException`，不降为明文、不删除文件、不新建密钥覆盖；文件不存在且密钥存在时允许新建库，符合准备边界。`allowBackup` 已为 false；本轮未声称“端到端加密”或“全盘加密”，`PRAGMA encrypt_temp_db` 未启用，留待安全评估。

**命令与结果**

本机 Windows 需要显式 `FLUTTER_ROOT=D:\softWare\flutter-3.50.1`，Dart 使用 `D:\softWare\flutter-3.50.1\bin\cache\dart-sdk\bin\dart.exe`；Flutter 3.50.1 stable、Dart 3.14.0。`mobile/` 内实际执行：

- `flutter pub get`：退出 0，`Changed 37 dependencies!`，再次执行无进一步变化；`Got dependencies!`，8 个包有受约束排除的更新版本未升级。
- `dart run build_runner build`：退出 0，生成/更新 `mobile/lib/features/drafts/draft_database.g.dart`；最后一次 `Built with build_runner/aot in 14s; wrote 10 outputs`。首次运行曾带已被 2.16.2 移除并忽略的 `--delete-conflicting-outputs`，可复现命令以无该选项为准。生成器缓存与原生资产缓存均在 `.dart_tool/`，已被 `.gitignore` 排除。
- `dart format --output=none --set-exit-if-changed lib/features/drafts`：退出 0，`Formatted 8 files (0 changed)`。
- `dart analyze lib/features/drafts`：退出 0，`No issues found!`。
- `flutter analyze --no-pub`：退出 0，`No issues found!`。
- OSV Pub `querybatch`：36 个新增包按锁定版本查询，0 个已知通告。

**未执行与待验项**

- 未运行 `flutter build apk`、Android 原生构建、`flutter run`、USB 真机或共享环境；`sqlite3 3.9.3` 的 `sqlite3mc` 预编译原生资产尚未下载/校验，首次构建的 GitHub Releases 网络、hooks/native assets 路径和 APK 体积未验证。
- 未做运行时加密断言：没有缓存的原生库，未打开真实加密库；`PRAGMA cipher`/`cipher_version`、文件头、错密钥、密钥缺失、Keystore 失效、账号隔离和 30 天状态边界均待 Android/USB 或另获批准的定向测试。
- 未跑测试、未新增测试目录；未做 30 天定向测试、迟到成功/冲突/429/503/404/410 场景、账号删除/卸载本地草稿处置、release/R8/混淆、其他 ABI/设备、`encrypt_temp_db` 安全评估。
- 下一切片需接入 `AuthController`/`AppConfig`：仅在 `loadMe` 返回 `user.id` 后构造作用域；退出/401/切换账号时关闭旧库、保留文件与钥匙；补充 `lastAccountId`、`locked`、离线冷启动入口/路由/文案、草稿列表与编辑器、前台单飞有序同步、30 天核对 UX，以及经二次确认的手动删除与文件/密钥清理。创建成功后若需把排队中的创建改为更新，需新增显式转换路径；本切片为防重复，在新建提交中保持只读。
- 最新版本确认后按字面只删除匹配的队列项；旧版本 `waiting`/`sending` 项仍会保留，但草稿已不存在，`markAttemptStarted` 会以 `DraftNotFoundException` 拒绝发送。下一切片仍需清理或展示这些孤儿项，并对仍存在草稿的旧项按最新 `local_revision`/`position` 选择，避免旧内容覆盖新内容；或者增加显式的 `superseded` 状态。`uncertain`/`needsReview` 的核对 UX 和“明确重新提交（新键）”动作也留待下一切片；“标记已写入”可由 `confirmSynced` 表达。
- 未暂存、未提交、未推送、未发布；工作区保持未暂存状态。

### M2-4 第二切片：离线草稿入口与前台同步（2026-12-09）

承接已推送 `dev@98e3bf3`（`98e3bf312c698e3978349052d26b0376f42e12f7`）与 M2-4 第一切片的未提交工作树，实施用户批准的本地草稿入口、离线恢复与前台同步。派发 `ctx_f89f138d3907` / `task_e939cfd1d6fe`，Orca 会话 `3b92ea31-d1d4-46ed-aa51-61a473b6fb40`。开工前核对 `orca --version` 为 `1.4.299`、`opencode --version` 为 `v2.4.3`；`orca orchestration worker-show --dispatch ctx_f89f138d3907 --json --full` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；环境 `AI_AGENT=opencode`。本机 OpenCode `session_v2` 中会话 `ses_da71f403fffesoYZ0mnPp9eYzI`（目录 `C:/Users/14485/orca/workspaces/LoveDay/dev-3`）的 `model` 为 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`。本轮只改移动端与本地文档；未改服务端、`openapi.yaml`、错误码表、DDL、迁移、Manifest、Gradle、签名或依赖版本；未暂存、提交、推送、构建、安装、启动后端、发 API 请求或跑测试。

**范围与文件**

FILES：

- 新增 `mobile/lib/features/drafts/draft_access_store.dart`：在 `loveday.drafts.v1` 安全存储命名空间保存最后确认账号、API origin 与本地访问开关；不存邮箱或 token。
- 新增 `mobile/lib/features/drafts/draft_sync_controller.dart`：账号作用域打开/关闭、显式锁定、离线可用状态、前台单飞队列、重试与 30 天核对、页面同步结果查询。
- 新增 `mobile/lib/features/drafts/draft_list_page.dart`：当前账号本地草稿列表、状态、同步入口与二次确认删除。
- 新增 `mobile/lib/features/drafts/draft_editor_page.dart`：离线可用的本地草稿编辑、保存、冲突核对、重试、标记已写入与删除。
- 新增 `mobile/lib/features/drafts/draft_presentation.dart`：草稿状态与摘要文案。
- 修改 `mobile/lib/features/drafts/draft_store.dart`：手动删除、重试入队、按服务器版本重建后续更新、30 天未确认尝试、清理被新修订取代的冲突/失败项。
- 修改 `mobile/lib/features/drafts/draft_providers.dart` 增加访问状态存储；`draft_models.dart` 沿用第一切片。
- 修改 `mobile/lib/features/auth/auth_controller.dart`、`auth_page.dart`：网络未知导致会话结束时保留本地草稿资格；显式登出/401/安全存储失效/轮换未完成时锁定；登录页提供本地草稿入口。
- 修改 `mobile/lib/app/router.dart`、`main.dart`：新增 `/drafts`、`/drafts/new`、`/drafts/:id` 与本地入口守卫。
- 修改 `mobile/lib/features/diary/diary_editor_page.dart`、`diary_page.dart`、`diary_calendar_page.dart`、`diary_requests.dart`：现有编辑器改为先写本地草稿再做前台同步、恢复本地草稿、刷新个人本 ID、冲突核对/保留修改、本地入口；幂等键可从既有快照还原。
- 修改本地 `docs/devpack_R0.1_rebuilt/DELIVERY.md`、`CLIENT.md`（`docs/` 按仓库规则不提交）。

**行为摘要**

- 登录页在本地访问未锁定且 origin 匹配时提供“本地草稿”，走独立本地路由，不调用 `/diary`、`/notebooks` 或任何 API；个人本菜单和现有编辑器同样可进入。草稿保存 notebookId、entryId/baseVersion、日期、标题、正文和账号作用域；空标题、正文、归属与日期可恢复。
- 编辑器保存先写加密草稿并提示“草稿已保存”；仅该保存动作生成排队项。在线且会话有效时立即触发前台同步；成功提示“日记已保存/更新”，失败保留草稿并显示“等待同步/等待重试/保存结果未确认/需要核对最新版本/无法同步/需要人工核对”。
- 前台同步单飞并按 position 顺序执行；网络失败最多自动重试 3 次，429/503 按 `Retry-After` 设置一次性定时器；退后台取消定时器，空队列不轮询。5xx/超时/未知结果不换键；409 版本冲突保留草稿并停止该草稿后续项；404/410 保留并标记无法同步；超过 30 天的未确认首次尝试标记为人工核对且不自动换键发送，未发送草稿无本地 TTL。
- 旧版本成功确认后按 `draftRevision` 只清理匹配项；若本地已有更新修订，则把草稿与未发送的后续更新重建到服务器新版本（新请求体因此使用新幂等键），不抹掉较新文字。
- 显式登出、401、安全存储失效或启动时 `rotationPending` 立即锁定本地入口，并在当前同步结束后关闭该账号库（文件与密钥保留）；刷新网络结果未知时清除旧 refresh、保留本地入口但停止同步；同账号重新登录后解锁并同步；账号切换或 API origin 变化不打开旧账号库。手动删除草稿二次确认，结果未确认/同步中会额外提示服务器可能已有内容。

**命令与结果**

在 `mobile/` 内执行（`FLUTTER_ROOT=D:\softWare\flutter-3.50.1`、Dart `3.14.0`、Flutter `3.50.1`）：

- `dart format --output=none --set-exit-if-changed lib/features/drafts lib/features/diary/diary_editor_page.dart lib/features/diary/diary_page.dart lib/features/diary/diary_calendar_page.dart lib/features/diary/diary_requests.dart lib/features/auth/auth_page.dart lib/features/auth/auth_controller.dart lib/app/router.dart lib/main.dart`：退出 0，`Formatted 21 files (0 changed)`。
- `flutter analyze --no-pub`：退出 0，`No issues found! (ran in 1.8s)`。

**未执行与待验项**

- 未运行 `flutter pub get`（本轮不改依赖）、`flutter build apk`、`flutter run`、USB 真机、Android 原生构建或共享环境；`sqlite3mc` 原生资产仍可能在首次构建时下载。
- 未做运行时加密断言、密钥缺失/错误、Keystore 失效、离线冷启动、账号切换/迟到响应、应用退后台/回前台、真实 401/409/429/503、30 天边界、删除中同步、真机 UI 或无障碍验证；未跑测试或新增测试目录。
- 未单独验证“登录成功但 `/me` 尚未完成即退出、下次恢复遇 429/503”的极端时序；该窗口仍按最后一次由 `/me` 确认的账号开放本地入口，需在真机或定向测试中确认是否可接受。
- 创建草稿同步成功后若页面仍持有未保存的新文字，不会自动生成第二篇；编辑既存日记的该场景会在下次保存时重新读取服务器版本。该边界留待真机确认。

**USB 真机最小联调方案（待执行，不扩大为全量回归）**

1. 复用已批准的 USB ADB 与同一 `flutter run --debug` 调试会话（已有依赖与原生缓存；如首次触发 `sqlite3mc` 下载，仅观察构建/hook，不另打发布包）。登录合成账号 A，打开个人本/编辑器使 `lastPersonalNotebookId` 落地。
2. 断开设备到一次性 API 的回环（如 `adb reverse --remove tcp:53000`），离线写合成正文、选昨天、空标题并保存；确认提示“草稿已保存”而非“日记已保存”。
3. `adb shell am force-stop com.loveday.loveday` 后从桌面重开（同一安装），确认登录页出现“本地草稿”，打开后正文、空标题和日期仍在。
4. 恢复回环，用账号 A 重新登录（若旧 refresh 已按现有边界清除，这是预期）；回前台后确认只新增一篇、草稿项消失、时间线与月历刷新。可行时再登录账号 B，确认看不到 A 的草稿；退出 B、登录 A 后草稿仍可同步。
5. 结束后清理一次性后端、`adb reverse`、安装包、合成账号与截图/日志（不含真实数据或密钥）；不在本轮执行 release、签名、全量回归或共享/生产操作。

### M2-4 USB 真机最小验收（2026-12-09，安装前阻塞）

承接已推送 `dev@98e3bf3` 与 `task_560161162146`、`task_e939cfd1d6fe` 的最终未提交工作树。派发 `ctx_2d4b13106568` / `task_afbcc02af3be`；`orca --version` 1.4.299、`opencode --version` v2.4.3；`worker-show` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；本机 OpenCode `session_v2` 中本轮会话 `ses_da6e9dd6dffeTKw5vO25M42v9y`（目录 `C:/Users/14485/orca/workspaces/LoveDay/dev-3`）的 `model` 为 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`，环境 `AI_AGENT=opencode`。本轮只做真机验收准备；未暂存、提交、推送，未改源码、契约、依赖版本或 Android/Gradle 配置。

**设备与隔离环境**

- 设备：单台 USB ADB device（不记录序列号），Android 16/API 36、arm64-v8a；开始前 `pm list packages com.loveday.loveday` 无该包、`adb reverse --list` 为空、`adb forward --list` 为空；未覆盖既有安装或端口映射。
- Docker Desktop 中共享 `loveday-dev-*` 容器保持运行且未触碰。一次性 `loveday-m24usb-pg-5a3914` 与 `loveday-m24usb-redis-5a3914` 仅监听 `127.0.0.1:54687` / `127.0.0.1:54688`，数据库 `loveday_m24usb_5a3914`；先应用当前 `schema.sql`，再执行 `node dist/migrations/run.js up`，A1 `1796369287925_email-outbox` 与 M2-1 `1796633600000_personal-notebooks` 成功；插入 1 个合成用户与 1 个 `PERSONAL` 本夹具，未发注册验证码、未启动 MailHog/SMTP。临时 Nest 启动器复用 `server/dist` 仅监听 `127.0.0.1:53043`，`GET /api/v1/health` 返回 200 `{"status":"ok"}`。
- 本机 Flutter 3.50.1 / Dart 3.14.0 / Node 24.18.0 / JDK21 / Android SDK 36；开始前 53043 未被占用。`adb -d reverse --no-rebind tcp:53000 tcp:53043`。终端显式设置 `FLUTTER_ROOT`、`ANDROID_HOME`、`ANDROID_SDK_ROOT`、`JAVA_HOME` 和 `PATH` 后执行 `flutter run --debug --no-pub --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000`；未执行 `flutter build apk`，未执行 `flutter pub get`。

**构建、原生资产与安装尝试**

- 首次直接运行 `flutter run` 时终端尚未继承 Android SDK 路径，Flutter 报 `No supported devices connected`，未产生构建或安装；在同一终端补齐环境变量后重新执行，才进入下文构建与安装阶段。
- 首次实际 `assembleDebug` 76.9 秒，APK 133,386,644 字节，构建成功。首次构建触发 `sqlite3 3.9.3` 的 `sqlite3mc` 预编译 hook：下载 `libsqlite3mc.so` 2,196,200 字节，SHA-256 为 `a50c9218cfae18d6e182c485e9cdc3c2f932ae6ff3d508bd4578d432c23f6e89`，与准备记录一致；`NativeAssetsManifest.json` 的 `android_arm64` 条目指向 `libsqlite3mc.so`，APK 内含 `lib/arm64-v8a/libsqlite3mc.so`。未出现 GitHub 网络阻断或原生资产校验失败；不以构建成功代替运行期加密证据。
- 安装阶段被设备系统拦截：`flutter run` 显示 Android 16/ColorOS `未验证应用提醒`。在设备上勾选“已知悉应用风险”并点“仍然安装”后，系统进入 `com.android.settings.password.ConfirmLockPassword`，要求输入手机锁屏密码。本轮没有该密码，且任务禁止自行修改手机安全设置，因此停止。用同一 APK 手动执行 `adb install --no-streaming -r -t` 也得到 `Failure [-99]`；logcat 对应 `installStage allowInterceptAdbInstallInInstallStage pkg:com.loveday.loveday`。未尝试绕过安装身份验证、未改安全设置、未安装任何包。
- 因此未建立 Flutter 调试会话，未执行登录、加密库运行时打开、cipher/文件头断言、断开 API、草稿排队、force-stop/重启、恢复同步、时间线回显或队列清理；热重载未发生，进程重开未执行。

**清理与未验证边界**

- 已停止临时 API（53043 无监听），`docker rm -f -v` 删除两个一次性容器，移除本次 `adb reverse tcp:53000`，确认本任务没有留下 `reverse`/`forward`；删除设备端临时 XML、截图与 `/data/local/tmp/m24-debug.apk`；确认 `pm list packages com.loveday.loveday` 仍无该包；删除 `docs/test/m24usb/` 下的启动器、状态、合成凭据、日志和截图。共享 `loveday-dev-*` 容器、端口映射、防火墙、系统设置与其他应用均未改动。工作区仍未暂存、未提交、未推送，`git status` 只保留交接时的未提交改动与未跟踪的 `mobile/lib/features/drafts/`。
- 未执行全量测试、release/签名、真实邮件、30 天等待、Keystore 破坏或共享/生产操作。
- M2-4 全部真机主线断言仍待验证：加密数据库运行时打开、cipher 与文件头、离线草稿入口、草稿持久化、force-stop 冷启动恢复、回网同步的单篇/队列清理、认证锁定和账号切换隔离。重试前置条件是在设备上完成一次 Android 16 安装确认并输入锁屏密码，或由用户明确授权变更安装身份验证设置；未获授权前不得自动绕过。

### M2-4 USB 安装确认与续验（2026-12-09）

重新发起同一 debug APK 的 USB 安装，用户在设备上完成身份确认，ADB 返回 Success。核对唯一 USB 设备、安装包 `com.loveday.loveday` 与宿主 APK SHA-256 `68937D736087E0551B6043D1536F15295661757F95F91AA969940EF58B187E1D` 一致。用户明确要求续做 USB 热重载最小验收并在完成后保留手机中的 LoveDay。接续任务使用 Flutter attach 复用现有安装；隔离容器、API 转发和临时材料按原口径清理，不卸载软件或清空设备应用数据。

### M2-4 USB 真机最小验收执行（2026-12-09）

承接 `task_560161162146`、`task_e939cfd1d6fe` 与安装确认任务 `task_afbcc02af3be` 的最终未提交工作树；本轮 `task_d092454f473a` / `ctx_0b89e2b4f5e3`。`orca --version` 1.4.300、`opencode --version` v2.4.3；`worker-show --dispatch ctx_0b89e2b4f5e3` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；`AI_AGENT=opencode`。设备为唯一 USB ADB device（不记录序列号），Android 16/API 36、arm64-v8a；安装包 `com.loveday.loveday` 版本 1.0.0、DEBUGGABLE、首次安装/更新时间 2026-12-09 13:31:50；设备 `base.apk` 与宿主 APK SHA-256 一致。未卸载、未清空应用数据、未重新安装覆盖、未修改设备安全设置。共享 `loveday-dev-*` 容器全程未触碰。

**隔离后端与连接**

- 一次性 `loveday-m24u2-pg` / `loveday-m24u2-redis` 仅监听 `127.0.0.1:54687` / `127.0.0.1:54688`，数据库 `loveday_m24u2`；先应用仓库 `schema.sql`，再执行 `node dist/migrations/run.js up`，A1 `1796369287925_email-outbox` 与 M2-1 `1796633600000_personal-notebooks` 成功。用合成账号 A、B 与各自 PERSONAL 本夹具，未发注册验证码、未启动 SMTP/MailHog。
- 临时 Nest 启动器复用 `server/dist`，仅监听 `127.0.0.1:53043`；`GET /api/v1/health` 返回 200 `{"status":"ok"}`；`adb reverse --no-rebind tcp:53000 tcp:53043`。
- 命令：`flutter attach --app-id com.loveday.loveday -d <唯一USB设备> --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000`。attach 通过 USB 发现已运行 debug 应用的 VM service，未执行 `flutter build apk`、`flutter pub get`、安装或重新打包。

**加密库运行时断言与代码差异**

- 首次打开“本地草稿”显示“本地草稿无法打开”，`DraftStoreException(encryptionUnavailable)`，草稿文件停留在 0 字节。临时只读诊断（已删除）显示：`PRAGMA cipher` 返回 1 行 `[chacha20]`，`PRAGMA cipher_version` 返回 0 行，`select sqlite_version()` 为 `3.54.1`。APK 内含 `lib/arm64-v8a/libsqlite3mc.so`，`NativeAssetsManifest.json` 将该 sqlite3 资产映射到该库；库本身是 SQLite3 Multiple Ciphers，不是系统 SQLite。
- 根因：该 SQLite3MC 2.7.1 构建不暴露 `PRAGMA cipher_version`，而 M2-4 第一切片的 `draftEncryptionSetup` 同时要求 `cipher` 与 `cipher_version` 非空，于是错误地按“加密不可用”失败关闭。
- 最小修正只改 `mobile/lib/features/drafts/draft_store.dart` 的打开前置检查：保留 `PRAGMA cipher` 非空作为加密库探针，移除对缺失 `PRAGMA cipher_version` 的硬性要求；密钥后的 `PRAGMA cipher == 'chacha20'`、`plaintext_header_size=0`、打开前后文件头非明文断言均保留。`dart format` 0 变更，`flutter analyze --no-pub` 退出 0，`No issues found!`。此修正仅通过 attach 的 R 热重启加载，未进入设备上的 APK；设备 APK 仍是修复前的断言。
- 修正后加密库成功打开：草稿库 40,960 字节，文件头 16 字节为 `71 06 5B 3F 14 29 E5 82 8B 44 E6 AB 88 3F 5F 17`，不是 `SQLite format 3\0`；未输出密钥、库内容或内部路径 ID。

**主流程与证据**

1. 账号 A 登录成功，个人本时间线加载。移除 `adb reverse tcp:53000` 后，写合成正文 `m24u2 offline draft A`、空标题、记录日期 2026-12-08（昨天）并保存；界面显示“等待重试”，后端 `entries` 仍为 0。此步证明先写本地加密草稿、未误报服务器已保存。
2. `adb shell am force-stop com.loveday.loveday` 后 `am start` 同一安装冷启动（`LaunchState: COLD`，TotalTime 992ms）；登录页显示“网络异常，请重新登录”。因设备 APK 仍是旧断言，冷启动当下没有“本地草稿”入口；attach 后 R 热重启加载修正内核，入口出现，列表显示“无标题 / 2026年12月8日 周二 / 等待重试 / m24u2 offline draft A”，编辑器恢复正文、空标题和 2026-12-08。数据库文件与密钥跨进程退出保留。
3. 恢复 `adb reverse` 并以 A 登录；前台单飞同步只创建一篇：后端 `entries=1`、`idempotency_keys=1`，记录日期 2026-12-08、标题空、正文一致、version 1；时间线只出现 12月8日一篇；再次进入“本地草稿”显示“没有本地草稿”，队列清除。
4. 显式退出 A 后登录页不再显示“本地草稿”（锁定生效）；登录 B 后时间线为“还没有日记”，A 的后端条目仍为 1，B 的本地草稿为空；设备存在 A、B 两个独立加密草稿文件。退出 B 再登录 A，12月8日条目仍在。验收结束前在后端仍运行时通过 App 正常退出 A，未清设备应用数据。
5. 热重载证据：attach 会话成功建立并多次执行 `R` 热重启（最后一次 `Restarted application in 2,997ms`）；本轮未使用 `r`，因为变更位于数据库打开初始化路径，必须重跑应用；未声称 `r` 已在运行时重新加载代码。

**清理与保留**

- 已停止临时 API（53043 无监听），`docker rm -f -v` 删除两个一次性容器，移除本次 `adb reverse tcp:53000` 与 attach 产生的全部 `adb forward`，确认 `adb reverse --list` / `adb forward --list` 为空；关闭两个本次创建的 Orca 终端；删除 `docs/test/m24u2/` 下的启动器、夹具、日志、截图与诊断备份，删除设备端临时 XML。
- `pm list packages com.loveday.loveday` 仍返回该包，版本 1.0.0、安装时间不变；运行 `run-as` 只读确认 `files/drafts/` 下两份 40,960 字节加密草稿库仍在；未卸载、未清空数据、未删除 LoveDay、未改安全设置。共享 `loveday-dev-*` 容器与端口映射未改动。
- 未暂存、未提交、未推送。工作区仍保留交接时的未提交 M2-4 改动，另加上述 `draft_store.dart` 最小修正；`mobile/lib/features/drafts/` 仍为未跟踪目录。

**未验证与边界**

- 设备上的 APK 仍含修复前的 `cipher_version` 断言，因此“不经过 attach 热重启”的真实冷启动仍会在打开加密草稿时失败；修正要通过后续构建/覆盖安装才会进入 APK。本轮按用户要求未重装、未重新打包。
- 未验证 release/签名、其他 ABI/设备、30 天幂等窗口、Keystore 失效注入、真实 409/404/410/429/503、全量回归；B 登录时没有未同步的 A 草稿可供跨账号内容隐藏验证，账号隔离只覆盖时间线与本地草稿库文件层面。
- 本轮没有新增测试文件，未运行测试套件；仅做上述真机断言与静态分析。

### M2-4 独立审核结论（2026-12-09）

审核未通过。独立审核确认 Flutter 静态分析和格式检查通过。通过 USB 热重启验证了加密草稿恢复与单篇同步，手机当前安装的 APK 仍包含旧的 `cipher_version` 断言，修正后的真实离线冷启动待验收。

- 核对服务器最新内容时，异步响应返回后缺少当前账号及草稿库校验，切换账号后可能显示上一账号的内容。
- 同步队列启动时检查前台状态，发送后续请求时未再次检查，退到后台后仍可能发起新请求。
- 删除确认只检查最近一项待同步记录，可能漏提示更早一项写入结果未知的风险。

待确认范围为修复以上三项并做定向检查，生成一次修正版调试包并保留应用数据覆盖安装，复验离线冷启动及回网仅同步一篇。当前工作区未提交、未推送。

用户随后确认修复三项，并指定由本人安装和手动验收。PM 将 Windows 下的隔离后端、ADB 转发、保留数据的覆盖安装、Flutter 热重载和手测清单写入 [CLIENT.md](CLIENT.md#windows-下通过-usb-部署到-android-手机)。本次代码交接以静态检查和独立复审为边界，真机结果待用户回报。

### M2-4 审核返修与手动验收交接（2026-12-09）

- 核对最新内容绑定账号代次、草稿库及编辑器读取代次。会话变化时仅移除原弹窗自己的路由，迟到结果不会更新界面或写入新会话的库。
- 同步队列在读取、领取及发送边界检查前台状态。领到后尚未发送的快照恢复原尝试字段和幂等键；已发请求继续确认结果，恢复前台后继续队列。
- 草稿列表和编辑器检查同一草稿的所有同步快照。删除事务再次检查 `sending`、`uncertain` 和 `needsReview`；若普通确认之后风险升级，先显示更强的确认提示再决定是否删除。
- 最终返修运行 `dart format --output=none --set-exit-if-changed lib/features/drafts`（14 文件，0 变更）与 `flutter analyze --no-pub`（No issues found），均退出 0。手册中的 PowerShell 与 Node 启动片段通过语法检查，Compose 配置通过 `config --quiet`。本轮没有启动后端、构建或安装 APK、操作手机、提交或推送。
- 当时的独立复审确认上述三项修复，整体 M2-4 未通过。同一草稿较早的 `uncertain` 或 `needsReview` 会阻止较新的 `queued` 项发送，列表与编辑器只显示新项，用户无法处理旧项。该问题交由下节单独处理。

### M2-4 队列核对入口修复

- 用户确认修复并保留较新草稿，允许只做本地最小测试。列表与编辑器共用选取规则，优先显示同一草稿最早的 `uncertain` 或 `needsReview`，其他情况显示最新项。保存时仍按原快照规则判重，人工确认沿用按修订处理的事务和服务端版本校验。
- 单个本地 Flutter Test 使用 Drift 内存数据库验证。旧实现选到较新 `queued` 而失败。修复后选到较早 `uncertain`，确认该旧项后，较新的标题、正文、修订、基础版本、队列项、幂等键和请求快照全部保留，下一次领取成功。一次性用例已清理。
- `flutter analyze --no-pub` 退出 0，草稿目录格式检查为 0 变更。未运行真机、APK 构建、后端或全量测试，未提交或推送。
- 独立复审通过本次队列修复。复核了列表与两个编辑入口的选取规则、本地回归输出、前台继续领取、原版本校验及 30 天待核对保护。M2-4 的修正版 APK 冷启动和真机续同步未在本轮验收。

### M2-5 独立收口与修正版 USB 验收（2026-12-10）

基线为 `dev@e70151d`，Run 为 `run_89fb952fbfd4`。运行验收由 `task_6911898f204e` 执行，实际为 `opencode-go/deepseek-v4.1-flash#max`。

- 从该基线执行一次 arm64 debug 构建，生成 133,391,076 字节 APK，SHA-256 为 `B74A3187A9B39630E7EB28192BA86A1E4DE0AA019FBD3B493252E3C8B54687FC`。通过 ADB 覆盖安装到 Android 16 真机，设备 APK 哈希与宿主一致，保留应用数据。冷启动由 `force-stop` 后打开应用验证，全程未 attach 或热加载。
- 隔离 PostgreSQL 16 和 Redis 7。应用基线 DDL 与 A1、M2-1 两条迁移，使用一个合成账号和个人本。断开 USB API 映射后保存空标题、昨天日期和唯一正文，后端日记和幂等行均为 0。真实冷启动后从「本地草稿」恢复原输入。回网并用同一账号登录后，时间线恰好一篇，草稿列表为空，后端日记与幂等行均为 1。再次冷启动仍只有一篇，日志只出现一次日记创建 201，无 5xx 或敏感字段。
- 已清理本次 API 转发、临时后端、隔离库及运行夹具。保留设备上的 LoveDay 和数据以及宿主调试包。详细记录见 [USB 验收报告](../test/m25-report.md)。未运行全量回归，未重新验真机的错误码、后台竞态、账号切换、Keystore 失效、30 天边界或文件头。真机证据以本次最小路径为准。
- PM 对该基线执行 `flutter analyze --no-pub` 和服务端 `npm run typecheck`，均退出 0。Git 跟踪工作区干净，未提交或推送。
- 独立复核 `task_02e6907cb7eb` 交付通过。M2 个人文字日记、月历和本地草稿主线无阻塞，可进入 M3 范围确认。本次最终 APK 未重跑注册至个人本、队列旧项核对和续同步、真机错误码、A/B 隔离、真实到期或密钥失效。这些边界按既有代码、接口或定向测试证据记录，不计入本轮真机验收通过范围。
- 记录供后续判断的非阻塞项包括恢复时的幂等冲突文案、过期未确认项无显式新键重提入口、队列回归为一次性测试。`e70151d` 是本地提交，相对本地 `origin/dev` 引用 `98e3bf3` 领先一个提交。

### 个人本离线使用与自动续登（2026-12-11）

基于 `dev@e70151d`，Run `run_3c1dcae96aa0`。用户确认整本个人文字日记自动下载、断网冷启动进入个人本、离线编辑保留，30 天从最近成功在线会话验证起算。超过 30 天仍可本地使用，重新连到服务端并确认会话到期后要求重新登录。同步在前台运行。

- 服务端实施 `task_d381f0ae1dfa`。复用会话表和令牌响应，登录及成功轮换按服务端时间刷新 30 天期限。`GET /api/v1/entries/offline` 只返回本人个人本的有效文字日记，按不可变 ID 分页。类型检查与构建均通过。隔离 PostgreSQL 和 Redis 的 11 项检查通过，覆盖 30 天到期边界、轮换续期、重放、分页、跨账户和墓碑。
- Android 实施 `task_00b50d36eeba`，补充 `task_612d21ef9b98` 和 `task_530d254898fc`。加密库 v1 到 v2 保留原草稿和待同步队列。个人本全量分页缓存与本地修改叠加，回网前台续登并同步，冷启动直接进入本地时间线。`flutter analyze --no-pub`、定向格式检查和 Drift 代码生成通过。具体步骤见 [Android 回归报告](../test/m26-offline-report.md)。
- 分页补充修复 `task_64d2ea5525f3` 覆盖较大个人本跨限流周期的下载。同一账号和前台会话内按 `Retry-After` 继续当前页，失败或取消时保留本地内容。PM 复跑最终 11 项本地回归，全部通过，包含冷启动路由、迁移、分页中断、离线改期、已保存修改保留、刷新响应断流、退出后的迟到探测及限流续拉。当前代码同时按业务错误码和 HTTP 429/503 判定可重试。
- PM 执行 `flutter build apk --debug --no-pub --target-platform android-arm64 --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000`，Gradle 92.4 秒，退出 0。调试包 `mobile/build/app/outputs/flutter-apk/app-debug.apk` 的 SHA-256 为 `219A8C6B32E57C1108C53E7EBB1A33D26C9D2BFAEECEAB0E01E744444EB5B05B`。
- `task_0c09869e7259` 及补充复核 `task_e18239bceda7` 未发现代码级阻塞。已保存修改和队列有持久化保护。复审指出回网身份状态切换时编辑页尚未保存的输入可能被重置，本轮验收验证明确执行保存的路径。
- USB 真机验收 `task_72edfa6984ca` 通过，安装包与设备 APK 的 SHA-256 一致。合成个人本有 26 篇文字日记。断开 API 后从桌面冷启动直接进入个人本，打开从未点开过的第二页历史日记并离线编辑。保存、强行停止并再次打开后，正文仍在。恢复 API 映射后自动续登，只发送一次编辑 PUT。目标版本从 1 变为 2，日记总数仍为 26，幂等记录仅 1 条。保留手机 App 与原有数据，清理隔离后端和本次转发。30 天和 401 边界由本地定向用例覆盖。详见 [USB 最小验收报告](../test/m26-usb-report.md)。改动保留在工作区，未提交或推送。

### M3-1 情侣本服务端闭环实现与隔离验收（2026-12-12）

承接已推送 `dev@7befdf1`，任务 `task_19371fd83f0a` / 派发 `ctx_98cd682f0665`。`orca orchestration worker-show --dispatch ctx_98cd682f0665 --json --full` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`；环境 `AI_AGENT=opencode`，OpenCode 会话 `ses_d981ae585ffex1hEp2SaZ61c3K` 的 `session_v2.model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`。本轮只改服务端、机器契约与本地文档；未暂存、提交、推送或发布。

已写/已改文件：

- `server/src/couple/`：新增邀请 DTO、controller、service 与情侣幂等 service；生成 32 字节 base64url 邀请码，只存 HMAC-SHA256，数据库时钟固定 24 小时；接受事务按 UUID 升序锁双方账号、锁后复核到期与活跃情侣本，原子提交消费、新本和两条成员。
- `server/src/notebooks/`：新增 `POST /notebooks/{id}/archive` 的 DTO、controller 和 service；归档按成员、用户锁、目标本锁的顺序执行，版本一致时归档并递增一次，已归档同版本返回现状，成员保留。
- `server/src/common/`：新增幂等键解析、共享 `entry-write:v1:${userId}:${key}` 事务级 advisory lock 和按 UUID 升序锁用户函数；`entries.service.ts` 改用共享锁函数，现有日记写行为保持不变。
- `server/src/database/schema.ts`：补 `couple_invitations` Kysely 类型；`server/src/auth/auth-rate-limit.service.ts` 新增独立 120 次/分钟/用户情侣桶；`server/src/common/api-error.ts`、`api-exception.filter.ts` 接入既有 `ACTIVE_COUPLE_NOTEBOOK_EXISTS` 安全文案；`app.module.ts` 注册新 provider/controller。
- 契约与文档：同步 `openapi.yaml` 的三端点描述、`contracts/error-codes.yaml` 的 409 含义、`API.md`、`ARCHITECTURE.md`、`DECISIONS.md`、README 状态与本节交付记录。
- 未改 `schema.sql`、迁移、依赖、锁文件、Android 或情侣日记读写；未新增测试子目录，一次性 harness 仅放在既有 `docs/test/`。

行为与边界：

- 邀请码为 43 字符 base64url；`couple_invitations` 只保存 HMAC 哈希。`expires_at` 与 `created_at` 由同一插入的数据库 `now()` 生成，精确为 24 小时；接受不延长。不同幂等键各自生成有效邀请；同键重放原 201，邀请已到期也返回原邀请码和原 `expiresAt`。
- 接受在 READ COMMITTED 单事务执行：事务幂等锁、按 UUID 升序锁两名用户、锁邀请；以锁后 `clock_timestamp()` 按 `<=` 复核，等于截止时间也过期。随后核对两账号未请求注销、双方均无活跃 `COUPLE` 成员本；冲突统一 409 且不消费。不存在、过期、已消费、自邀或账号不可用统一 404。消费时间、新本和两条成员同事务提交，失败全回滚。
- 归档只处理成员恰为两人的 `COUPLE` 本；个人本、非成员、未知资源 404；版本不一致 409 `VERSION_CONFLICT`；已归档且版本一致返回现状；首次归档递增一次版本并保留成员。归档重放仍检查成员资格，失去资格返回 404。接受和归档均不改变个人本。
- 三端点复用 `(user_id,key)` 主键和成功结果 30 天保留，并与日记写共用同一事务级 advisory lock，避免跨端点同键并发首次写入触发 23505。请求指纹使用独立域 HMAC；响应快照使用独立域派生的 AES-256-GCM 子密钥加密，AAD 绑定版本、用户、幂等键和请求摘要，不明文落库。日志只含操作、用户/本子 UUID 和是否重放。

实际命令与证据（`server/`，2026-12-12，Node 24.18.0、npm 11.16.0）：

- `npm run typecheck` 退出 0；`npm run build` 退出 0；`git diff --check` 退出 0。服务端仍无 ESLint 配置或 lint script，未记为 lint 通过。
- 一次性隔离环境：Docker Desktop 本机引擎，`postgres:16.16` 容器 `loveday-m31215394-pg` 与 `redis:7.4.12-alpine` 容器 `loveday-m31215394-redis`，仅绑定 `127.0.0.1` 的 56387/56730 端口，数据库 `loveday_m31_215394`；只使用合成账号和合成数据。先应用当前 `schema.sql`（13 张表），本切片不需要迁移。
- `docs/test/m3-1-harness.cjs` 进程内启动 Nest 并监听 `127.0.0.1` 随机端口，注册使用直接插入的合成用户、会话和个人本；后端 API、原始 PostgreSQL 与 Redis 桶共用同一隔离库。运行方式为在仓库根目录设置隔离 `POSTGRES_*`/`REDIS_*` 与合成密钥后执行 `node docs/test/m3-1-harness.cjs`，stdout 重定向到一次性日志。结果为 **97 行 PASS、0 行 FAIL**，覆盖：邀请 24 小时精确值与响应一致、等于截止时间 404、稍早于截止时间成功、不存在/自邀/已消费/注销发起人 404、邀请成功重放与到期后重放原响应、跨动作同键 409、不同接收人争同码一胜一 404、共享账号反向并发一胜一 409 且败方邀请未消费、双方活跃冲突 409 不消费、非成员/个人本归档 404、版本落后与成功归档、同键重放、已归档同版本现状、成员失效后重放 404、数据库触发器中途失败 500 后邀请未消费且无半成品与幂等行、接受与归档并发 3 轮无死锁、entries 与邀请同键并发 201/409 无 23505、情侣创建与接受同键并发、Redis 429 与 `Retry-After`、最终每人活跃本不超过一且每个情侣本恰两条成员。
- 数据库事实：33 个合成用户均有 1 个 `PERSONAL` 本，全部 `version=1`、`archived_at IS NULL`；23 条邀请中 9 条已消费；9 个情侣本（5 个活跃、4 个已归档）共 18 条成员；38 条幂等记录中 37 条为加密信封、1 条为既有日记写明文快照，`response_body ? 'inviteCode'` 为 0。`couple_invitations` 行 JSON 与 103 个合成邀请码/哈希/幂等键逐一比对，未出现原文。
- 日志检查：对 103 个合成邀请码、哈希和幂等键逐一检索运行日志，0 命中；未出现合成邮箱、`accessToken`、`refreshToken` 或 `code_hash`。`inviteCode` 仅出现在断言名称，`password` 仅出现在框架路由映射。
- 清理：`docker rm -f -v loveday-m31215394-pg loveday-m31215394-redis` 删除容器及其匿名卷；删除 `docs/test/` 下的 harness、环境文件、结果、密钥清单和日志；未触碰共享 `loveday-dev-*` 容器、共享数据库或真实数据。

独立复核通过（2026-12-12）。审核任务 `task_5441fa2dc2b2`、派发 `ctx_2576a38334c8` 使用 `opencode-go/deepseek-v4.1-flash#max`。审核代理核对了原始隔离输出（97 项通过、0 项失败）、锁顺序、事务回滚、成员权限、版本、幂等重放、日志脱敏及环境清理，未发现阻塞项。PM 使用 Orca 自带的 yaml 解析了两份机器契约，确认三个 POST 操作及对应错误表路径存在，`git diff --check` 通过。

验收边界包括等待锁期间跨过邀请码截止时间仅做静态核对，未动态验证幂等记录恰满 30 天的边界、物理清理、多实例并发或重启后的锁等待。429 通过直接填充 Redis 桶验证。共享环境与生产部署、Android 联调、情侣日记读写、附件、媒体、账户删除与导出、M1/M2 全量回归均在本轮验证范围外。

### M3-2 情侣文字日记实现与隔离验收（2026-12-12）

承接已推送 `dev@89f6307`，任务 `task_56ed34500526` / 派发 `ctx_cab845325a33`。`orca orchestration worker-show --dispatch ctx_cab845325a33 --json --full` 的 requested 与 effective 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`、effort `null`；Orca 会话记录 `options.model` 同为该值，OpenCode 会话 `ses_d97dcfcb6ffeAa7WoP2JYybZjT` 的导出（`info.model` 与 assistant 消息）为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`，环境 `OPENCODE_SESSION_ID` 与 Orca 句柄链一致。本轮只改服务端与契约说明，未暂存、提交、推送或发布。

已写/已改文件：

- `server/src/entries/entries.service.ts`：列表、详情、月历、创建、编辑、软删除、恢复和最近删除扩展到 `COUPLE` 本；个人本和 `GET /entries/offline` 仍只限本人。读权限按个人本所有者或情侣本 `notebook_members` 成员判断；编辑类操作额外要求作者。写入在事务幂等 advisory lock 之后锁定目标 `notebooks` 行，锁后复核写资格和归档状态，再读取幂等快照或执行业务更新。列表作者昵称通过一次 join 读取。
- `openapi.yaml`：仅补充 entries、deleted、offline、detail、update、delete、restore 与 calendar 的说明文字，未改路径、参数、schema、状态码或错误码。
- `docs/devpack_R0.1_rebuilt/API.md`、`ARCHITECTURE.md`、`DECISIONS.md`、`README.md` 与本节：同步个人本/情侣本读写边界、作者与 `isAuthor`、最近删除、归档只读、锁序、幂等重放和游标隔离说明。
- 未改 `schema.sql`、迁移、依赖、锁文件、Android、媒体、错误码表或 `contracts/error-codes.yaml`；一次性 harness、运行日志和模型证据仅放在既有 `docs/test/`。

行为与边界：

- 活跃情侣本双方均可写入同一天的多篇日记；双方读取同一列表、详情和月历，`authorDisplayName` 与 `isAuthor` 按请求人计算。个人本列表、详情、月历、写入和 offline 仍按本人隔离。
- 编辑、软删除、恢复要求当前用户是 `entries.author_user_id`；最近删除只返回本人作者且当前个人本/活跃情侣本可写的墓碑。归档情侣本对保留成员只读；非成员、非作者、不可写本写入、归档本写入统一 404 `NOT_FOUND`。
- 日记写入与 M3-1 归档在同一 `notebooks` 行上串行：写入先取共享事务幂等锁，再 `FOR UPDATE` 锁本并复核；归档先取其幂等锁、按 UUID 升序锁用户，再锁本。归档提交后到达的写入看到 `archived_at` 非空并返回 404，不产生半成品。编辑/删除/恢复重放前仍复核作者与写资格；归档或失去资格后不重放旧结果，原写入产生的版本递增或墓碑状态不影响同键重放。
- 列表、最近删除与月历沿用版本化 HMAC 游标，绑定用户、目标本、查询类型和过滤条件；账号切换、跨本、跨后端查询类型和重新绑定后的新本不能复用旧游标。版本 409、墓碑 410、成功后 30 天幂等、Bearer + active `sid` 和 entries 120 次/分钟/用户限流均复用既有实现。
- `GET /calendar` 对个人本只统计本人作者，对情侣本统计双方成员，同日各一篇返回计数 2（本次 harness 因双方各写多篇验证为 3）。查询不逐条读取作者或媒体。

实际命令与证据（`server/`，2026-12-12，Node 24.18.0、npm 11.16.0）：

- `npm run typecheck` 退出 0；`npm run build` 退出 0；仓库根 `git diff --check` 退出 0。服务端仍无 ESLint 配置或 lint script，未记为 lint 通过。
- 一次性隔离环境：Docker Desktop 本机引擎，`postgres:16.16` 容器 `loveday-m32-85b3a0ae-pg` 与 `redis:7.4.12-alpine` 容器 `loveday-m32-85b3a0ae-redis`，仅绑定 `127.0.0.1` 的 59653/59655 端口，数据库 `m32_85b3a0ae`；三个直接插入的合成账号（甲/乙/丙）各有一个个人本。先应用当前 `schema.sql`（13 张表），本切片不需要迁移。
- `docs/test/m3-2-harness.cjs` 进程内启动 Nest 并监听 `127.0.0.1` 随机端口；三个账号通过真实邀请/接受端点建立情侣本，后端 API、原始 PostgreSQL 与 Redis 桶共用同一隔离库。运行方式为在仓库根目录执行 `node docs/test/m3-2-harness.cjs`，stdout 重定向到一次性日志。结果为 **142 行 PASS、0 行 FAIL**，覆盖：邀请/接受建本；双方同日各写多篇与列表/详情作者、`isAuthor` 互读；日计数（同日两篇基础场景另有多篇场景）；第三人读写与日历 404；越权编辑/删除/恢复 404；个人本与 offline 本人隔离；版本冲突 409；创建/编辑/删除/恢复幂等重放与跨请求冲突；最近删除仅本人可写可恢复；墓碑过期 410；30 天幂等快照保留与逻辑过期替换；游标跨账号/跨本/跨过滤条件隔离；归档后保留成员只读、写入 404、归档重放与版本冲突；解绑后重新绑定旧新本隔离；日记写入与归档并发串行（201 或 404，无 500/死锁）；两名成员并发解绑一胜一 409；entries 桶 429 与 `Retry-After`；最终每个情侣本恰两条成员、每个账号恰一个个人本、三个情侣本均归档且版本为 2。
- 日志检查：运行日志只包含合成 UUID、操作名、状态码和断言名；未出现合成邮箱、密码、Bearer、access/refresh token、数据库/Redis 凭据或私钥标记。运行日志与简要报告位于 `docs/test/m3-2-run.log`、`docs/test/m3-2-report.md`，未提交。
- 清理：`docker rm -f -v loveday-m32-85b3a0ae-pg loveday-m32-85b3a0ae-redis` 删除本次容器及其匿名卷；清理后 `docker ps -a` 无 `loveday-m32-*` 容器；未触碰共享 `loveday-dev-*`、共享数据库、共享 Redis 或真实数据。一次性 harness、日志、模型导出与 worker-show 证据保留在 `docs/test/`，未进入 Git；本机容器与进程已结束。

独立复核通过。审核任务 `task_16b9eff605bb` 核对了权限、归档并发、幂等重放、个人本离线隔离及 142 项隔离断言（0 失败）。断言执行后仅增加两行注释，最终类型检查和构建通过。账号注销功能实施时需保证作者置空后归档内容仍可读，并在移除成员关系前完成归档。详见 [独立复核记录](../test/m3-2-independent-review.md)。

本轮未运行 Android、媒体、M1/M2 全量回归、真实部署或物理清理；未动态验证多实例、重启后的锁等待、恰好 30 天边界、429 以外的限流窗口或数据库故障中途回滚。

### M3-3 Android 情侣关系管理实现（2026-12-12）

**验收与独立复核通过。** Pixel8Test 临时用户下使用两个合成账号验证邀请生成与复制、接受、双方可见、切换、个人草稿隔离、取消及确认解绑、归档只读和离线提示。服务端 43 条响应无 4xx/5xx。联调代理记录原 APK 与原用户 9 个数据文件的哈希恢复一致，已清理临时用户和隔离资源。详见 [模拟器报告](../test/m33-device-report.md)。

独立复核任务 `task_0d37c7d40200` 核对 15 个文件及联调证据，未发现阻塞项。多页多归档、异常响应及切号迟到回包仅静态核对。后续关注冷却期的键盘提交、解绑与刷新入口，接受请求中关闭弹窗后的列表刷新，直接路由的归档标记，以及通用日记详情对情侣本操作的限制。

承接已推送 `dev@a6255bb`，任务 `task_8166d09b41c4` / 派发 `ctx_3a34cc86c45a`。`orca orchestration worker-show --dispatch ctx_3a34cc86c45a --json --full` 的 `startOptions.launch.requested` 与 `effective` 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`、effort `null`；`OPENCODE_SESSION_ID=ses_d97b348ddffeDpWe2hXvonurqY` 的 `opencode session export` 中 `info.model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`，会话标题为 `LoveDay M3-3 couple books`。本轮只改 Android `mobile/lib` 与本地交付文档，未暂存、提交、推送或发布。

已写/已改文件：

- `mobile/lib/features/notebooks/notebook_repository.dart`、`notebooks_page.dart`：新增 `/notebooks` 日记本列表。按 `GET /notebooks` 的 `nextCursor` 每页 20 项加载，分组显示个人本、活跃情侣本和已归档情侣本；支持下拉刷新、滚动/按钮加载更多、去重、`INVALID_CURSOR` 重新加载、空/错/重试；进入个人本走原 `/diary`，进入情侣本携带所选 `Notebook` 走只读时间线。
- `mobile/lib/features/couple/`：新增 `couple_models.dart`、`couple_requests.dart`、`couple_api.dart`、`couple_repository.dart`、`accept_invite_dialog.dart`、`couple_notebook_page.dart`、`couple_entry_detail_page.dart`。接入 `POST /couple/invitations`、`POST /couple/invitations/accept` 和 `POST /notebooks/{id}/archive`，复用共享 `ApiClient` 的鉴权单飞与刷新；邀请码只放页面内存，复制使用系统剪贴板；接受对话框校验 16–128 位 base64url 邀请码；情侣时间线/详情只调用既有 entries 读接口并按 `isAuthor`/`authorDisplayName` 显示作者，不提供编辑、删除、月历或草稿入口。
- `mobile/lib/features/diary/diary_models.dart`：`Notebook` 新增 `version` 与 `archivedAt`（本地合成对象默认 `version=1`）；`EntrySummary` 新增 `notebookId` 与 `isAuthor`（既有本地构造使用默认值）。未改既有个人本页面行为。
- `mobile/lib/core/network/api_exception.dart`、`api_client.dart`：补 `ACTIVE_COUPLE_NOTEBOOK_EXISTS` 客户端错误码与安全中文文案。
- `mobile/lib/app/router.dart`：新增 `/notebooks`、`/couple/:id`、`/couple/:id/entries/:entryId` 路由，并把在线笔记本/情侣路径加入登录态允许列表；个人本、日记、草稿路由保持不变。
- `mobile/lib/app/home_page.dart`：首页新增「日记本」入口，点击前走 `requireOnlineAction`，离线显示现有短提示；「个人本」仍直接进入个人时间线。
- `mobile/lib/features/account/account_page.dart`：设置页账号资料下新增「情侣关系」入口，同样先检查在线状态。
- 文档：同步本节与 `CLIENT.md`。未改 `pubspec.yaml`、锁文件、`server/`、`infra/`、`openapi.yaml`、`contracts/` 或 `schema.sql`；未新增依赖。

行为与边界：

- 邀请：生成成功后仅在当前页面内存保存 `inviteCode` 和 `expiresAt`，可复制；不写入安全存储、drift、路由参数或日志。首次请求生成一个 `Idempotency-Key`，网络、500、429、503 结果不明时复用原键重试；成功或确定性 4xx/409 后清键。429/503 按 `Retry-After` 禁用按钮。
- 接受：对话框对输入做一次边界校验；请求体只含 `inviteCode`，原键在结果不明时复用，邀请码变化则换新键。404 统一提示「邀请码无效或已过期」，409 `ACTIVE_COUPLE_NOTEBOOK_EXISTS` 提示先解绑，不透露哪一方已有活跃本；成功关闭对话框、刷新笔记本列表并实际进入新建情侣本。账号代次变化时关闭对话框并丢弃迟到结果。
- 解绑：仅活跃情侣本显示「解绑」，先二次确认，取消不发请求。确认后携带当前 `Notebook.version` 作为 query、生成/复用归档幂等键；成功用响应替换本地状态和版本，卡片转为「已归档」，历史入口保留，邀请/接受入口继续可用，可重新绑定。409 `VERSION_CONFLICT` 清键并重新加载列表；404 移除失效项并刷新；网络/500 保留原键并提供「重试解绑」；429/503 按 `Retry-After` 延后。
- 情侣只读：时间线按记录日期和 ID 分页（每页 20），作者标签在卡片和详情显示「我」、对方昵称或「对方」；归档本顶部标注「已归档，只读」。详情按 `entry.notebookId` 复核所选本，不支持编辑/删除/月历。未知本或失权统一 404 文案与返回路径。
- 在线与隔离：笔记本列表、情侣时间线和详情都不调用 `DraftStore`、离线缓存或待同步队列，不写 `lastPersonalNotebookId`；个人编辑器、个人时间线和 `GET /entries/offline` 保持原个人本绑定。离线点击首页/设置情侣入口或页面内操作沿用项目现有 Toast，个人本直接入口仍可离线使用。
- 竞态与交互：所有列表/详情请求用页面请求代次 + `diarySessionEpochProvider` 校验迟到响应；退出/切号清空列表、邀请码、归档错误和进行中状态。打开本、提交邀请码、解绑和加载更多都有进行中保护；错误页、404 详情和归档入口均提供返回列表/详情路径。

实际命令与证据（`mobile/`，2026-12-12，Flutter 3.50.1 / Dart 3.14.0）：

- 定向格式检查：`dart format --output=none --set-exit-if-changed` 覆盖本轮 15 个 Dart 文件，输出 `Formatted 15 files (0 changed)`，退出 0。
- `flutter analyze --no-pub` 输出 `Analyzing mobile...`、`No issues found! (ran in 1.8s)`，退出 0。
- 仓库根 `git diff --check` 退出 0。
- 本轮未改服务端，因此未重跑 M3-1/M3-2 的隔离 harness；客户端只按既有 `openapi.yaml` 和 `API.md` 调用。

下个任务（构建与双账号联调）建议操作：

1. 用隔离后端与两个合成账号 A、B。A 从首页「日记本」点「生成邀请码」，复制后确认页面只显示一次且未进入本地草稿/日志。
2. B 从设置「情侣关系」或首页「日记本」点「接受邀请」，粘贴邀请码；应进入新情侣本只读时间线。A 回到首页「日记本」下拉刷新，应看到活跃情侣本。
3. A、B 各自在个人本写入唯一正文；分别打开情侣本时间线和详情，确认作者标签、日期、正文正确，且没有编辑/删除/写日记入口；个人本仍可编辑，草稿仍绑定个人本。
4. A 点「解绑」，先取消，确认不产生归档；再次点「解绑」并确认，卡片应变为「已归档」，仍可进入只读历史；B 仍可读。随后可用新邀请重新绑定。
5. 断开 API 映射后点首页「日记本」，应显示现有网络短提示且不进入页面；个人本离线查看/编辑仍可用。情侣时间线/详情不应出现本地缓存内容。
6. 用重复绑定/解绑或预置数据制造多页、多归档，滚动或点「加载更多」验证分页、空/错/重试、`INVALID_CURSOR` 重新加载。
7. 在列表/接受请求/解绑进行中退出登录或切号，确认旧账号数据、邀请码、错误和迟到响应不会进入新账号页面；重复点击生成、接受、解绑、打开本不应产生重复页面或重复业务请求。

### M3-4 Android 情侣文字日记实现（2026-12-12）

承接已推送 `dev@08528b6`，任务 `task_479a61dbfa1e` / 派发 `ctx_7cee113d1283`。`orca orchestration worker-show --dispatch ctx_7cee113d1283 --json --full` 的 `startOptions.launch.requested` 与 `effective` 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`、effort `null`；`OPENCODE_SESSION_ID=ses_d973faf45ffebLeKPsZeS3A4hz` 的 `opencode session export` 中 `info.model` 为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`，会话标题为 `M3-4 情侣文字日记实现`。本轮只改 Android `mobile/lib` 与本地交付文档，未改服务端、`openapi.yaml`、错误码、`schema.sql`、迁移、依赖或锁文件，未暂存、提交、推送或发布。

已写/已改文件：

- `mobile/lib/features/couple/couple_notebook_page.dart`：活跃情侣本时间线改用共享在线列表，显示作者与「写日记」入口；归档本隐藏写入与最近删除入口，保留月历和只读时间线；页面按 `GET /notebooks` 重新解析本子类型和归档状态，不依赖路由 `extra`。
- `mobile/lib/features/couple/couple_entry_detail_page.dart`：详情显示记录日期、作者、标题和正文；活跃本作者可编辑和删除，归档本不显示写操作。删除二次确认可取消，成功或 404 后刷新相关页面并返回；409、429/503、500 与网络结果不明分别保留版本/幂等键或提示重新加载。
- `mobile/lib/features/couple/couple_entry_editor_page.dart`：新增活跃情侣本在线编辑器，复用 `DraftOwnershipCard`、`DraftEditorFields`、日期选择与 `RetryActionButton`，支持空标题、非空正文和补写日期；使用服务端版本与同请求幂等键，409 保留输入并提供重新加载/保留修改，404 停止向该本写入并保留当页文字；不访问 `DraftStore`、离线缓存或待同步队列。
- `mobile/lib/features/couple/couple_calendar_page.dart`：新增情侣本月历，按服务端计数切月，选日以同一 `notebookId` 和当天 `from`/`to` 分页；月历保持只读，不提供写入入口。
- `mobile/lib/features/diary/deleted_entries_page.dart`：支持按情侣本读取最近删除，校验活跃 `COUPLE` 本；只显示服务端返回的本人可恢复项与剩余天数，归档、非成员和未知本不进入恢复页。
- `mobile/lib/features/diary/diary_entry_list.dart`：增加 `onlineOnly` 与 `showAuthor` 模式；在线模式不读本地缓存、不写草稿、不回退本地内容，离线时沿用现有短 Toast；情侣卡片显示「我」、对方昵称或「对方」。
- `mobile/lib/features/diary/diary_detail_page.dart`、`diary_editor_page.dart`：个人详情在读取后复核当前 ACTIVE PERSONAL 本，拒绝通过通用 `/diary/:id` 打开情侣本或其他本日记；个人编辑入口原有本子校验保留，草稿恢复再按已保存的个人本校验归属。
- `mobile/lib/features/notebooks/notebook_repository.dart`：增加按 ID 分页查找本子，供情侣页面从服务端解析状态。
- `mobile/lib/features/drafts/draft_presentation.dart`：归属卡片增加可选归属文案，个人本默认值不变。
- `mobile/lib/app/router.dart`、`mobile/lib/features/notebooks/notebooks_page.dart`：新增 `/couple/:id/calendar`、`/couple/:id/deleted`、`/couple/:id/new`、`/couple/:id/entries/:entryId/edit`，移除进入情侣本时的 `extra` 依赖。
- `mobile/lib/features/diary/diary_format.dart`、`diary_models.dart`：抽取作者展示文案，最近删除摘要保留 `notebookId`/`isAuthor`。
- 文档：同步 `CLIENT.md` 的情侣本页面规则与本记录、`README.md` 的 M3 状态；未新增平行文档。

行为与边界：

- 时间线、详情、月历、最近删除和编辑器均以同一所选 `notebookId` 查询；每个页面重新从服务端校验本子类型、归档状态和可访问性，直达、过期路由和通用个人入口不能越本或越权。
- 活跃情侣本双方均可新建同一天的多篇文字日记；编辑、软删除和恢复仅作者本人。归档本保留时间线、详情和月历只读，写入、删除和恢复由界面与服务端共同拒绝。
- 删除提示「30 天内可恢复」；最近删除使用服务端 `purgeAfter` 显示剩余天数，只列本人可恢复项。创建、编辑、删除和恢复成功后通过页内修订信号刷新时间线、月历、详情和最近删除。
- 页面和编辑器在登录态或账号变化时清空数据、编辑内容和进行中状态，并按代次丢弃迟到响应；编辑器保存失败保留当前输入，不写入个人缓存、草稿或同步队列。
- 404 停止向该本写入并保留文字；409 `VERSION_CONFLICT` 保留输入并提供重新加载/保留修改，不静默覆盖；409 `IDEMPOTENCY_CONFLICT`、410 `PURGE_EXPIRED`、429/503 与网络结果不明分别提示；429/503 按 `Retry-After` 延迟重试。
- 在线模式离线触发联网操作沿用「网络不可用，请联网后重试」短 Toast；断网期间编辑器输入保留在当页。

实际命令与证据（`mobile/`，2026-12-12，Flutter 3.50.1 / Dart 3.14.0）：

- 定向格式检查：`dart format --output=none --set-exit-if-changed` 覆盖 `mobile/lib/features/couple`、`diary_entry_list.dart`、`diary_detail_page.dart`、`diary_editor_page.dart`、`deleted_entries_page.dart`、`diary_format.dart`、`diary_models.dart`、`draft_presentation.dart`、`notebook_repository.dart`、`notebooks_page.dart` 与 `app/router.dart`，最终 `Formatted 19 files (0 changed)`。
- `flutter analyze --no-pub` 输出 `Analyzing mobile...`、`No issues found!`，退出 0。
- 仓库根 `git diff --check` 退出 0。未运行构建、单元/集成测试、模拟器、USB 真机、服务端联调或全量回归；未执行 `git add`、`git commit`、`git push`。
- 本轮未改服务端，未重跑 M3-1/M3-2 隔离 harness；客户端只调用既有 `openapi.yaml` 与 `API.md` 定义的接口。

联调任务 `task_ca01ca316398` 使用 Pixel8Test 临时用户、隔离服务端与合成双账号。debug 构建和最小联调通过，覆盖同日两篇及作者、月历计数 2、选日与详情返回、对方只读、本人编辑、取消及确认删除、恢复、个人草稿隔离。编辑期间对方归档后保存返回 404，页面保留输入，数据库正文未变。重新进入归档本只读。模拟器 SystemUI 曾短暂无响应，恢复后完成验收。原 APK 和 9 个数据文件哈希核对一致，已清理临时资源。详见[联调报告](../test/m34-device-report.md)。

独立审核任务 `task_6fab02f64a99` 通过，覆盖 12 个修改文件和 2 个新增文件。后续关注直接打开草稿时的个人本归属检查，以及恢复日记遇到幂等冲突时误提示重新获取验证码。多页数据、切号迟到响应、409/410/429/503、网络结果不明重试、真机、release 和全量回归仍缺少本轮动态证据。

### M3-5 情侣本收口

2026-12-12，Run `run_8f8bfcd2f52e`。7 个小提交分别通过定向静态检查与独立复核，合计修改 5 个 Dart 文件。已推送 `24beab5..1033510`，用 `git ls-remote` 确认远端 dev 与本地 HEAD 一致。服务端、契约和依赖未变。

| 提交 | 修改 | 独立复核任务 |
|---|---|---|
| `8105be0` | 恢复日记的幂等冲突提示 | `task_2cbea0ad2566` |
| `0c57f40` | 直开草稿时核对已知个人本 ID | `task_4da513a0db5d` |
| `431cee7` | 接受邀请提交期间防误关 | `task_fd3117f81dbd` |
| `f73bace` | 接受邀请的键盘提交遵守等待时间 | `task_b51db363d83a` |
| `c381862` | 解绑卡片和重试按钮统一检查等待时间 | `task_593b359c12f8` |
| `a643473` | 日记本列表下拉和分页遵守等待时间 | `task_7cc259cfd552` |
| `1033510` | 情侣日记列表等待结束后补刷新变更 | `task_26a37307b63f` |

第七步首轮复核 `task_7481d1a2d35a` 发现等待期间的变更通知会丢失。返修 `task_c7cb0049d6c0` 合并通知并在到期后刷新，复核通过后才提交。

模拟器联调 `task_39ffb600f21e`（`ctx_fd573b25e19a`）使用 Pixel8Test 临时用户、一次 x64 debug 构建、隔离 PostgreSQL 16 与 Redis 7。两个合成账号通过 UI 和 API 配合验证接受邀请、共同记录、取消和确认解绑、归档只读及重新绑定。旧本保留 2 条，新本最终 3 条，两端查询结果一致。

首次 45 秒窗口内未完成写入，改用临时回环代理单次注入 429，`Retry-After` 为 120 秒。两次下拉未新增列表请求。等待期间写入真实返回 201，到期约 122 毫秒后列表请求真实返回 200，再观察 10 秒未重复刷新。已恢复原 APK、原有转发及用户 0，9 个数据文件哈希一致，已清理临时资源。详见[模拟器联调报告](../test/m35-device-report.md)。

收口独立复核 `task_0a322b668711`（`ctx_bff5c6588eb1`）通过，无阻塞项。本轮未动态验证 503、连续 429、分页、邀请及解绑重试、真机和 release。解绑遇到 404 或版本冲突时，若日记本列表仍在等待，可能需要到期后手动刷新。

### M4-1 媒体契约与数据基础

从 `dev@1033510` 开始，Run `run_219d9f8b5b69`。先同步已确认的媒体约束，再核对文字更新兼容性、数据持久化和增量迁移。按小步定向验证与独立复核。验收需覆盖纯文字新建和更新、旧版与个人离线同步保留已有附件、契约一致性以及隔离库迁移与回滚。实际上传、媒体处理和设备联调在后续阶段进行。

到期边界在本阶段验证契约与 SQL 时间表达。后续实现需验证预留满 24 小时、从未绑定媒体首次就绪满 7 天时停止对应的确认或绑定并立即退出日常配额。对照已受理仍在处理、已绑定、整篇墓碑及附件回收站四种情况，避免误释放。

| 提交 | 内容 | 独立复核任务 |
|---|---|---|
| `7c6ac37` | 媒体格式和大小 | `task_c7f38e3dffe2` |
| `f047d5c` | 文字编辑兼容保护 | `task_a447e3a50388` |
| `cc51356` | 上传人两类独立配额 | `task_c3c5bfa4ca77` |
| `81f9384` | 补齐截止即释放规则后复审通过 | `task_ab26bbbad956` |
| `a86e74b` | 首次就绪和绑定时间 | `task_75eba45f9184` |
| `940700d` | 回收站条目与索引 | `task_512a12d0730d` |

2026-12-13，`task_6288466fd95f`（`ctx_94a2785ac759`）在 `940700d` 完成[隔离验证](../test/m41-report.md)。服务端类型检查和构建退出 0。一次性 PostgreSQL 16 和 Redis 7 环境中最终 103 项通过、0 项失败。两次备份均恢复到临时库核对。新增迁移执行、回滚两步、再次执行均成功，旧媒体首次时间保持为空，日记与附件顺序保留。回滚会丢失新增时间和回收站记录，再次执行迁移不会还原这些数据。

个人本纯文字新建返回 201。预置两个附件关联后，按旧版和个人离线同步共用的请求格式更新、同键重放及显式传 false 均保留数据库中的附件顺序。显式传 true 返回 409 MEDIA_NOT_READY，复用 false 的键改传 true 返回 409 IDEMPOTENCY_CONFLICT，均未误写。现阶段详情仍返回空媒体数组。合成时间覆盖 24、168、720 小时截止前后各 1 微秒和恰好截止。未执行实际上传、配额释放、清理、情侣本或设备用例。临时容器、卷、备份及脚本已清理，报告与日志仅存本地。

最终独立复核 `task_7ba8a034aa8d`（`ctx_d9994e7aa144`）核对了 `1033510..940700d` 六次提交、隔离报告与日志，结论通过，无阻塞。复核未重跑构建或测试。六次提交已推送至 `origin/dev`，经 `git ls-remote` 核实远端与本地均为 `940700d`，工作区干净。

### M4-1 媒体首次就绪与绑定时间迁移（分步静态记录，2026-12-13）

基线 `dev@81f9384`。任务 `task_936768caecaf`，派发 `ctx_bcb1a51e3f87`。`orca orchestration worker-show --dispatch ctx_bcb1a51e3f87 --json --full` 的 `startOptions.launch.requested` 与 `effective` 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`、effort `null`；OpenCode `session_v2` 中 `OPENCODE_SESSION_ID=ses_d948ffcf0ffeFLCWXsXGIFg2Nx` 的 `model` 为 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`。

新增 `server/migrations/1797099022513_media-first-ready-bound.sql`，按 `-- Up Migration` / `-- Down Migration` 分段，只给 `media` 增加可空 `first_ready_at`、`first_bound_at` 和 `media_first_times_check`。两列只在首次进入 READY、首次被 `entry_media` 绑定时写入，之后不重置；RESERVED 24 小时仍用既有 `created_at`，不新增截止字段。未改 `schema.sql`、历史迁移、接口、错误码或依赖；未回填、未改写旧行。旧行两列保持 NULL，历史时间未知，清理不得据此误判到期或提前释放配额。

静态核对：文件名符合 13 位时间戳加名称，时间戳 `1797099022513` 晚于现有最新 `1796633600000`；`Up`/`Down` 标记各一处且顺序正确；Up 只含两列可空 `timestamptz` 与 `media_first_times_check`（两个非空时间不早于 `created_at`，两者都非空时 `first_ready_at <= first_bound_at`，允许旧行在 `first_ready_at` 未知时写入 `first_bound_at`），无 `NOT NULL`、默认值或行级回填；Down 只删除该约束与两列；Up/Down 均无 `UPDATE`/`DELETE`/`INSERT`/`TRUNCATE`；文件无 BOM。`git status --short` 仅显示新增迁移，`schema.sql` 和历史迁移未改；`git diff --no-index --check` 未发现空白错误，仅有 Git 的 LF→CRLF 转换提示。另用 node-pg-migrate 9.0.1 自带的 SQL 迁移解析器加载本文件，确认 Up/Down 均存在且两段内容未互相混入；未连接数据库。

执行前停止服务端和 worker 写入，停写窗口从备份前持续到 `up` 成功并核对列与约束；回滚同样先停写并备份，`down` 会丢失已记录的两个首次时间，不影响其他数据。本步静态核对后已在 PostgreSQL 16 隔离库完成迁移、回滚和再次执行。共享开发库与生产未应用。运行时写入、旧行处理、清理和配额逻辑尚未实现或验证。

### M4-1 附件回收站数据基础迁移（分步静态记录，2026-12-13）

基线 `dev@a86e74b`。任务 `task_62718acae46f`，派发 `ctx_b10ca547dd68`。`orca orchestration worker-show --dispatch ctx_b10ca547dd68 --json --full` 的 `startOptions.launch.requested` 与 `effective` 均为 agent `opencode`、model `opencode-go/deepseek-v4.1-flash#max`、effort `null`；OpenCode `opencode.db` 的 `session_v2` 中 `OPENCODE_SESSION_ID=ses_d947ce183ffehazmyRQlbmARa3` 的 `model` 为 `{"id":"deepseek-v4.1-flash","providerID":"opencode-go","variant":"max"}`。

新增 `server/migrations/1797100317380_media-recycle-bin.sql`，按 `-- Up Migration` / `-- Down Migration` 分段，新增 `media_recycle_bin`：`id` 为应用生成 UUID v4 主键；`notebook_id`、`media_id`、`original_entry_id`、`removed_at` 必填；`media_id` 唯一，保证每个媒体至多一条当前回收站记录。`(notebook_id, media_id)` 组合外键指向 `media(notebook_id,id)`，保证媒体同本并限制删除仍被引用的媒体；`original_entry_id` 不设外键，原日记物理清理后来源 UUID 仍保留，也不阻止清理。上传人、原始字节数、类型、MIME、显示名、尺寸和缩略图状态从 `media` 读取，不复制；不保存签名 URL 或 `expires_at`，到期按 `removed_at + interval '720 hours'` 推算。列表倒序和到期扫描使用 `(removed_at DESC, id DESC)` 索引，按上传人过滤通过 `media` 联结；原日记同本与最后引用由未来写入事务校验。未改 `schema.sql`、历史迁移、运行代码、接口、错误码、依赖或契约；未实现列表、恢复、回收站配额、永久删除或到期清理。

契约核对：`RecycleBinItem` 的 `id`、`notebookId`、`originalEntryId`、`removedAt` 来自本表；`kind`、`mimeType`、`sizeBytes`、`displayName`、`width`、`height`、`durationMs`、`thumbStatus` 由 `media` 联结读取；`expiresAt` 由 `removedAt` 加 30×24 小时推算；`thumbnailUrl` 仍在读取时签发，不入库。回收站容量按 `media.size_bytes` 汇总上传人的未到期条目，不复制字节数。

静态核对：文件名符合 13 位时间戳加名称，时间戳 `1797100317380` 晚于现有最新 `1797099022513`；`Up`/`Down` 标记各一处且顺序正确；Up 只建一张表和必要索引，无 DML 或数据回填；Down 只删表；文件无 BOM。`git status --short` 仅显示新增迁移；`docs/` 为本地忽略目录，两份文档改动不进入版本控制；`schema.sql`、历史迁移、运行代码与契约未改；`git diff --no-index --check` 仅输出 Git 的 LF→CRLF 转换提示，未发现空白错误。另用 node-pg-migrate 9.0.1 自带的 SQL 迁移解析器加载本文件，确认 Up/Down 均存在且两段内容未互相混入；未连接数据库，未暂存、提交或推送。

执行前停止服务端和 worker 写入，停写窗口从备份前持续到 `up` 成功并核对表、唯一约束、外键和索引；回滚同样先停写并备份，`down` 会删除整表和全部当前回收站条目，已移入的附件不再有回收站记录，`media` 行和对象不因本迁移直接修改，但此后不能按原条目恢复。本步静态核对后已在 PostgreSQL 16 隔离库完成迁移、回滚和再次执行。共享开发库与生产未应用。列表、恢复、配额计算、永久删除和到期清理尚未实现或验证。

### M4-2 上传预留与私有直传

基线 `dev@940700d`，Run `run_caf1745db6ce`。前八步及第九步接口隔离验证使用 Codex 终端 `gpt-6.3-astra`，推理强度 `high`。按用户最新指令，从第九步独立复核开始，后续实施和复核各使用新的 OpenCode 聊天会话，选择 `opencode-go/deepseek-v4.1-flash#max`。续签、限流、幂等保留和独立上传签名身份见[决策](DECISIONS.md)。

| 提交 | 范围与验证 | 实施 / 复核 |
|---|---|---|
| `2481482` | 初始化 DTO、声明格式与大小。定向类型检查、71 个边界用例和复核通过 | `task_b26d6f507e43` / `task_d94855dd4a04` |
| `6f2e3b8` | 续签和限流契约。YAML 解析、11 个错误码映射及复核通过 | `task_6623ff4ab2e1` / `task_250504fcc653` |
| `2ca9352` | 上传账号独立限流。定向类型检查及模拟 Redis 调用、账号隔离和错误映射核对通过 | `task_8715755777a6` / `task_26e2ac3176a1` |
| `3f9d93a` | 独立凭据签发隔离区 PUT 链接。定向类型检查与 132 项离线断言通过，包含 7 组独立签名重算 | `task_adb948fb7b84` / `task_5e4008e46363` |
| `fd9a30c` | 按上传人跨本核算日常配额。定向类型检查、生成 SQL 与模拟等额放行、超额拒绝核对通过 | `task_b27cbd3f09de` / `task_16fb896433a8` |
| `ab4eae8` | 写权限与新建预留。初版 7 个模拟场景通过。初审发现跨模块访问用户表，移至公共账号锁后定向类型检查、3 个授权场景及复审通过 | `task_9841e6c2dd1a` / `task_6e377934d9c2`，返修 `task_c737768ab0f1` / `task_80e1212760e9` |
| `dd0ee62` | 上传幂等与续签。定向类型检查、19 组内存分支及 SQL 编译检查通过。复核确认锁序、写权限复查与按原截止时间续签，原始脚本显示不全，未逐条复验断言 | `task_03560a72240d` / `task_4b7d1de8507d` |
| `2133a4b` | 接入 `POST /api/v1/media`。服务端类型检查、构建、17 个内存场景及独立复核通过，覆盖会话、每次请求限流、签名异常传播、11 个错误码与日志脱敏。真实事务回滚另做隔离验证 | `task_0e7b9fbde114` / `task_4025a2dc8e43` |

**接口隔离验证通过。** `task_ee7e3ea6e12b` 在独占 PostgreSQL 16 和 Redis 7 上使用本次构建发起真实 HTTP 请求，`task_a36b81f7b641` 独立复核通过。首轮日志关键词检查命中启动时注册的固定路径 `/auth/password/reset`。将敏感原值扫描与路径关键词检查分开后，复跑 90 个请求，64 项断言通过、0 失败。两次并发验证均观察到两个事务等待锁。同键并发仅一份预留，跨本竞争最后 1024 字节分别返回 201 和 413。缺少任一上传凭据时返回 503，独立连接确认媒体和幂等记录均为零。同账号第 61 次请求返回 429，另一账号仍可预留。

截止与状态变化由隔离库合成行构造。两轮容器、卷、监听和临时脚本均已清理，保留[接口报告](../test/m42-api-report.md)与[脱敏断言记录](../test/m42-api-run.log)。未保留原始应用日志，无法独立重放日志扫描。本批只生成签名，未向存储发起 PUT。

**私有桶直传验证。** `task_9c8540513c8e` 使用同一构建的 `signMediaUpload` 与一次性 SeaweedFS 4.56 私有桶，25 项场景断言和 3 项清理检查通过。上传身份签发的 PUT 返回 200，只读身份回读 110 字节且摘要一致。匿名读写、只读身份写入、上传身份读取和列桶、修改已签名的类型均返回 403。3 秒链接到期前 PUT 成功，等待 4.5 秒后返回 403。另观察到签名有效但摘要错误时返回 400。

存储验证独立调用签名适配器。未将接口响应直接用于本次 PUT，未验证 complete、后台处理、生产 S3 或设备端。临时容器、卷、身份配置与脚本已清理，共享和生产权限未变。详见[存储报告](../test/m42-s3-report.md)和[脱敏检查记录](../test/m42-s3-run.log)。

**最终独立复核通过。** `task_28588a934163`（`ctx_ab335b1a644d`）只读核对 `940700d..2133a4b` 八个提交、两批验证证据和清理状态，无推送阻塞。接口复核、存储验证与最终复核均已核实为 OpenCode Go 的 `deepseek-v4.1-flash` 聊天会话，变体为 `max`。未覆盖真实大文件并发、生产 HTTPS、CORS 或完整媒体生命周期。

首次派发 `ctx_fe04fa9fa124` 进入后台聊天，未实施即结束。改用 `agent launch --surface terminal --agent codex --model gpt-6.3-astra --effort high` 创建 CLI 终端，再通过 `worker-start --terminal` 关联原任务。复用终端时 Orca 不接受再次传 model 和 effort，核对依据为启动回执、派发终端身份与实际 Codex CLI 进程参数。首步终端 `term_859b3258-7560-4874-b911-2a71669919c2`，已核对进程 38244 的模型与推理强度。

### M4-3 上传确认与管理

基线 `dev@2133a4b`，Run `run_43278d27faad`。用户要求分步最小验证，实施与独立审核使用不同的 OpenCode Go 聊天会话，模型为 `opencode-go/deepseek-v4.1-flash#max`。审核通过再分批本地提交。

阶段末必须在 Orca Android 模拟器中发起真实请求，串联初始化、私有桶 PUT、确认、状态查询、取消与清理，核对版本、任务、对象与配额。使用隔离后端和合成数据，保留模拟器原有应用与数据。正式 Android 媒体界面留待 M4-6。此处为验收计划，尚未执行。

**第一步契约初审未通过。** `task_5f851fcbc8a9`（`ctx_2847271d4197`）核对 YAML、253 个引用、26 个错误码及 35 个端点映射。独立审核 `task_e7b4957a5406`（`ctx_3b9bbf69df8d`）指出确认接口仍声明配额不足，以及新键携带当前版本重复取消时响应未定义。两个会话均为 OpenCode Go DeepSeek V4.1 Flash max。该版未提交，未执行接口联调。

**存储能力预检。** `task_9e9246b383c0`（`ctx_a8135547e472`）在一次性 SeaweedFS 4.56 上完成 34 项检查。只读身份使用 `x-amz-checksum-mode: ENABLED` 发起 HEAD，核对 137 字节合成对象的大小、类型和 SHA-256。不带该头时未返回摘要，ETag 不可替代。对象缺失返回 404，无读取权限返回 403。临时桶的 `Write` 同时允许上传和删除。通过精确指定主体的桶策略，仅授予独立清理身份 `s3:DeleteObject`，删除返回 204，读写对象、列桶和删桶均返回 403。仅验证一次性私有桶，未调整共享或生产权限。诊断时临时拉取的 Alpine 3.20 镜像已移除。见[预检报告](../test/m43-storage-preflight.md)和[脱敏记录](../test/m43-storage-run.log)。

存储预检独立审核 `task_020bc78269ce`（`ctx_318d3955cf1a`）通过。证据限于临时身份和单桶，未验证跨桶限制、重启持久化、既有应用身份或生产 S3。上传身份的 `Write` 包含删除权，后续隔离验证需区别上传与清理权限。两份接口契约待确认期间，只推进与接口错误码无关的只读 HEAD 适配器。

**只读对象元数据适配器已提交。** `17319fe` 由 `task_92922c2e3aed` 实施，`task_510cf916f888` 独立审核通过。定向类型检查和 64 项内存模拟通过，覆盖只读签名、校验和、超时、缺头、403 与 404 分流，以及原 PUT 签名兼容性。适配器将 404 视为对象未到，无法根据该状态区分缺失桶或错误路径。尚未接入确认接口或使用新适配器实测存储。

**媒体操作限流方法已提交。** `5a654fb` 由 `task_85eef0b6afcf` 实施，`task_4f87c38d8420` 独立审核通过。查询、确认、取消三类请求分别按账号在 60 秒内限制 120、60、60 次，与初始化独立。类型检查、构建及 54 项内存模拟通过。尚未接入三条路由或在真实 Redis 上验证。

**契约返修和隔离权限验收范围已确认。** 确认上传不重复核额，实际超上限优先判 413，其余声明不符判 409。取消覆盖同键重放、换键旧版本冲突和换键当前版本重复取消的状态冲突，核对任务无重复。查询覆盖上传人查看删除进度、其他人不可见和清理完成后 404。隔离桶分别验证上传身份只能 PUT、清理身份只能删除。此前预检使用的上传身份有额外删除权限，不能作为仅上传验证通过的依据。

**契约返修通过并已提交。** `d16390c` 由 `task_f7ca6bdcd1fc` 返修，`task_c8cf9211b482` 独立审核通过，第一步两项阻塞已关闭。定向断言与差异检查通过，复审核对了 30 个路径、35 个操作、37 个 schema、26 个错误码、35 条端点映射和 253 个可解析引用。读取沿用可读权限，确认和取消须复核上传人和可写权限，归档后失去写权限不影响符合条件的读取。该结论限于契约，尚未验证三个端点的运行行为。

**查询权限已提交。** `8069f20` 由 `task_db48915b4bed` 实施，`task_02a56a62969f` 独立审核通过。日记本和日记模块公开读取条件，媒体模块组合查询，排除回收站和只有墓碑引用的媒体。定向类型检查、构建和 12 项 SQL 编译断言通过。模块边界按源文件检查，真实 PostgreSQL 查询、删除状态过滤和 HTTP 路由留待后续验证。

**私有桶最小权限验证通过。** `task_7454d922f062` 在一次性 SeaweedFS 4.56 私有桶使用签名上传和只读 HEAD 适配器，`task_e0d47561f7b3` 独立复核通过。首轮预留仅剩 600 秒，脚本误期望签名有效期为 900 秒。改用 20 分钟预留后复跑 39 项全部通过，耗时 12.764 秒，首轮日志已被覆盖。上传身份 PUT 成功且删除被拒，清理身份删除成功且写入被拒。只读身份核对了大小、类型、SHA-256，删除后对象不存在。已清理临时容器、卷、端口和脚本，复核后按来源及哈希清理另外三个临时源码文件。见[报告](../test/m43-policy-report.md)与[复跑日志](../test/m43-policy-run.log)。范围限于单桶，未覆盖跨桶、重启、生产 S3 或接口与后台任务联调。

**隔离区删除适配器已提交。** `8e9d733` 由 `task_ed46e0a4c6dd` 实施，`task_326419758307` 独立代码审核通过。类型检查与 188 项内存断言通过，覆盖独立清理凭据、签名请求、拒绝重定向、超时和失败处理。仅在示例配置中添加两个占位符。此前 39 项隔离桶验证没有调用该适配器，重复删除与未上传对象的真实响应另验。

**上传对象比对已提交。** `12674c0` 由 `task_46a15b2f842b` 实施，`task_4629c3f0eb0a` 独立复核通过。类型检查及 40 项内存断言通过。复用初始化的分类型上限，实际超限优先返回 413。对象未到或未超限但大小、规范 MIME、SHA-256 任一不符返回 409。该函数不再核额，尚未接入确认接口。

**媒体详情查询已提交。** `f02ed95` 接入 `GET /api/v1/media/:id`。初版 `task_194ee7375ec5` 通过 9 项内存断言及 `task_49e478d095d7` 初审。补充审核 `task_26d8ec8c1d98` 发现映射重复检查数据库和入口已有的约束。`task_9888a365665e` 移除重复校验，保留 16 个公开字段和失败码过滤。最终类型检查、25 项内存断言及 `task_88229fd3d7aa` 六文件独立复审通过。尚未通过真实 HTTP、数据库和 Redis 验证删除进度、归档、墓碑及限流，缩略图签名留待 M4-4。

**媒体任务入队已提交。** `c93b1ee` 由 `task_631c7454a4cd` 实施，`task_758da69ec89c` 独立审核通过。类型检查和修正脚本解析后的 40 项编译 SQL、参数绑定及错误传播断言通过。复用现有活动任务唯一索引，验证任务以数据库语句时间入队，删除任务必须传最早执行时间。真实 PostgreSQL 的部分索引匹配、重复入队和回滚尚待验证。

本次入队实施会话曾在工具输出中显示会话启动令牌。该会话已退出并释放终端，提交文件逐行核对未发现凭据，未确认令牌是否失效。后续模型核对限定于派发和会话模型字段，禁止枚举环境变量或转发含敏感值的工具记录。

**删除适配器隔离验证通过。** `task_f82a772524a1` 在一次性 SeaweedFS 4.56 私有桶中直接调用 `8e9d733` 的适配器，`task_35f9e1279028` 独立复核通过。修正测试脚本语法和请求方法记录后，复跑 44 项全部通过，耗时 13.671 秒。删除已有对象、重复删除和删除从未上传的对象均返回 204。只读身份尝试删除返回 403，适配器报 503，原对象仍在。五个源文件与基线一致。见[验证报告](../test/m43-delete-report.md)和[脱敏记录](../test/m43-delete-run.log)。本轮未验证后台任务、数据库和 HTTP 接口联动。

**媒体冲突提示已提交。** `1c84405` 由 `task_7f116589b8a3` 实施，`task_4abffa6b7503` 独立审核通过。新增 409 `MEDIA_IN_USE` 的安全提示，覆盖最近删除中的引用。`MEDIA_STATE_CONFLICT` 提示刷新状态，避免一律要求重新初始化上传。实施方完成类型检查和定向错误响应脱敏断言，未保留可复跑脚本，实际接口响应留待联调。

**删除任务领取和失败处理已提交。** `a4fad30` 由 `task_5024b606cee6` 实施，`task_dfad626d7a2d` 独立审核通过。仅领取已到期的 DELETE_MEDIA，租约 120 秒，最多执行 5 次，重试分别等待 30、120、600、1800 秒。租约过期计入尝试次数。类型检查与修正测试脚本后的 7 项 SQL 编译和内存断言通过。尚未在 PostgreSQL 实测并发、租约恢复或告警。

**版本参数已提交。** `21f8b49` 由 `task_494c2e692a76` 实施，`task_8dda2737b63c` 独立审核通过。定向类型检查和 26 项内存断言通过。确认和取消共用单个十进制安全正整数，拒绝重复参数、未知字段和非法输入。联调时需核对传入 2147483648 等超过 PostgreSQL int4 的安全整数时返回版本冲突，避免数据库转换异常。

**媒体写入幂等事务已提交（2f5dc9b）。** 实施 task_ae48c20cee9d，初审 task_c1bc42e2c6ca，补核 task_ba7425b8dc37 发现 JS Date 回绑最多提前 999 微秒判定到期。修正 task_56f529ef8282 经 task_a5f9d7c8f23a 独立复审通过。锁后直接在数据库中比较 expires_at 与 clock_timestamp()，保留 MediaTable 原始字段供 verifyMediaObject 使用。定向 noEmit、8 个内存场景、SQL 编译、类型兼容与快照字段断言通过。真实数据库锁等待、微秒边界和路由仍待验证。

**删除任务执行器已提交（cec4cae）。** task_c0a59badb24d 实施，task_ca876e14aef1 独立代码审核通过。删除前和写回前分别复核租约、任务、媒体状态、引用和回收站，事务外删除隔离对象，成功后原子写回。实施方报告类型检查和 40 项模拟通过，未留可复跑日志。尚未验证实际 PostgreSQL 与 S3 联动。

**独立删除进程已提交（b49d218）。** task_41f34572ba92 实施，task_c47d8ff68693 独立代码审核通过。构建后可用 npm run worker:media-delete 串行领取到期任务，恢复过期租约，记录终态告警，停机释放连接池。实施方报告定向 noEmit 与 14 项内存模拟通过，未留可复跑日志。真实启动、任务执行、告警和停机仍待隔离验证。

**上传确认接口已提交（3b7f338）。** task_2b9548735906 实施，task_707536322e71 独立代码审核通过。两次短事务之间使用只读 HEAD，受理时原子写入 PROCESSING、版本、校验任务和 202 快照，不重复核额。实施方报告类型检查、构建与 13 项内存和 SQL 编译断言通过，未保留可复跑日志。真实并发、预留截止、对象存储及 HTTP 限流待隔离验证。

**取消清理宽限期说明已提交（c4ac591）。** task_a80a61ea0fc7 同步契约，task_0c9a4d058f87 独立审核通过。取消成功即释放配额，清理须等最晚可能的链接失效时刻再加 15 分钟，删除前复核引用。超长 PUT 遗留的孤立对象后续巡检。两份 YAML 仅说明与注释变化，独立解析核对 30 个路径、35 个操作、37 个 schema、253 个引用和 26 个错误码均未变。实际任务调度仍待隔离联调。

**取消上传事务已提交（5d87d51）。** task_c093a2d2e054 实施，task_1808db1073fe 独立代码审核通过。单事务复核写权限、版本和含墓碑的引用，转 DELETING 后立即退出配额，终止活动校验任务，按宽限期调度删除并保存幂等快照。实施方报告类型检查、模拟分支和三组调度时间断言通过。DELETE 路由与真实服务联调另步验证，未来校验进程须拒绝迟到结果。

**预留过期清理已提交（c63d6e3）。** task_cc92cc89d737 实施，task_2dbf762ed80c 独立代码审核通过。每 30 秒最多领取 20 条满 24 小时的 RESERVED，排除所有日记引用和回收站。转 DELETING 和入队原子提交，物理删除最早在预留截止 15 分钟后执行。实施方报告 noEmit 与 34 项模拟和 SQL 断言通过，未留可复跑日志。真实锁竞争与清理过程待隔离验证。

**取消接口已提交（4ffb8b5）。** task_4eb1301dfd20 实施，task_513c98c76ee3 独立审核通过。DELETE 复用版本查询和幂等键解析，认证后按账号限流，重放也计数。实施方报告类型检查、构建和 8 项内存断言通过。超出 int4 的安全整数版本号在应用层比较，仍待实际 HTTP 验证。

**预留过期与删除队列隔离验证通过。** task_95cd602d8754 在一次性 PostgreSQL 16.16 上应用全部 4 条迁移，75 项断言全部通过，耗时 6.536 秒。task_47f04ca15ed8 独立复核实现及脱敏证据通过，未复跑。覆盖过期与引用保护、显式行锁竞争、重复扫描、唯一入队、最早领取时间、回滚、租约恢复及第五次失败告警。仅在隔离库调整合成任务时间，直接调用恢复入口，未运行完整轮询、多进程并发或真实 S3。后续按 loveday-m43q- 前缀核查未见同名容器或卷。详见[队列报告](../test/m43-queue-report.md)和[脱敏断言](../test/m43-queue-run.log)。

**接口隔离验证技术通过，流程偏差待复核。** task_c1e1b3e1c9b2 在 4ffb8b5 上执行 51 次真实 HTTP 请求，188 项断言通过。PostgreSQL 和 Redis 为一次性实例，HEAD 和 DELETE 为合成响应。确认和取消收到 2147483648 版本均返回 409。task_9351772c1305 技术审核通过，指出实施会话曾筛选环境变量名，违反派发禁令。[接口报告](../test/m43-api-report.md)称没有读取、输出或转发变量值，无法据此独立证明。保留偏差记录。模型核对仅允许按派发 ID 和会话 ID 读取模型元数据，禁止通过环境变量名筛选寻找标识。派发至完成 18 分 20 秒含准备，8 分钟预算指实际验证执行，脚本含清理 8.099 秒。见[脱敏接口断言](../test/m43-api-run.log)。

**模拟器证据独立复核通过。** task_944508f72ea8 在 Pixel8Test 内以临时 dex 调用 API 和 SeaweedFS，实际删除进程完成清理。task_064d51d82355 独立复核通过。日志共 40 条成功记录，含最后的汇总。先观察 4 秒未提前删除，再仅将隔离库合成任务的 run_after 调至过去。未自然等待 30 分钟，未覆盖正式 Android 界面。见[模拟器报告](../test/m43-device-report.md)和[脱敏记录](../test/m43-device-run.log)。

**队列测试清理补正。** 先前按名称前缀检查遗漏 4 个匿名卷。Docker Desktop 诊断记录显示，四个卷的首次查询分别落在四个 loveday-m43q- 测试容器的创建请求内，创建时间逐一吻合，且均已无容器引用。按完整 ID 单独移除后再次检查，匹配数为 0。

**核心接口补验完成，待阶段审核。** 新会话 task_44e0fb85e0e2 报告未枚举环境变量。核对 73 个构建产物后使用独立 PostgreSQL、Redis、临时 API 与模拟 HEAD，68 项断言全部通过。覆盖确认和取消重放、跨账号拒绝、超大版本冲突、删除进度和任务唯一性。准备约 10 分 29 秒，脚本含清理 6.196 秒。未复跑原轮的并发与限流边界，保留原流程偏差记录。见[补验报告](../test/m43-api-recheck.md)与[脱敏日志](../test/m43-api-recheck.log)。

**阶段结论（4ffb8b5）。** task_b4f5e861e93d 独立复核 2133a4b..4ffb8b5 的 19 个提交，技术范围通过，流程有条件通过。协调方接受保留原会话的流程偏差，以新会话补验作为核心接口证据。上述待复核条目为分步历史。原轮及补验的脚本执行含清理均在 8 分钟内，含准备的派发总时长分别为 18 分 20 秒和 12 分 22 秒。脱敏材料无法反证原会话是否读取过环境变量值。另一次会话曾输出启动令牌，已退出并释放终端，未确认令牌失效。4 个匿名卷已按上文补正，再查为 0。未推送或部署。

模拟器以临时 Android 客户端验证 SeaweedFS 4.56 和实际单进程删除链路。未验证正式客户端 UI、真机、生产 S3、自然等待 30 分钟、多进程竞争和外发告警。实际内容校验、缩略图、下载、绑定、首次 READY 满 7 天后的正式对象清理及孤立对象巡检留待后续。一次性脚本已清理，未增加持久化回归用例。

### M4-4 图片处理与下载签名

基线 dev@4ffb8b5，Orca run_309f0e655a01。按 DECISIONS 十项确认实施。每批仅做必要静态检查，独立 OpenCode 聊天审核通过后分批本地提交。全部修改完后集中进行最小隔离验证和 Pixel8Test 模拟器联调。共享及生产环境不变。当前尚未验收。

阶段末使用合成样本分别核对带透明通道与不带透明通道的 HEIC、HEIF。带透明通道时输出 PNG 并核对透明和半透明像素。无透明通道且通过尺寸校验时，长边 65500 像素应输出质量 92 的 JPEG，长边 65501 像素应输出原分辨率 PNG，覆盖横向和纵向。核对正式图片的实际格式、响应 MIME、方向、分辨率和 WebP 缩略图的透明效果。记录真实编解码与模拟探测各自覆盖的范围。

**下载限流方法已提交（2a91a24）。** task_545c7cb574d2 实施，task_b274d84d1961 独立静态审核通过。实施方报告 noEmit 通过。接入路由后集中验证每账号 60 秒允许 120 次、第 121 次返回 429 和 Retry-After、重试计数及与详情查询互不占用额度。

**图片环境静态预检。** task_b0a6a4c030b9 经 task_f4020c2d0ba6 独立复核。未找到现成 ImageMagick 7 或 HEIC/HEIF CLI，本机 FFmpeg 8.1.2 支持 JPEG、PNG、WebP 和 HEVC 编解码，但缺少 HEIC/HEIF 解封装。镜像历史未见相关组件，未运行容器确认。更正初报，透明 HEIC/HEIF 转 PNG 已确认。隔离镜像与新增系统组件待授权，需核对版本、许可、专利风险和资源隔离。

**图片与下载契约已提交（67d78c8）。** task_f74b6694d2db 实施，task_f4719d6d6257 独立静态审核通过。明确透明 HEIC/HEIF 转 PNG、其余转 JPEG、实际正式 MIME 与原始配额字节数、下载独立限流及签发期限。YAML 解析与差异检查通过，动态验证留待阶段末。

**任务兼容性静态复核。** task_c09c64388e92 经 task_e512c25ea781 有条件通过。media 表已有所需列。独立缩略图和隔离原件清理任务若获批准，须在 M1 后的五种任务基础上同步扩展 jobs_kind_check 与 jobs_check，保留 SEND_EMAIL 及其关联。回滚前须停写、备份并处理新增任务，不能静默删除记录。取消和过期需阻止迟到写回。未执行迁移。

**下载期限与私有签名。** 309abd4 由 task_1fb1424862fe 实施，task_d6710170f1a4 审核通过。查询按 168 小时判断从未绑定的图片是否过期，首次就绪时间待图片处理进程写入。5f532ef 由 task_44675ab252e6 实施，task_a927a7b01ca4 审核通过。仅使用 S3_DOWNLOAD_ACCESS_KEY 和 S3_DOWNLOAD_SECRET_KEY 签发正式图片、缩略图 300 秒 GET 链接。两批均为静态审核，未验证实际权限。

**隔离图片读取已提交（bd64f15）。** task_9baee9ff087b 实施，task_45905b3dc7b4 独立静态审核通过。10 秒超时覆盖读流，按原始字节上限读取并核对 MIME、长度与 SHA-256。阶段末核实真实 GET 和资源占用，拼接缓冲区时可能短暂占用约两份原始图片内存。

**下载路由已提交（11de002）。** task_32b9cefd0bcd 实施，task_61a7d2f43c46 独立静态审核通过。可读且未过期、正式对象键一致的 READY 图片可签发。无权、已删除或超出未绑定期限返回 404。仍可查询但未就绪的媒体返回 409，包括上传人可见的 DELETING 和尚未清理的过期 RESERVED。当前不签发非图片对象。实际 HTTP、缓存头和存储下载待阶段末验证。

**清理适配器已提交（b954b87）。** task_4477ef89877b 实施，task_55ae82b77aaa 静态审核通过。沿用独立清理身份，按数据库 UUID 分别删除隔离原件、正式图片和缩略图。阶段末核对三类对象权限、重复删除、403、超时及重定向行为。

**图片详情缩略图签名（8329fc9）。** task_cdb502bbe145 实施，task_ab6ae17f4b89 独立静态审核通过。仅当前有权访问、未过期、正式图片与缩略图都已就绪且固定键匹配时签发 300 秒链接，详情响应禁止缓存，幂等快照不含链接。实施方报告 noEmit 通过，真实 HTTP、存储和设备验证留到阶段末。

**缩略图和隔离清理任务增量迁移（6030043）。** task_3550db8b254c 实施，task_822598949e04 独立静态审核通过。保留现有五种任务与邮件关联约束，仅扩展 jobs 的两项约束。存在任一新增类型记录时拒绝回滚，不删除记录。尚未执行迁移，计划在阶段末用隔离 PostgreSQL 16 验证升级、回滚与拒绝路径。

**两类任务入队（45f46ca）。** task_5e0760516b3e 实施，task_0d69eeddce6a 独立静态审核通过。缩略图按数据库语句时间入队，清理必须传入执行时间。类型检查与差异检查通过。迁移已在前一提交 6030043 纳入，隔离库执行及任务消费待阶段末验证。

**图片删除执行器（863e901）。** task_1bedba54a213 实施，task_3686f82df634 独立静态审核通过。图片的隔离原件、正式图、缩略图全部删除成功后才写回终态，部分失败沿用有限重试。类型与差异检查通过，阶段末须验证真实存储删除与部分失败重试，并核对处理期间取消后的迟到写入清理。

**静态图片文件头（a1de144）。** task_cf1ee5281388 初版由 task_f50ea399cf08 发现 ASCII 解码会忽略高位，task_2f41bc2cc02c 改用逐字节比较并修正 VP8X 长度及 HEIF 扩展尺寸判定，task_04664c29ff74 独立静态复审通过。实施方报告类型检查通过。阶段末验证高位伪造拒绝、透明 WebP、HEIF 扩展长度与兼容品牌。文件头不代替解码和帧数、像素检查。

**处理身份写入图片（ab5114d）。** task_caea881451b8 初版经 task_e33a48e6d032 指出内部重复校验，task_fc807c416667 精简后 task_f73628c7f724 独立静态复审通过。类型与差异检查通过。固定键写入正式图片和 WebP 缩略图，处理器负责校验输出。实际存储权限与异常路径待集中验证。

**七日清理与取消（35b5777）。** task_b429ce4f3eaf 实施，task_6d9985b2f7bc 独立静态审核通过。首次就绪满 168 小时且从未绑定、无引用、非回收站的图片转入删除流程。取消与过期终止三类活跃处理任务。类型检查通过，待集中验证时间边界和迟到写回。

**图片任务领取和锁定（6c95699）。** task_17541d853f61 实施，task_47c079825940 独立静态审核通过。单次领取到期图片任务，租约 120 秒，执行前按媒体、任务顺序加锁复核。该步仅做语法解析与静态检查，类型、真实并发与租约恢复待集中验证。

**隔离图片处理镜像定义（5661dd2）。** task_13a90c0e87d8 实施，task_f373dfc8c09d 独立静态审核通过。构建上下文仅含策略文件，使用非特权用户。未构建或运行镜像。宿主调用另由 task_72040108d801 指出日志、启动清理、流错误和资源错误分类四项阻塞，需复审后再接入验证。

**缩略图隔离源读取（6c054b5）。** task_1b033b192ac3 实施，task_222877c3c810 独立静态审核通过。仅缩略图允许 HEIC/HEIF 原件对应 JPEG/PNG 正式图，初次校验仍严格匹配声明，均校验原始长度和摘要。类型与差异检查通过，真实样本和存储联调待阶段末。

**图片任务事务写回（e86e9c3）。** task_61559c36f142 实施，task_c29e375bb611 独立静态审核通过。校验成功后入队缩略图，校验终败保留 FAILED，缩略图失败不影响正式图下载。任务终态和清理入队在同一事务写入。实施方报告类型检查通过，真实租约、事务及存储联调待阶段末。

**就绪图片及失败残留清理（3a520ce）。** task_373369a72910 实施，task_d3ddb0744a63 独立静态审核通过本步。READY 正式图和有效缩略图受保护，FAILED 保留状态和安全码。实施方报告类型检查通过。阶段阻塞仍在，取消后迟到写入对应的 DELETING/DELETED 清理与租约恢复由 task_c5ca99a7e521 衔接，需另行审核并动态验证。

**透明通道审核未通过。** task_dd5c46151fe9 指出初版对 `srgba 4.0` 的识别遗漏，透明 HEIC/HEIF 可能被误转 JPEG。task_d26501e68b53 负责修正并补输出验证，尚未提交。集中验证需区分灰度、灰度透明、全不透明 alpha 与实际透明内容，核对正式图及缩略图像素。

**图片任务重试与过期租约恢复（9614df0）。** task_1a35921cf052 实施，task_107569080c63 独立静态审核通过本步。校验和清理最多执行 5 次，缩略图最多 3 次，失租不覆盖新尝试。实施方报告类型检查通过。两项前置审核均已完成，task_c5ca99a7e521 已启动，补齐取消后的迟到清理与恢复。真实数据库并发、重试与终态告警待阶段末验证。

**图片处理隔离进程（26052fb）。** task_058d8e4a50e9 和 task_0c3fa586be3a 返修，task_7a6323596bdd 复核最终版本 81f585e 通过。task_72040108d801 的四项静态阻塞已关闭。禁用 Docker 日志驱动，启动失败时按独占名称限时清理，管道故障和已识别资源错误优先于零退出码。实施方报告 noEmit 通过。阶段末仍需验证真实资源错误、管道中断、超时和清理。未列入固定匹配范围的资源错误仍可能被误判。

**图片执行器静态复核。** task_576bc73eb90a 与 task_5e0aef693283 完成接线，task_d3da69661fbb 复核 37670ae 通过。失败仅由 worker 写回一次。等待编解码依赖先通过复审再提交。若对象写入成功后写回事务抛错，仍在 RUNNING 的任务可由租约恢复后重试同一固定键。若同时发生取消，原处理任务已停止，不再由租约恢复；若删除已先于迟到 PUT 完成且写回事务又抛错，可能遗留对象。阶段末核对正常取消交接和写回失败恢复，双重故障残留纳入后续孤立对象巡检，不声称已覆盖。

**图片后台进程停机复审。** task_7757dd2589e0 初版由 task_d6e351939793 发现恢复时停机仍可能多领一条任务，task_94e4ff47fcc8 在恢复后、领取前检查停机标志，task_9fc2af774a69 静态复审通过。已领取的任务继续收尾。等待编解码和执行器提交，实际信号、终态告警和连接释放待集中验证。

**尺寸限制契约初审。** task_e30b532995cb 同步机器契约与客户端提示，task_eab13eeb74c4 指出镜像策略先行拒绝可能导致错误分类不一致。task_e2abf30a332c 正在修正。集中验证需覆盖单边 100000 和 100001、总像素 100000000 和超过上限、正式输出 134217728 和多一字节，检查最终失败码、配额释放及原始字节数。

**透明度静态复审与格式边界。** task_c881b0a18b3c 复核 0065200，透明通道识别和输出透明性检查静态通过。只读探测提前关闭输入管道需与真实写失败区分，已交 task_e2abf30a332c。libjpeg-turbo 3.1.0 的 [尺寸定义](https://github.com/libjpeg-turbo/libjpeg-turbo/blob/3.1.0/src/jmorecfg.h#L142)和[编码检查](https://github.com/libjpeg-turbo/libjpeg-turbo/blob/3.1.0/src/jcmaster.c#L171-L173)限制单边 65500，超长 HEIC/HEIF 的输出格式需确认。阶段末覆盖大图探测早关、转码截断拒绝和 65500/65501 边界。

**取消后的迟到写入清理（3428ab4）。** task_c5ca99a7e521 实施，task_dd03ce1ccdaa 独立静态审核通过。DELETING 和 DELETED 的迟到清理与重试及租约恢复已衔接，仅删除无引用的正式图片和缩略图残留，不改变原隔离对象清理宽限或媒体状态。类型与差异检查通过，阶段末核对实际存储、并发与失败重试。

**尺寸契约与处理器复审（65db7ed、da317f4）。** task_e30b532995cb 同步单边 100000、总像素 1 亿与正式输出 128 MiB 的含等号限制。针对 task_eab13eeb74c4 的尺寸错误映射问题及只读探测早关问题，task_e2abf30a332c、task_6ac120bb4f7d 修正策略诊断与输入管道分流，task_022403acbf85、task_8a1544dad8ed 独立静态复审通过。仅固定 -ping 正常退出允许预期早关。JPEG 单边 65500 的处理规则仍待确认，编解码、执行器和 worker 尚未提交，动态验证与模拟器联调未开始。

**超长 HEIC/HEIF 输出规则已确认。** 用户确认无透明通道的 HEIC/HEIF 通过尺寸校验后，宽或高超过 65500 像素时转为 PNG 并保留完整分辨率，两边均不超过 65500 时仍转为质量 92 的 JPEG。有透明通道时继续转 PNG，正式输出仍限 128 MiB。此前“待确认”记录已由本次决定取代。task_d6df7ff6a4fd 实施编解码规则，task_d06764770b18 同步契约，分别由 task_8421c76b63ad 和 task_4ba3e19591b6 独立复审，动态验证尚未开始。

**超长图片契约提交 f917013。** task_4ba3e19591b6 独立静态审核通过，提交前核对两份 YAML 的差异和文件版本。尚未验证实际编解码及设备行为。

**图片代码分批提交，集中验证基线 dev@9b8e438。** 编解码器 78d212e 经 task_8421c76b63ad 静态复审通过。执行器 7969db6 经 task_d3da69661fbb 审核通过，迟到清理由 3428ab4 承接，已通过 task_dd03ce1ccdaa 复审。后台进程与脚本 9b8e438 经 task_9fc2af774a69 复审确认恢复后停机检查。提交后工作树干净。以上仅为静态审核结论，真实镜像、隔离库、存储及模拟器待验。

**隔离库验证（dev@9b8e438）。** task_c3ab12e26494 在 PostgreSQL 16 验证五条迁移、回滚保护及图片任务生命周期。核对 docs/test/m44-db-report.md 和 m44-db-run.log 共 71 条 PASS、0 失败，含清理 4.163 秒。存储删除使用计数桩，退避与七日过期使用数据库时间字段。独立审核 task_ef14b9d935fc 已启动。

**隔离库验证独立审核通过。** task_ef14b9d935fc 核对代码、报告和 71 条通过记录，并复核本轮容器、卷及端口清理情况。共享开发库与生产未应用迁移，本次未验证真实对象删除。

**本地 API 与对象存储验证（dev@9b8e438）。** task_b542d6edc26a 在一次性 PostgreSQL、Redis、SeaweedFS 4.56 与临时 API 上完成 62 项检查，核对 docs/test/m44-api-run.log 为 62 PASS、0 失败，含清理 26.473 秒。合成字节经真实适配器读写和删除。未绑定满七日下载返回 404，详情返回 200 且不再签发缩略图。预置 Redis 计数验证第 121 次下载返回 429，未自然等待窗口。本步未运行编解码及 worker。独立审核 task_f8b1f3d845ef 已启动。

**下载与存储验证审核通过。** task_f8b1f3d845ef 独立核对 62 项通过记录与本轮资源清理。真实后台进程联调仍待验证。首次镜像构建因官方源域名解析失败，包下载约 23 分 31 秒，整个 apt 步骤耗时 1803.6 秒。执行方未等确认于 19:05:51 启动重试，已要求本轮限时 30 分钟且不再自行重试。

**镜像已构建，首次真实编解码验证未通过。** 第二次构建约 17 分钟完成。task_b6e41a2a3f1c 报告 ImageMagick 7.1.1-43 Q16、libheif1 1.23.7-2~deb13u1、libde265-0 1.1.3-0+deb13u1。核对 m44-codec-run.log，真实样本 38 项断言中 21 项通过、17 项失败。parseChannels 只接受单空格，实际不透明图片的 srgb 与 3.0 之间有两个空格。修复后须复验全部失败项，包括全不透明 alpha 输出、方向、单边及 1 亿像素边界。OpenCode Go 周额度耗尽，任务中断，docs/test 下合成材料暂留用于复验。

**图片处理复验。** task_f97d7477211a 的通道空格修复经 task_9b8edc4a1f1c 独立复核后提交 c5102cd。task_63d6f5f01c52 在 9b8e438 叠加 codec 5bf6dcb 和 process 2902e13 重新构建，真实断言 54/55、模拟断言 90/90。原 17 项失败中 16 项转为通过，100000 和 100001 双向边界符合契约。10000×10000 PNG 完整处理约 6.2 秒后报缓存耗尽，仍需处理。详见 docs/test/m44-codec-recheck.md 与同名日志。

**验证范围更正。** task_126edfc1dd2f 独立审核确认 54/55 与 90/90 仅对应旧版 process 2902e13 和 codec 5bf6dcb。新 IHDR 预检和新缓存策略需重新构建后验证。task_3f1b5b8da105 生成四个 64×48 HEVC 合成 HEIC/HEIF 样本，m44heif-verify.log 直接镜像检查 52/52 通过，含透明和半透明像素。辅助图使用 4:2:0 亮度平面。尚不能据此确认产品转码、手机原件或极端长图兼容性。

**缓存候选实测及证据边界。** task_83ead8b10b38、task_c541d378599a 在原有 2 GiB 容器和 1 GiB 临时盘下对比四组缓存策略，均未解决 10000×10000 彩色 PNG 完整编码失败，已恢复原策略和镜像。直接指定 RGB 对照峰值 611704832 字节、耗时约 5.6 秒。此对照没有经过产品调用链。缓存复验使用旧 dist（codec 5bf6dcb、process 2902e13），不覆盖新 IHDR 预检。task_3a833b5f2b7e 已独立核对 HEIC 样本及 52 条工具级断言。

**2026-12-14 用户决定保留验收阻塞。** 暂不修改 PNG 编码参数。10000×10000 彩色 PNG 完整转码在现有资源限制下失败，M4-4 整体验收未通过。独立推进 PNG 文件头判定、HEIC/HEIF 产品复验与模拟器联调，结果仅覆盖各自检查范围。

**缓存审核及格式复验记录。** task_2f386024676c 对 1 亿像素完整转码判定不通过，按用户决定保留阻塞。候选 C 报告记录 1,413,045,760 字节，m44-cache-run.log 的 cand3-100-full3 为 1,412,825,088 字节，引用该次探测以日志为准，保留原报告供追溯。审核人员自报曾列出环境变量名一次，违反派发约束，自述未读或输出值，未独立核实。task_2e4eb3a90ea7 使用 f59f24a / 13949bc 内存转译与真实镜像，160/161 通过。四个 HEIC/HEIF 样本正式图与缩略图通过，普通 PNG 的 iCCP 同形缓存诊断仍可引发误判，另派 task_6290f9f2ecff 修正。

**2026-12-14 开发凭据暴露，暂停提交与模拟器联调。** task_6962c4e58dd2 报告搜索范围误含 infra/.env，两项开发 S3 凭据出现在工具输出。未回读原始输出。执行方自述未使用、未写入脚本或提交，尚未独立确认。当前索引为空，infra/.env 和 docs/test/ 受 Git 忽略。不能由此推断工具输出中凭据已失效。既有授权仅覆盖隔离验证，已通知用户并请求本地开发身份轮换授权。轮换需同时处理 SeaweedFS 服务端身份及本地消费方，核实旧凭据失效和新身份权限。未轮换前不恢复提交。

**RGB/RGBA 对照实验收尾。** task_457f5b33e267、task_d7a88aa87590 已停止新增实验，执行方报告本轮临时容器已清理，合成材料与脱敏报告保留在 docs/test。原资源限制下 1 亿像素 RGBA 样本在完整解码阶段即耗尽缓存。实验结果不计入产品验收，未修改编码参数和镜像策略，保留整体验收阻塞。工作树仅余 PNG 预检与诊断识别两项修复，暂存区为空。

**格式复验 165/165 通过，待独立审核。** task_f20616ffcd86 在 c5102cd 叠加 codec f59f24a、process e7de247 的源码上验证。核对 m44-format-final.log 共 165 条通过、0 失败，耗时 60.955 秒。此前误判的 iCCP 样本已成功，进一步执行 MIME、尺寸、独立解码与半透明像素计数四项断言。task_d80739945bdd 已启动独立审核。本轮不覆盖 1 亿像素完整转码或模拟器联调，凭据事件尚未关闭。

**尺寸错误识别静态审核通过。** task_5702c1e0b24d 确认 process e7de247 将尺寸错误限定到真实缓存诊断来源，未改变编码参数或资源限制。task_f20616ffcd86 的 165 条断言已覆盖此前误判的 PNG 样本，未直接触发真实 cache.c 尺寸错误。iCCP 警告中出现资源错误标记时能否正确分类仍未验证。模拟器脚本仅进入只读审核，未执行。

**格式复验证据独立审核完成。** task_d80739945bdd 确认 165/165 记录可信。已更正 m44-format-final.md 中编译产物与上轮证据的哈希表述，补记真实 cache.c 尺寸错误及 iCCP 资源标记未覆盖。原始断言日志未改。此结论仅限格式复验。

**模拟器脚本执行前审核未通过。** task_d4a2fa3945c9 指出旧 dist、运行时版本检查、配置隔离、清理对象归属及失败报告问题。已确认本机 Node v24.18.0 且 JDK 21 路径存在。task_1212c9ae7b1c 仅静态修正一次性脚本，task_2f239d99cce7 负责独立复审。未运行模拟器或联调服务，凭据轮换仍待授权。

**模拟器联调脚本静态返修。** task_5beb84038a17 调整了受限子进程环境、存储身份、删除排程核对与失败清理。两份脚本均由 Git 忽略。实施方报告语法检查通过，新增的 26 项存储权限负向断言尚未执行。派发模型与最近活跃的 OpenCode 会话模型一致，但尚未证明该会话对应本次派发。独立只读复审 task_f7f64e1848d7 已启动。未执行模拟器联调。

**联调脚本清理时限与构建来源。** task_3783039dfba6 已静态修改主流程和恢复清理，外层分别设置 390 秒和 60 秒时限，加入源码与构建产物摘要记录。实施方报告 Node 和 PowerShell 语法检查通过。派发指定及生效值均为 max，实际会话的推理强度未获独立确认。task_0a32c002d72f 已启动只读复审。尚未运行摘要计算、超时恢复或设备联调，不能据此确认运行时清理效果。

**删除进程停机检查。** task_1d712fb1f9c1 在恢复后、领取前复查停机标志，task_dd3a4b08f11a 独立静态审核通过。恢复期间收到停机通知时跳出循环，已领取任务沿用原处理流程。检查与领取不原子，领取期间仍可能接到一条任务。退避等待最长 5 秒，连接池关闭未设超时。Windows 脚本终止子进程不能证明信号处理、正常收尾或连接释放已在运行时验证。本次未提交，凭据轮换仍待授权。

**设备联调脚本三项返修静态通过。** task_8cfaf7a87b5e 修正设备失败信息白名单提取、跟踪状态保存异常和清理前最终容器枚举。task_4f3d7b99b685 只读复审通过。派发指定和生效值为 max，审核会话的实际变体未能独立核实。脚本仍未执行，不能据此认定设备、存储权限与清理路径已通过联调。当前三个源码文件版本为删除进程 1febbd6、图片编解码 f59f24a、进程适配器 e7de247，均未暂存。开发 S3 凭据轮换等待授权，提交暂停。1 亿像素 PNG 完整转码失败按用户决定继续阻塞阶段验收。

**100 MP PNG 隔离基线对照（2026-12-15）。** 在 `dev@9da283b`、`loveday-image-processor:local`（ID `sha256:cdee08e6b39a7492f98c27ee250c3e9d54a389e3ce4ccca762007e673a1611b7`）下，对当前源码 `npm run build` 后的 `server/dist` 取证：codec `e30ba6b2…`、process `c921d1a0…` 与复测 JSONL 一致。隔离容器、原 `policy.xml`、2 GiB 内存 / 1 GiB tmpfs、当前 PNG 命令均未改动；无存储、数据库、API 或 `.env`。10000×10000 不透明 RGB 在完整转码阶段失败，10000×10000 RGBA 在 `+ping` 透明度探测阶段失败，固定诊断均为 `cache resources exhausted`；实测 cgroup v2 `memory.peak` 约 580 MiB、tmpfs 采样峰值约 586,384 KiB（约 573 MiB），均远低于容器上限，64×64 对照通过。上述“未发现可行方案”的结论仅覆盖原 `policy.xml` 与当前固定命令；独立临时诊断的单阶段候选（临时挂载 `memory=1024MiB + area=101MP` 后 RGBA `+ping` 探测成功，容器峰值约 1345 MiB、tmpfs 约 763 MiB；不透明 RGB 附加 `-define png:color-type=2` 成功）均未做完整链路验证、未作为产品改动。10001×10000 样本的 steps 为 `input-metadata` 成功后 `PIXEL_LIMIT_EXCEEDED`；该用例属于**超 1 亿像素正确拒绝**，不是 IHDR 单边提前拒绝（当前 IHDR 提前检查只拦截单边超过 100000 的 PNG）。不透明 RGB 单独附加 `-define png:color-type=2` 可获得 10000×10000 RGB 输出（315,846 字节），但该候选不保留半透明像素，不能解决 RGBA，且本轮未作为产品改动。在本轮原策略基线对照中两张 100 MP 样本均未走通，M4-4 验收阻塞保留；未收窄产品承诺、未增加内存。S3 凭据轮换仍待确认，本轮无存储结论不能恢复开发存储联调。详见 `docs/test/m44-png-isolated-compare-20261215.md` 与同名 JSONL。

**RGBA 100 MP 完整转码候选 policy 对照（2026-12-15）。** 按审核建议，仅临时挂载 `memory=1024MiB + area=101MP`（其余 `map=512MiB`、`disk=768MiB` 等保持原值；与原 `policy.xml` 仅有这两行差异），容器仍保持 2 GiB 内存 / 1 GiB tmpfs / 2 CPU，对 10000×10000 半透明 RGBA 样本执行当前生产命令 `- -auto-orient -strip png:-`，不添加 `png:color-type` 等其他编码参数。两次运行均退出码 1、无信号、非 OOM：cgroup `memory.peak` 分别为 1,812,467,712 B（约 1729 MiB）和 1,812,312,064 B（约 1728 MiB），tmpfs 采样峰值均为 781,772 KiB（约 763.5 MiB）；固定诊断为 `cache resources exhausted`（OpenPixelCache/4075）及 `No IDATs written into file`，仅产生 81 字节 PNG 头部片段（无 IDAT，不是有效输出），无法核对最终分辨率和透明度保留。tmpfs 峰值接近 policy `disk=768MiB`（786,432 KiB），本轮未修改或验证 `disk` 参数，不对此作单一额度归因。该候选 policy 下 RGBA 完整转码仍失败，M4-4 阻塞保留；产品代码、镜像、仓库 `policy.xml` 与契约均未修改，未连接存储、数据库或 API。详见 `docs/test/m44-png-isolated-compare-20261215.md` 及 `docs/test/m44-png-rgba-full-candidate-20261215-run1.jsonl`、`run2.jsonl`。

**图片总像素上限调整为 40,000,000（2026-12-16）。** 用户确认将全局图片总像素上限从 100,000,000 调整为 **40,000,000（4000 万，含等号允许）**，适用于所有支持的静态图片格式；单文件 20 MiB、单边 100,000 像素、正式图片输出 128 MiB、`PIXEL_LIMIT_EXCEEDED`/`OUTPUT_TOO_LARGE` 异步失败语义和现有提示文案不变。隔离实测（原 `policy.xml`、当前生产命令、2 GiB 内存 / 1 GiB tmpfs / 2 CPU）：40 MP RGB/RGBA 完整转码、40 MP 多种宽高比（含 `100000×400`、`400×100000`）与缩略图路径全部通过；42/44 MP RGBA 单一样本通过，45 MP RGBA 起失败，50 MP RGB 通过但 60 MP RGB 失败；为避免靠近失败边界选定 40,000,000。已同步 `openapi.yaml`、`contracts/error-codes.yaml`、`API.md`、`ARCHITECTURE.md`、`DECISIONS.md`、`server/src/media/media-image-codec.ts` 与 `test/server/media/media-image-codec.test.ts`（边界用例：恰好 40,000,000 允许、40,008,000 拒绝）。`npm run typecheck`、`npm run build`、`tsc -p tsconfig.test.json` 退出 0；按仓库规则未运行 Vitest 定向单测。证据见 `docs/test/m44-png-threshold-sweep-20261216.jsonl`、`m44-png-threshold-fine-20261216.jsonl`、`m44-png-threshold-shapes-20261216.jsonl`。

**T-ENG-03 收口验收通过（2026-12-16）。** 在 `dev@2f979fa`（工作树仅有未跟踪 `.openidea/`）上按用户当轮授权执行：`node node_modules/typescript/bin/tsc --noEmit`、`node node_modules/typescript/bin/tsc`、`node node_modules/typescript/bin/tsc -p tsconfig.test.json` 均退出 0（无输出）。定向 `npm test -- test/server/media/media-image-codec.test.ts` 退出 0，1 个文件 5/5 通过；无 `TEST_*` 环境变量下 `npm test` 退出 0，7 个文件通过、4 个集成测试文件跳过，共 60 通过 / 18 跳过 / 0 失败（4 个跳过文件均为未配置 `TEST_*` 环境变量的集成测试）。无存储生产入口验收使用当前 `server/dist`（codec `e6efc49d…`、process `c921d1a0…`）、镜像 `loveday-image-processor:local`（`sha256:cdee08e6…`，容器内 `policy.xml` 与仓库 SHA-256 一致）及原 2 GiB 内存 / 1 GiB tmpfs / 2 CPU 隔离参数：8000×5000 RGBA 与 RGB、10000×4000 RGBA、400×100000 RGBA 共四个 40,000,000 像素样本均返回 SUCCEEDED，宽高/PNG 结构正确、输出 32,148–37,770 字节（≤128 MiB），RGBA 输出保留 tRNS 且独立 `identify +ping` 判定非全不透明；8000×5001（40,008,000 像素）在 `input-metadata` 探测成功后直接返回 `PIXEL_LIMIT_EXCEEDED`，steps 无完整转码；脚本 42/42 断言通过，运行前后无诊断容器残留。证据：`docs/test/m44-eng03-acceptance-20261216.cjs`、同名 `.jsonl` 与 `.md`。**结论边界：** T-ENG-03 的 40 MP PNG 阻塞可关闭；M4-4 整体仍未完成，Android 单图真机验收、开发存储凭据轮换后的存储/数据库/API 联调及其他后续任务仍待执行，不能由本轮单测与无存储隔离诊断宣称 M4-4 全部完成。

### M4-5 前置：日记媒体绑定与显式替换切片（2026-12-16）

在 `dev@c3c62cc` 上按用户批准的迁移、范围拆分与契约歧义处理口径实现并完成本地验证；未提交、未推送，未连接共享/生产存储或数据库，未读取 `.env`。

**修改与新增：**
- 新增增量迁移 `server/migrations/1797380000000_entry-media-recycle-confirmations.sql`：创建 `entry_media_recycle_confirmations` 保存首次 413 的原编辑/请求摘要、原版本、首次幂等键、受阻附件快照、配额用量、15 分钟令牌到期与 24 小时保留截止；`down` 删除该表；未改 `schema.sql` 或历史迁移。
- 新增 `server/src/entries/entry-media.ts`：媒体批量读取 `MediaSummary`、按需签发缩略图 URL、绑定校验、`entry_media` 顺序写入与 `first_bound_at` 首次写入；新增 `server/src/entries/entry-media-confirmation.ts`：回收站配额统计、确定性 HMAC 确认令牌、挑战读取/失效与 413 详情构造。
- 修改 `server/src/entries/entries.service.ts`、`entries.dto.ts`：实现 `POST /entries` 与 `PUT /entries/{id}` 的媒体绑定/显式替换/清空、移除最后引用入回收站、回收站配额与首次 413/确认永久删除、真实 `MediaSummary` 列表/详情/最近删除返回（列表批量查询避免 N+1）；快照剔除缩略图签名 URL；回收站配额与媒体行按确定锁顺序处理；确认永久删除仅转 `DELETING`、递增版本并提交 `DELETE_MEDIA` 任务，不在请求内访问对象存储。
- 修改 `server/src/database/schema.ts`：补齐 `entry_media`/`media_recycle_bin` 列类型并新增确认挑战表类型；修改 `server/src/common/api-error.ts`、`api-exception.filter.ts`：补齐契约已有 `RECYCLE_BIN_QUOTA_EXCEEDED`、`ORIGINAL_ENTRY_UNAVAILABLE`、`ATTACHMENT_LIMIT_EXCEEDED` 的公共错误码与安全文案。
- 修改 `openapi.yaml`、`contracts/error-codes.yaml`、`API.md`、`ARCHITECTURE.md`、`DECISIONS.md`、`README.md` 的当前说明：移除文字阶段拒绝口径，记录绑定/替换/回收站配额/确认流程、快照与缩略图规则、迁移与锁顺序，标注历史记录被取代；保留 `GET /me/media/recycle-bin`、恢复端点与 30 天到期清理未实现说明。未改既有错误码含义、端点或依赖。
- 测试：修改 `test/server/entries/entries-dto.test.ts` 与 `test/server/support/integration-env.ts`；新增 `test/server/integration/entries-media.int.test.ts` 覆盖创建绑定、顺序/摘要/缩略图、权限与过期/跨本/非 READY 拒绝、默认保留、显式替换/清空、共享引用、回收站配额恰好填满、首次 413 详情/幂等重放与冲突、令牌内容/版本/附件覆盖/过期/复用失效、确认后永久删除任务、过期条目不计入配额与无部分删除/无半成品。

**实际命令与结果（2026-12-16）：**
- `server/` 下 `node node_modules/typescript/bin/tsc --noEmit`、`tsc --pretty false`、`tsc -p tsconfig.test.json` 均退出 0。
- `npm test -- test/server/entries/entries-dto.test.ts` 退出 0：14/14 通过。
- 无 `TEST_*` 环境变量下 `npm test` 退出 0：12 个文件中 7 个通过（5 个集成文件跳过），61 通过 / 25 跳过 / 0 失败。
- 一次性隔离 `postgres:16.16`（`loveday-m45-9f3c2a-pg`，`127.0.0.1:51117`，库 `loveday_m45_9f3c2a_test`）与 `redis:7.4.12-alpine`（`loveday-m45-9f3c2a-redis`，`127.0.0.1:51116`）下：新增集成测试 `entries-media.int.test.ts` 8/8 通过（10.44s）；带 `TEST_*` 环境全量 `npm test` 12 个文件 87/87 通过（34.85s），证据 `docs/test/m45-full-tests-20261216.log`；覆盖同账号并发移除配额锁串行化。
- 一次性隔离库 `loveday_m45_9f3c2a_mig_test` 校验迁移 `up → down → up`：`MIGRATION_CHECK_OK`，脚本 `docs/test/m45-migration-check.ps1`；两容器已清理。
- 本机证据摘要 `docs/test/m45-report.md`、测试脚本 `docs/test/m45-run-integration.ps1`（均为本地忽略文件，不入库）。

**未实现/未验证：** `GET /me/media/recycle-bin`、`POST /me/media/recycle-bin/{id}/restore`、回收站 30 天到期物理清理 worker/调度、整篇日记墓碑到期物理清理与孤立对象巡检仍待后续切片；未做共享开发库/生产迁移、真实对象存储删除、数据库并发压测、Android/真机验收。T-FEAT-04 客户端可在本切片已开放的绑定/移除接口上恢复，但真实上传联调仍须先确认开发存储凭据轮换关闭并取得测试环境授权。

## 可复用的 Orca 编排规则

### 后续任务的角色配置

总 PM 使用 Codex，模型为 `gpt-6.2-sol`，推理强度为 `high`，负责建 Run、拆任务、分发和验收。执行与独立审核各使用一个新的 `opencode` Worker。用户已确认两者均使用 OpenCode Go 的 `opencode-go/deepseek-v4.1-flash`，推理强度为 `max`。

PM 使用完整选择符 `opencode-go/deepseek-v4.1-flash#max`，分别以执行、审核任务各自的 ID 派发。派发参数中的 `#max` 用于指定变体。首次派发时核对实际会话的模型和强度，若无法确认则暂停并报告。

```powershell
orca orchestration worker-start --environment local --run $runId --task $taskId --worktree current --agent opencode --model 'opencode-go/deepseek-v4.1-flash#max' --json
```

原 `opencode2` 派发被 Orca 拒绝，原因是该 Agent 不支持启动时选择模型。用户确认改用 `opencode`。第三批执行与独立审核均通过 OpenCode 会话导出核实为指定模型及 `max`。审核的自动投递未送达，经核实后由 Orca 直接投递原任务到已选定模型的独立会话。[OpenCode 模型选择](https://opencode.ai/docs/models/)

每项新工作使用自己的 Run。协调者按本次任务填写目标、依赖、允许修改的文件、验证授权、交付证据以及 Worker 的 agent、可选 model 与工作树。单人文档核对可以只建一项；接口改动可按契约、实现、独立审核建图。不同任务的测试次数、分支操作和写入许可分别取自当次授权。 用户已授权后续 LoveDay 阶段在独立审核通过、没有阻塞项后，按内容分批提交。每个阶段性任务完成后立即推送到约定的开发分支；当前分支为 `origin/dev`。

1. 用 run-create 建立 Run，通过 task-create 为每个节点登记规格，将上游返回的真实任务 ID 传入 --deps。后续命令显式传 --run。
2. 用 task-list --ready 找可启动节点，根据读写范围安排工作树。依赖上一节点未提交文件的任务在同一工作树串行执行。并行写入需要隔离工作树并提前说明成果如何汇合。
3. 在每次 worker-start 时按任务选择 --agent。用户指定模型且目标 agent 支持时传 --model；仅在该 agent 支持且已选模型时传 --effort。先用 agent installed 确认执行主机可用的 agent。会话凭据与具体模型的可用性以实际派发回执为准。
4. 收到 worker_done 后核对结果、交接证据及依赖，启动下一批。只读审核由单独 Worker 执行，复核上游证据；如需重跑受限操作，先核对剩余授权。记录 Run、Task、Dispatch ID 供中断后恢复。

## 首页、离线提示与回网路由

- M2 离线链路的既有变更已分别本地提交为 `1f28ca2`、`79cf52d` 和 `094dd00`。上方真机记录对应此前直接进入个人本的版本。
- Android 现在统一从首页进入，底部提供首页和设置。离线点击最近删除、删除、恢复、加载账号资料或退出，保留当前页并提示。回网期间维持当前页面和草稿库，刷新后用 `/me` 确认原账号再继续在线同步。
- 本轮 `flutter analyze --no-pub` 与 `git diff --check` 通过，审核使用独立只读 OpenCode Worker。模拟器实测见下节。
- 首轮独立审核发现轮换结果未知时会锁住原本可访问的草稿，且路由阻挡登录页的草稿入口。返修沿用持久化轮换标记，在手动登录前保留已有本地授权。服务器确认失效、显式退出及安全存储异常仍锁定本地访问。
- 返修复审确认原两项已修复，并指出回网探测读取会话存储失败时仍保留离线授权。补充修正按会话代次结束该会话，触发本地锁定和重新登录。
- 最终独立复核 `task_d3d34c41a1f2` 通过，无阻塞。OpenCode Go 实际会话为 `deepseek-v4.1-flash#max`。复核覆盖安全存储读取失败的锁定链路、迟到失败的会话代次检查以及未知轮换的本地授权。定向格式检查、`git diff --check` 和 `flutter analyze --no-pub` 通过。新增异常分支采用静态复核，待后续验证运行时表现。首页与回网修复已进入 `7befdf1`。

### Orca 模拟器验收（2026-12-12）

按 [Orca 模拟器调试手册](../local/orca-emulator-debugging.md) 接入 `Pixel8Test`（Android 16 / API 36、x86_64）。以 `dev@7befdf1` 构建并安装 debug APK，使用临时 Android 用户、隔离 PostgreSQL 16 / Redis 7 和合成日记。移除并恢复本次 `adb reverse` 映射模拟 API 不可达与回网。

| 路径 | 结果 |
|---|---|
| 离线冷启动 | `am force-stop` 后重新启动，Android 报告 `LaunchState: COLD`，应用直接进入首页。第一次断网时个人本缓存尚未就绪，页面提供重试。联网加载后再次断网，从首页主动打开个人本，可查看缓存日记的标题和正文。 |
| 离线操作提示 | 点击首页「最近删除」和日记详情「删除」，均显示「网络不可用，请联网后重试」，停留在原页。 |
| 回网保留编辑 | 离线打开缓存日记，修改正文并保持未保存，恢复映射后仍停在编辑页，正文完整保留。隔离库确认新增一次会话轮换，有效会话仍为一个，日记版本保持为 1。约 38 秒的录屏中逐帧检查了 84 帧，未观察到登录页闪现。 |

三条路径通过。该次记录覆盖 Android 模拟器 debug 包和 API 可达性切换，未覆盖 USB 真机、release 包及安全存储异常。验收后切回原用户，按 SHA-256 核对原 APK 已恢复，移除临时用户、API 转发与测试容器。

## M0 第二批的 Orca 本地编排

以下为已完成的 M0 第二批历史示例。当时使用 Codex Worker，本批 HTTP 授权已用尽。新任务依照上方角色配置派发。

```powershell
orca orchestration worker-start --environment local --agent codex --worktree current --task-title "A 工程基线" --spec "执行当前项目 docs/devpack_R0.1_rebuilt/DELIVERY.md 的 Orca 任务 A。只执行 A，向协调者交付结果。"
```

无已绑定 Run 时，worker-start 会创建 Run 并启动 A。协调者从启动回执取得 Run ID 与任务 ID，用 task-create 创建 B、C，分别通过 --deps 指向 A、B。也可先用 run-create 和 task-create 建好三项任务，再用 worker-start --task 启动 A。后续步骤由协调会话收到 worker_done 时推进，依赖就绪后仍需由协调者派发。每个命令显式使用 --environment local，后续命令指定原 Run。

三个 Worker 串行使用当前工作树和本地 Codex。各自先读 AGENTS.md 与七份基线文档的相关章节，保留前序文件，不暂存、提交或推送。各批交接包含文件、实际命令及结果、待处理事项；协调者把上游证据传给下一位。以运行回执与消息为准，禁止在结果未知时重新派发。

| 任务 | 写入范围与验收条件 |
|---|---|
| A 工程基线 | 创建 server/ 最小 NestJS 工程、npm 锁文件和项目内 tsc 配置，固定 TypeScript 5.9.3。先核查直接和传递依赖的安装脚本、许可证及兼容性。提供 typecheck、build、start 脚本，验证类型检查、构建和启动产物路径。HTTP 请求留给 B。 |
| B 存活接口 | 接续 A 的工程，实现公开 GET /api/v1/health 和带 requestId 的脱敏 pino 请求日志。保持启动与外部依赖解耦，按实际状态同步根 README.md 与 STRUCTURE.md。重新类型检查及构建，再按上文授权发起唯一一次 GET，记录状态码、内容类型、正文及日志关联，并停止进程。 |
| C 独立审核 | 只读检查全部新增文件（含未跟踪文件）、启动调用链、响应契约、日志隐私、依赖和锁文件。复核 B 的运行记录，禁止重复 HTTP 请求。按阻塞项、非阻塞建议、接收结论交付。 |

协调者核对 A 的构建证据后启动 B；核对 B 的交接后启动 C。阻塞、权限询问和审核发现回到协调者处理。中断后从 run-show、task-list、worker-list 恢复上下文。没有 HTTP 记录时报告未验证；请求结果不明时不得补发。

## 后续功能验收场景

| 所属批次 | 操作与预期结果 |
|---|---|
| M1–M2 文字记录与回顾 | 在个人本用一句正文、空标题补写昨天的日记。保存后在昨天的日历格找到它；进入详情再返回，仍是原本、原日期和原列表位置。删除或恢复后，该日计数与列表一致。 |
| 离线与附件 | 正文写好、照片上传途中断网。重开草稿仍能看到正文和原附件位置；恢复联网后重试，附件可绑定后成功保存，服务端只有一篇日记。 |
| 情侣本与草稿 | 个人本起草后切换到情侣本，再打开原稿并保存，日记只在个人本可见。两人在情侣本同一天各写一篇，该日计数为 2，列表可辨认两位作者及各自的记录。 |
| 情侣本归档 | 一方编辑期间另一方解绑。旧编辑页再次保存时服务端拒绝写入，本地保留未提交文字。分别核对仍有资格的成员读取日记、签发附件和导出的权限，以及编辑、删除和恢复的限制。 |

## 测试与变更规则

日常核对改动、引用、调用链、类型和契约。按已有配置完成类型检查、lint、构建。手动测试须用户当轮明确要求，预计超过约 10 分钟的测试、基准、压测、端到端或全量回归另行说明范围及耗时并获准。超过 30 分钟的安装、构建、迁移或全量测试事先申请。未运行、零用例或仅做静态比对都不能写作测试通过。

可重复测试和合成夹具归根级 test/，新建测试子目录先获同意。临时材料及真实数据不入库。接口变更同步机器契约、错误码、本地 API 文档及受影响客户端；数据库变更附迁移与回滚。CI 接入和 Git 提交、推送按仓库授权办理。[仓库约束 §11、§15](../../AGENTS.md)

## 首轮开放注册侧载门禁

- 验证账号删除和导出流程，包括情侣归档的保留范围和导出时的权限复核。
- 随包提供隐私说明与删除政策，明确可导出范围和注销后保留内容。
- 正式签名、版本号、构建号、变更记录一致，关闭调试，清理测试账号、测试数据及密钥。检查错误码映射。
- 留存实际安装和冒烟结果。数据库上线前备份，验证回滚准备。当前分发范围为侧载或内测，上架商店需另行授权。

