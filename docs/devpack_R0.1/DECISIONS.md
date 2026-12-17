# 技术决策与兼容性基线

本页按 [AGENTS.md §3](../../AGENTS.md) 与当前工程文件重建。下列版本表示项目约束；精确锁定版本及安装结果以实际工程锁文件为准。

| 范围 | 已确定的选型与兼容条件 |
|---|---|
| 运行时与框架 | Node.js 24 LTS、NestJS 11、TypeScript。 |
| 校验与日志 | zod 4 配 nestjs-zod 5；pino 10 配 nestjs-pino 5、pino-http 11，要求 NestJS 至少 11.0.8、Node 至少 22.12。 |
| 数据与依赖服务 | PostgreSQL 16、Kysely、node-pg-migrate；Redis 7；生产 S3、开发 S3 兼容存储。当前开发 Compose 使用 SeaweedFS 和 MailHog。 |
| 认证及媒体 | 使用 @node-rs/argon2 实现 Argon2id；媒体处理采用 ffmpeg 与 ImageMagick。 |
| 测试 | Vitest 配 unplugin-swc，启用 legacyDecorator 与 decoratorMetadata。仓库同时限制引入含 postinstall 的包。 |
| 客户端 | Flutter stable、Dart、riverpod、drift、dio、go_router、workmanager 0.10.10+。Android compileSdk 36、AGP 8.9.1+。当前最小工程的 `mobile/pubspec.lock` 要求 Dart `>=3.14.0 <4.0.0`、Flutter `>=3.47.0`。 |
| 边缘与编排 | Caddy、Docker Compose。 |
| 契约与生成 | OpenAPI 3.1；orval 8+ 或 openapi-generator 7.26+；生成结果纳入检查。具体生成器待实施时选定。 |

## M0 第二批已确认

服务端使用 npm 管理依赖并生成 package-lock.json。TypeScript 固定为 5.9.3，使用项目内的 tsc 做类型检查和编译，由 Node.js 运行编译产物。第二批暂不引入 Vitest。本次决定覆盖最小启动与存活检查，后续接入测试时仍须核对 SWC 安装脚本与仓库规则。

### 第二批服务端直接依赖证据

以下版本与类别取自 `server/package.json` 和最终 `server/package-lock.json`；用途依据 `server/src/` 的启动与存活接口，以及已安装包的 peerDependencies、dependencies。包名链接指向 npm registry 元数据，体积为对应锁定版本的 `dist.unpackedSize` 字节数，只表示该包发布包解压后的大小，不含传递依赖，不等于部署镜像增量或压缩下载量。维护证据为 2026-12-03 查询到的 registry `time.modified` 日期，表示包元数据最近修改日期，不代表锁定版本的发布日期，也不能单独证明项目仍受维护。

| 直接依赖（锁定版本） | 用途及已有能力为何不足 | 许可；解压字节；元数据修改 | 主要安全风险及构建/运行影响 |
|---|---|---|---|
| [@nestjs/common](https://registry.npmjs.org/%40nestjs%2Fcommon) 11.2.12 | 提供模块、控制器和路由装饰器；Node 内置 HTTP 不提供项目选定的 Nest 协议及依赖注入模型。 | MIT；489,622；2026-11-26 | 装饰器及输入处理代码随服务运行，错误使用可能导致边界校验遗漏；参与编译和运行，另有传递依赖。 |
| [@nestjs/core](https://registry.npmjs.org/%40nestjs%2Fcore) 11.2.12 | 启动 Nest 应用并提供依赖注入和路由框架；仅有 Node 或 common 不能启动 Nest 应用。 | MIT；743,959；2026-11-26 | 路由和依赖注入框架漏洞可能影响请求处理；参与编译和运行，要求 Node ≥20，另有传递依赖。 |
| [@nestjs/platform-express](https://registry.npmjs.org/%40nestjs%2Fplatform-express) 11.2.12 | 提供 Nest 的 Express HTTP 适配器；core 不自带可替代的 HTTP 平台实现。 | MIT；85,403；2026-11-26 | Express、multer 等传递组件扩大 HTTP 攻击面；参与编译和运行，传递包体积不含在本行。 |
| [nestjs-pino](https://registry.npmjs.org/nestjs-pino) 5.3.2 | 将 pino 请求日志接入 Nest；Nest 默认 logger 不提供本批所选的 pino 请求日志集成。 | MIT；408,932；2026-11-19 | 日志配置不当可能泄露请求数据；参与编译和运行，声明 pino、pino-http、Nest 和 rxjs 为 peer，不能把这些 peer 当成免费体积。 |
| [pino](https://registry.npmjs.org/pino) 10.4.0 | 输出结构化日志；Node 控制台和 Nest 默认 logger 不满足已选 pino 日志栈。 | MIT；705,711；2026-10-02 | 序列化或日志字段配置不当可能泄密，日志传输链亦需核查；参与编译和运行，含多个传递包。 |
| [pino-http](https://registry.npmjs.org/pino-http) 11.0.0 | 提供 HTTP 请求日志，由 nestjs-pino 使用；pino 本身不提供该请求中间件。 | MIT；85,685；2026-08-15 | 默认请求序列化可能包含敏感字段，当前实现限制记录字段；参与编译和运行，依赖 pino 等包。 |
| [reflect-metadata](https://registry.npmjs.org/reflect-metadata) 0.2.2 | 为 Nest 装饰器和依赖注入提供元数据；当前 TypeScript 装饰器配置与 Nest peer 要求不能只靠 Node 内置能力替代。 | Apache-2.0；241,158；2024-03-29 | 全局元数据能力及旧版装饰器兼容性需随升级复核；参与编译和运行，无运行时传递依赖。 |
| [rxjs](https://registry.npmjs.org/rxjs) 7.8.2 | 满足 Nest 的响应式运行时 peer 依赖；Node 标准库不提供 Nest 期望的 RxJS API。 | Apache-2.0；4,497,673；2026-10-09 | 异步流及其依赖的缺陷可能影响请求处理；参与编译和运行，另依赖 tslib。 |
| [@types/node](https://registry.npmjs.org/%40types%2Fnode) 24.19.4（开发） | 为项目内 TypeScript 提供 Node 24 类型；Node 本身不提供该项目编译所需的类型声明。 | MIT；2,615,153；2026-11-26 | 类型与实际运行时不一致可能掩盖错误；只影响类型检查和构建，不作为应用运行时依赖，另依赖 undici-types。 |
| [typescript](https://registry.npmjs.org/typescript) 5.9.3（开发） | 提供项目内 tsc 类型检查和编译；Node 运行编译产物，不能替代本批固定版本的 TypeScript 编译流程。 | Apache-2.0；23,625,066；2026-12-02 | 编译器及供应链缺陷可能影响产物；只用于开发和构建，不作为应用运行时依赖，无运行时传递依赖。 |

证据口径：直接版本、许可和依赖关系可用 `node` 读取上述锁文件及 `server/node_modules/<包名>/package.json` 复核；体积、修改日期和许可可用 `npm view <包名>@<锁定版本> dist.unpackedSize time.modified license --json` 复核。第二批当时的锁文件有 116 个依赖条目：10 个直接项和 106 个其余项；其中 113 项未标记 dev，3 项标记 dev（两个直接开发依赖及其传递依赖），此处为锁文件条目数而非去重后的包名数。未测量完整依赖树或最终镜像的总大小，也未进行构建耗时或性能基准；第三批后的 132 个条目见下文。

检查来源：A 交接记录了 Node 24 工程的类型检查和构建成功；B 使用 `npm install --package-lock-only --ignore-scripts` 生成最终锁文件、`npm install --ignore-scripts` 安装，随后类型检查和构建退出 0，并记录 `npm audit --omit=dev` 返回 0 个已知漏洞；C 对最终锁文件和安装元数据核对了 116 项，无 `preinstall`、`install` 或 `postinstall`，并确认旧包 `busboy`、`streamsearch` 许可字段及 LICENSE 为 MIT。B 的 audit 仅覆盖当时 registry 漏洞数据库中已知且可匹配的生产依赖，并非源码、许可证、恶意行为或全部供应链安全审核；直接包的许可与上表一致，不代表所有传递包已完成法律审查。nestjs-pino 的已安装元数据要求 Node ≥22.12、Nest ≥11.0.8 和 pino 10/pino-http 11；当前锁定 Nest 11.2.12，B 记录的 Node 为 24.18.0。维护状态、后续漏洞和实际部署体积仍需在后续交付时重新核查。

## M0 第三批已确认

第三批就绪检查使用以下直接依赖。版本、许可、体积和修改日期取自 2026-12-03 的 npm registry 与最终 `server/package-lock.json`；体积为对应锁定版本的 `dist.unpackedSize`，不含传递依赖，不等于部署镜像增量。组合探针为 `pg`、`@types/pg`、`@redis/client`、`aws4fetch` 的临时空工程锁文件：19 个条目（含根），无 `hasInstallScript`，唯一 optional 为 `pg-cloudflare`，`npm audit --package-lock-only` 为 0 个漏洞；`npm ci --ignore-scripts` 后 `node_modules` 为 9,473,766 字节。最终工程锁文件为 132 个条目，`npm audit --omit=dev` 为 0 个漏洞，最终 `server/node_modules` 为 44,325,738 字节；以上都不是部署镜像或压缩下载体积。

| 直接依赖（锁定版本） | 用途及已有能力为何不足 | 许可；解压字节；元数据修改 | 安全与构建影响 |
|---|---|---|---|
| [pg](https://registry.npmjs.org/pg) 8.23.1 | 用 `SELECT 1` 检查 PostgreSQL；Node 标准库没有 PostgreSQL wire protocol 客户端 | MIT；102,632；2026-09-30 | 纯 JS，无安装脚本/原生模块；`npm audit` 0；参与编译和运行，另有 6 个传递包 |
| [@types/pg](https://registry.npmjs.org/%40types%2Fpg) 8.23.1（开发） | 提供 pg 的 TypeScript 类型；项目没有内置类型 | MIT；19,802；2026-10-04 | 仅用于类型检查；无安装脚本 |
| [@redis/client](https://registry.npmjs.org/%40redis%2Fclient) 6.4.0 | 用 `PING` 检查 Redis；Node 标准库没有 Redis 客户端 | MIT；6,203,564；2026-11-23 | Redis 官方底层客户端；0 依赖、0 漏洞、无安装脚本/原生模块；参与编译和运行 |
| [aws4fetch](https://registry.npmjs.org/aws4fetch) 1.0.20 | 用内置 `fetch` 和 SigV4 对目标桶执行 HeadBucket；Node 没有 S3 SigV4 签名能力 | MIT；65,541；2024-08-28 | 0 依赖、0 漏洞、无安装脚本/原生模块；纯 JS/WebCrypto；元数据修改较早但库很小且稳定；当前实现固定 path-style |

本次只实现 HeadBucket，因此没有采用 `@aws-sdk/client-s3` 3.1184.0（Apache-2.0，3,373,781 字节，组合探针 49 个条目、20,087,909 字节、0 漏洞）。后续若需要完整 S3 上传、下载或预签名能力，再按实际调用重新核对并记录。`minio` 8.0.7 未采用：`npm audit` 报 4 个漏洞（1 moderate、3 high），修复建议会降级到 7.1.3。

### 第三批开发 S3 配置

- 应用在宿主运行，endpoint 使用 `http://127.0.0.1:${S3_PORT}`，默认 `http://127.0.0.1:8333`；region 使用 `us-east-1`。SeaweedFS 不校验 region，但 SigV4 要求非空值。
- 使用 path-style 寻址；SeaweedFS 不提供 bucket 子域名，不能用 virtual-host 形式。
- 目标桶为 `loveday-dev-private`，私有；Compose 保持 `-s3.autoCreateBucket=false`，桶由本地初始化流程创建。验证时匿名 HEAD 两个测试桶均返回 403。
- 初始化身份只用于建桶和写入身份配置。应用身份 `loveday-app` 仅授予目标桶 `Read`，不授予 `Write`、`List` 或 `Admin`；SeaweedFS 4.56 的 HeadBucket 按 ACTION_READ 校验。第三批初次实测时该身份曾为 `Read`、`Write`、`List`，2026-12-04 已按 HeadBucket 路由收紧，历史实测记录保留在[交付](DELIVERY.md)。不使用 Compose 的环境变量 admin 身份作为应用凭据。身份配置写入 SeaweedFS filer，不写入仓库；`down -v` 后需重新初始化。
- 应用读取 `POSTGRES_HOST/PORT/DB/USER/PASSWORD`、`REDIS_HOST/PORT/PASSWORD`、`S3_ENDPOINT/REGION/BUCKET/ACCESS_KEY/SECRET_KEY`；仓库不提供真实值。当前实现按 path-style 访问 S3，生产 S3 的寻址方式需在对应部署时另行核对。
- `infra/.env.example` 中的 `S3_ACCESS_KEY`、`S3_SECRET_KEY` 用于 Compose 启动 SeaweedFS 的管理身份。启动服务端进程时，单独设置这两个变量为 `loveday-app` 凭据。签名 HeadBucket 只验证应用对目标桶的读取权限。

## M0 收口契约修复已确认

用户确认沿用日记的整数版本机制，并保留注册成功即签发会话与自动登录。本轮只修改机器契约、初始 DDL 和基线文档，不实现业务、不引入依赖、不连接或迁移数据库。

- 版本：`users`、`notebooks`、`media` 使用 integer `version`，最小 1；读响应返回，`PATCH /me` 在请求体携带，archive、complete 和 media DELETE 在 query 携带。成功修改及相关后台状态变化在同一事务递增；过期返回既有 VERSION_CONFLICT。
- 幂等：archive 保留幂等键；complete、media DELETE 和公开注册增加必填 Idempotency-Key，沿用 16–128 字符约定。同键同请求在访问资格仍成立时重放原结果，不重复创建任务或扣配额；同键不同请求返回既有 IDEMPOTENCY_CONFLICT。旧版本换新键返回 VERSION_CONFLICT。
- 注册：201 仍返回 TokenPair 并自动登入。成功事务写入账号、消费验证码、创建会话并写入独立的 `registration_idempotency`；记录按 challengeId 与幂等键绑定，只含服务端密钥保护的请求摘要、会话关联、到期和认证加密响应。原挑战有效且原会话可用时才重放原令牌，不延长期限；否则按既有 EMAIL_TAKEN 引导登录。不使用 user_id 作用域的 `idempotency_keys`，也不把令牌写入其 `response_body`。
- 兼容与迁移：新增必填字段和请求头对未实现调用方是契约变化；当前最小客户端未调用这些端点，因此不改 Flutter。已有库需增量迁移增加版本列和新表，边界见[架构](ARCHITECTURE.md#迁移与回滚边界)。本轮未执行 DDL、迁移、HTTP 或全量测试，也未引入加密依赖或实现加密运行时。

## M1 邮件发件箱与增量迁移

用户已确认邮件发件箱保存认证加密内容，并复用现有 `jobs`/worker 投递，不建第二套领取队列。`server/migrations/1796369287925_email-outbox.sql` 以当前基线追加：`email_outbox` 使用应用生成 UUID，`challenge_id` 唯一并指向 `verification_codes`；只保存认证加密信封和创建时间，不复制明文邮箱或验证码。`jobs` 增加 `SEND_EMAIL` 和 `email_outbox_id`，保留原四种作业的字段组合、轮询索引、状态与租约，活跃作业的唯一部分索引将每条发件箱记录限制为最多一个 PENDING 或 RUNNING 作业。SMTP 已接受邮件而作业结果尚未落库时，重试可能再次发送同一封邮件。

基线 `schema.sql` 未改。node-pg-migrate 9.0.1 已在后续发码实现中加入 `server` 开发依赖；2026-12-06 已在一次性隔离库完成 up/down 验收，共享开发库与生产尚未应用，实际执行仍需另行授权。回滚会删除全部 `SEND_EMAIL` 作业和未投递密文，已发送邮件无法撤回；执行前须停止 worker、确认无运行中租约并备份。用户随后确认邮件使用 Node 内置 AES-256-GCM，由独立环境密钥加密。同一规范化邮箱和用途重发成功入队时，在同一事务内使前一条未消费验证码失效并取消其 `PENDING` 邮件作业。迁移仍待共享环境单独授权后应用。

## M1 A1 发码与邮件投递依赖

2026-12-04 按用户批准的五个精确版本安装，使用 npm 与 `--ignore-scripts`。版本、许可、体积和元数据修改日期取自当天 npm registry 与最终 `server/package-lock.json`；体积为对应锁定版本的 `dist.unpackedSize`，不含传递依赖，不等于部署镜像增量。

| 直接依赖（锁定版本） | 用途及已有能力为何不足 | 许可；解压字节；元数据修改 | 兼容与构建证据 |
|---|---|---|---|
| [kysely](https://registry.npmjs.org/kysely) 0.28.20 | 为认证与邮件作业提供类型化 PostgreSQL 查询和事务；`pg` 只有底层客户端，不能提供项目需要的类型化查询组合 | MIT；3,326,860；2026-11-12 | Node ≥20；CJS require 成功；0 依赖；无安装脚本/原生模块；PostgresDialect 使用现有 `pg` 8.23.1 |
| [node-pg-migrate](https://registry.npmjs.org/node-pg-migrate) 9.0.1（开发） | 执行已审核的 SQL 增量迁移并维护迁移记录；项目没有迁移运行器 | MIT；560,787；2026-12-03 | Node ≥20.11；仅 CLI/ESM，不进入应用运行时代码；3 个直接传递依赖（glob、jiti、yargs）；无安装脚本/原生模块 |
| [zod](https://registry.npmjs.org/zod) 4.6.7 | 校验发码请求、环境派生值和加密信封；手写校验无法保持项目已选的 zod 4 约束 | MIT；6,148,944；2026-10-12 | CJS require 成功；0 依赖；无安装脚本/原生模块；与 nestjs-zod 5 的 zod 4 peer 范围一致 |
| [nestjs-zod](https://registry.npmjs.org/nestjs-zod) 5.6.0 | 将 zod DTO 接入 Nest 全局校验管线并保留结构化错误；Nest 自带 ValidationPipe 依赖 class-validator/class-transformer，与已选 zod 栈不一致 | MIT；1,189,421；2026-11-08 | CJS require 成功；0 运行时依赖；peer 要求 zod ^3.25 或 ^4、Nest ^10 或 ^11、rxjs ^7，当前均满足；`@nestjs/swagger` 是可选 peer，未安装且未使用 ZodResponse |
| [nodemailer](https://registry.npmjs.org/nodemailer) 10.6.3 | worker 通过 SMTP 投递 MailHog 邮件；Node 标准库没有 SMTP 客户端 | MIT-0；1,823,545；2026-12-02 | Node ≥20；CJS require 成功；0 依赖；无安装脚本/原生模块；类型随包提供 |

锁定树证据：相对基线新增 26 个包条目，其中 5 个直接项、21 个传递项；最终 `package-lock.json` 有 159 个 `packages` 键（含根项目），`npm audit` 统计 158 个依赖（132 个生产、26 个开发，其中 1 个 optional）。新增条目许可为 MIT、ISC 与 BlueOak-1.0.0，未发现 GPL/AGPL；既有 `busboy`、`streamsearch` 锁文件无 license 字段，早期批次已核对 LICENSE 为 MIT。全树 `hasInstallScript` 为 0，`preinstall`/`install`/`postinstall` 扫描为 0，`*.node` 与 `binding.gyp` 为 0。`npm audit --omit=dev` 与完整 `npm audit` 均为 0 个已知漏洞；该结果只覆盖 registry 漏洞库，不等于供应链或法律审查。

兼容性：本机 Node 24.18.0、npm 11.16.0、NestJS 11.2.12、TypeScript 5.9.3、`module: commonjs`；kysely、zod、nestjs-zod、nodemailer 均通过 CJS require，node-pg-migrate 仅由 CLI 以 ESM 运行；现有 `pg` 8.23.1 与 `@redis/client` 6.4.0 未被替换。`npm run typecheck` 与 `npm run build` 退出 0。

迁移入口：先 `cd server && npm run build`，再按当前 `POSTGRES_*` 环境运行 `npm run migrate -- up`；`down`、`create` 和 `--dry-run` 参数原样传给 node-pg-migrate。默认读取 `server/migrations/`，使用 `pgmigrations` 迁移记录表与咨询锁。launcher 只在进程内构造 `DATABASE_URL`，不打印密码；2026-12-06 已在一次性隔离库完成 up/down 验收，共享开发库与生产尚未执行。

已有库执行前用只读查询核对基线：`SELECT count(*) FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE';` 应为 13；`SELECT conname, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='jobs'::regclass ORDER BY conname;` 应存在 `jobs_kind_check` 与 `jobs_check`，且 kind 仍为原四种。新建开发库先应用 `schema.sql`，再按时间顺序执行同一迁移。

### M1 A1 已确认策略

- `REGISTER` 邮箱已存在、`RESET_PASSWORD` 邮箱不存在时返回同形 202 与随机 challengeId，照常计入限流，但不建有效挑战、不入队、不发信。
- 邮件最多尝试 3 次：首次立即，临时失败后 30 秒，再失败后 2 分钟；作废、过期或永久拒绝即终止。传输故障和临时 SMTP 响应可重试，永久 SMTP 拒绝失败。
- 发码的邮件加密与验证码 HMAC 各自使用单独现用密钥：邮件 AES-256-GCM 使用 `EMAIL_ENCRYPTION_KEY_BASE64`，验证码 HMAC 使用 `VERIFICATION_CODE_HMAC_KEY_BASE64`；限流键继续使用独立 `RATE_LIMIT_HMAC_KEY_BASE64`。信封首字节保留为 `keyVersion`。轮换前先排空邮件队列并等待旧挑战过期，本轮不加双钥机制。
- 发码请求已计入限流后因依赖异常返回 503 时，保留已计次数和 60 秒冷却。
- 发码在资格分支前统一检查全部现用密钥和实际必需表/列/约束/权限；权限逐项检查并 AND（`users` SELECT；`verification_codes` SELECT/INSERT/UPDATE；`email_outbox` SELECT/INSERT；`jobs` SELECT/INSERT/UPDATE），配置缺失或迁移未应用时两类邮箱都返回通用 503，健康探针语义不变。
- worker 领取、租约恢复、重试和终态写回都受同一 3 次上限约束；当前实现对租约恢复的 attempts 1/2 以旧租约到期时间为基准加 30/120 秒，缺失租约时间用当前时间，attempts 3 直接终态；恢复不改写 attempts。写回要求领取时的 attempt 与有效租约，旧 worker 不得覆盖新领取。
- 同一重发事务会作废旧未消费验证码并取消其 `PENDING` 邮件作业；已进入 `RUNNING`/`DONE`、可能已被 SMTP 接受的旧邮件仅保留为残留记录，不能撤回。

### M1 A1 待确认事项

| 事项 | 当前实现默认 | 需要确认的原因 |
|---|---|---|
| 邮件错误码与 `jobs.last_error_code` 取值 | 内部字符串：`SMTP_TRANSIENT`、`SMTP_PERMANENT`、`SMTP_AUTH`、`SMTP_TRANSPORT`、`SMTP_UNKNOWN`、`EMAIL_ENVELOPE_INVALID`、`VERIFICATION_CODE_EXPIRED`、`VERIFICATION_CODE_HMAC_MISMATCH`、`SUPERSEDED_BY_NEW_CODE` 等 | 这些值不对外，但会影响运维告警与重试口径；尚未纳入错误码表 |
| 可信代理边界 | 只信任直连 socket，不读取 `X-Forwarded-For` | 接入 Caddy 或其他反向代理后，IP 限流会退化为代理 IP；需定义可信代理链 |
| 生产 SMTP 连接、认证与 TLS | 仅实现本地 MailHog 的明文 SMTP，未配置用户名/密码/TLS | 生产邮件服务和凭据来源未定；当前开发绑定不变 |
| 挑战清理保留期 | 本轮未接入清理调度；未来清理必须先排除 `PENDING`/`RUNNING` 邮件作业 | 迁移的级联删除会连同发件箱和作业一起删除；保留期与诊断需求未定 |

## 后续工程选项

| 事项 | 当前证据与决策边界 |
|---|---|
| 数据库驱动 | 已确认使用 pg 8.23.1 配 @types/pg 8.23.1（见 M0 第三批）；Kysely 接入时再核对驱动适配。 |
| 测试依赖 | 批次一报告 @swc/core 1.16.22 含 postinstall，与 §3.3 冲突。原测试栈选型保留，尚无安装脚本例外。引入前须解决规则冲突；允许 CI 执行脚本不能视为例外授权。 |
| 测试目录 | 新建 test/server/ 须按 §11.1 取得用户同意。 |

## M1 A2 认证与会话

- 用户确认锁定 `@node-rs/argon2@2.2.2` 和 `@nestjs/jwt@11.0.2`。前者用于 Argon2id（19 MiB、2 次迭代、并行度 1），后者用于签发和校验 JWT；依赖加入前核对完整锁定树及平台原生包。
- 访问令牌用独立环境密钥的 HS256，校验 `iss=loveday-api`、`aud=loveday-mobile`、`kid` 和有效期 15 分钟。刷新令牌为不可预测的不透明随机值，数据库保存哈希。PostgreSQL 为会话撤销的准确信息源。刷新保持首次签发起 30 天的绝对期限，轮换撤销旧令牌，检测到重放时撤销整个会话族。（该条目的 30 天绝对期限已被 2026-12-11 用户决策取代，现行规则见 M2 离线会话与整本文字缓存；原文保留作历史记录。）
- 登录按邮箱每 15 分钟最多 5 次失败、IP 每 15 分钟最多 30 次。注册和重置分别按各自端点计，每邮箱每小时 5 次、每 IP 每小时 20 次。刷新每会话族每分钟 10 次、每 IP 每分钟 60 次。`GET /me` 每用户每分钟 120 次。返回 `429` 时按契约携带 `Retry-After`。

- 用户确认仅在挑战仍有效、未消费、尝试未耗尽且邮箱与用途匹配时，输错验证码才扣减一次。进入验证码校验后，挑战过期、已消费、次数耗尽或邮箱、用途不匹配时统一返回 `INVALID_CODE`，保留原尝试计数。注册幂等重放仍按既有接口契约返回原 201 或相应的 409，且不扣次数。

## M1 A2 认证依赖与密钥

用户已确认仅新增 `@node-rs/argon2@2.2.2` 与 `@nestjs/jwt@11.0.2` 两个直接依赖。2026-12-06 在 `server/` 用 npm 11.16.0、Node 24.18.0 安装并核对最终锁文件；版本、许可、体积和元数据修改日期取自 npm registry 与 `server/package-lock.json`，体积为对应锁定版本的 `dist.unpackedSize`，不含传递依赖，不等于部署镜像增量。

| 直接依赖（锁定版本） | 用途及已有能力为何不足 | 许可；解压字节；元数据修改 | 兼容、原生与安全证据 |
|---|---|---|---|
| [@node-rs/argon2](https://registry.npmjs.org/%40node-rs%2Fargon2) 2.2.2 | 实现用户确认的 Argon2id 密码哈希与校验；Node 标准库没有 Argon2id，手写或使用弱哈希不满足基线 | MIT；44,841；2026-10-06 | Node ≥10；无 `preinstall`/`install`/`postinstall`；14 个可选平台包，Windows x64 包 610,115 字节、`.node` 609,280 字节；Node 24.18.0 下 CJS 加载并在 `m=19456,t=2,p=1` 下 hash/verify 成功 |
| [@nestjs/jwt](https://registry.npmjs.org/%40nestjs%2Fjwt) 11.0.2 | 签发和校验 HS256 访问令牌，接入 Nest 11 的 JWT 服务；手写 JWT 签名/验签不符合已选栈 | MIT；51,656；2026-11-13 | peer `@nestjs/common` ^8–^11，当前 11.2.12；依赖 `jsonwebtoken` 9.0.3 与 `@types/jsonwebtoken` 9.0.10；registry 元数据含 `prepare`，但锁定条目 `hasInstallScript=false`，npm 安装未执行；Node 24.18.0 下 CJS 加载并签发/校验 HS256、kid、iss、aud、900 秒成功 |

锁定树证据：`server/package-lock.json` 从 159 个 `packages` 键增至 190 个（含根），新增 31 个条目、移除 0 个、版本变化 0 个；新增条目许可为 MIT、ISC、BSD-3-Clause、Apache-2.0，无 GPL/AGPL；14 个可选包均为 `@node-rs/argon2` 平台包。全树 `hasInstallScript` 为 0，新增直接包无 `preinstall`/`install`/`postinstall`，仅 argon2 平台包带 `.node`，无 `binding.gyp`。`npm audit` 与 `npm audit --omit=dev` 均为 0 个已知漏洞；`npm ls --depth=0` 无 invalid/extraneous。该结果只覆盖 registry 漏洞库与本次静态/加载核对，不等于供应链或法律审查。

已确认并实现的参数：

- Argon2id：内存 19 MiB（`memoryCost=19456` KiB）、迭代 2 次、并行度 1；注册和重置使用同一参数，登录对不存在账号执行一次同参数 dummy 校验以减小时间差。
- 访问令牌：HS256；独立环境密钥 `ACCESS_TOKEN_KEY_BASE64`（32 字节 base64）；`kid=loveday-access-v1`；`iss=loveday-api`；`aud=loveday-mobile`；有效期 900 秒；声明含 `sub` 用户 UUID 与 `sid` 会话 UUID。校验严格限定算法与 kid，并校验 iss、aud、过期时间。
- 刷新凭据：32 字节随机值的 base64url，数据库只保存 SHA-256 哈希；首次 30 天绝对期限，轮换继承且不延长；旧凭据重放撤销整个 family 并提交后返回 `INVALID_REFRESH_TOKEN`。（该条目的绝对期限已被 2026-12-11 用户决策取代，现行规则见 M2 离线会话与整本文字缓存；原文保留作历史记录。）
- 注册重放：独立环境密钥 `REGISTRATION_REPLAY_KEY_BASE64`（32 字节 base64）；HKDF-SHA256 派生请求 HMAC 与 AES-256-GCM 响应加密子密钥；`registration_idempotency` 只保存 32 字节请求摘要、认证加密的 TokenPair 信封、会话关联、挑战到期与创建时间。
- 限流：注册与重置各按邮箱 5 次/小时、IP 20 次/小时；登录按邮箱 5 次失败/15 分钟、IP 30 次失败/15 分钟；刷新按 family 10 次/分钟、IP 60 次/分钟；`GET /me` 按用户 120 次/分钟。Redis 键使用 `RATE_LIMIT_HMAC_KEY_BASE64` 派生，不写明文邮箱、IP、family 或用户 ID。登录失败计数以每次尝试的唯一令牌在单个 Lua 中原子预占邮箱/IP 两槽，成功登录只释放本次预占，已累计失败保留；窗口按令牌到期时间清理，满额且 TTL=0 时不重置完整窗口。

本轮未改 `schema.sql`、已审核迁移、`openapi.yaml` 或错误码表，未引入其他直接依赖。A2 支持基线为当前 M0 收口后的 `schema.sql`（含版本列与 `registration_idempotency`）再应用 A1 邮件发件箱迁移；M0 收口前旧库升级不在支持范围。共享开发库与生产未应用。待确认/边界：

| 事项 | 当前实现与边界 |
|---|---|
| 登录失败计数 | 用户确认成功登录保留此前累计的失败次数，15 分钟窗口到期后重新计数；实现以每次尝试唯一令牌原子预占，成功仅释放本次预占。 |
| 密钥轮换 | 访问令牌、注册重放和刷新会话均使用单套现用密钥/哈希；本轮不加双钥或在线轮换。轮换前需使旧访问令牌、刷新会话和重放记录自然过期。 |
| 平台范围 | 只在 Windows x64、Node 24.18.0 实际加载原生 argon2 包；Linux/macOS 依赖可选预编译包，未在本轮运行。 |
| 共享数据库 | 未连接、未迁移、未执行 HTTP；2026-12-06 的并发修复已在一次性隔离库按当前 `schema.sql` 与 A1 迁移完成定向验收，详见[交付](DELIVERY.md#m1-a2-并发修复与隔离验收2026-12-06)。 |

## M1 B1 Android 认证接入前置与依赖候选

2026-12-07 在 `dev-3` 承接已推送的 `9287b5e`，只做 Android 静态配置、工具与依赖候选核对、B1 拆分；未接入 Flutter 网络代码，未改 `mobile/pubspec.yaml` 或 `mobile/pubspec.lock`，未安装依赖或 APK，未启动服务、数据库、Redis、MailHog，未发 HTTP/SMTP，未迁移，未暂存、提交或推送。

### 本机工具基线（只读核对）

| 项 | 结果 |
|---|---|
| Flutter | 3.50.1 stable，framework `ae9b586f34`，2026-11-18 |
| Dart | 3.14.0，DevTools 2.61.0 |
| Android SDK | `D:\softWare\android-sdk`；platform android-36，build-tools 36.0.0 |
| JDK | Temurin 21.0.12.1，`D:\softWare\jdk21` |
| Gradle | wrapper 分发 9.5.0 缓存存在；项目未检入 `gradlew`/wrapper JAR，Flutter 3.50.1 的 `gradle_utils.dart` 会在构建时从 SDK 缓存注入 |
| 设备 | 单台 USB Android 16/API 36 arm64；序列号不记录；`com.loveday.loveday` 未安装 |
| 配置 | 机器 PATH 与 `mobile/android/local.properties` 未配置；本轮只在进程内设置 `JAVA_HOME`、`ANDROID_HOME`、`ANDROID_SDK_ROOT` 核对，未改全局配置 |
| 本机 pub 缓存 | 未发现这四个候选的已安装副本；版本、环境与依赖直接取 pub.dev API 和对应版本归档 |

`flutter doctor -v` 在未设置进程环境时报告无法定位 Android SDK；设置上述进程环境后 Android toolchain 通过，Android SDK 36.0.0、platform android-36、build-tools 36.0.0、许可已接受，JDK 21 由 `JAVA_HOME` 指定。

### B1 已确认范围

用户已确认：登录后使用最小账号页（显示当前账号、可退出登录）；认证界面用暖白背景、`#7566D8` 紫色主色和系统字体；最终用已通过 USB 授权的 Android 真机 ADB 做最小验收。B1 含发码、注册即登录、登录、刷新、登出、密码重置和最小账号页，不含个人日记本、日历、媒体、drift、workmanager 或 iOS。精确暖白/墨色 token 仍未定，按 [CLIENT.md](CLIENT.md) 的对比度与 48dp 约束实现。

### Android 网络与备份决策

- 主 Manifest 加 `INTERNET`，`android:allowBackup="false"`；不改 applicationId `com.loveday.loveday`、debug 签名、minSdk 26、compileSdk/targetSdk 36。
- 仅 debug source set 加 `android:networkSecurityConfig="@xml/network_security_config"`；`base-config cleartextTrafficPermitted="false"`，只有 `127.0.0.1` 的 domain-config 允许明文。未设置 `android:usesCleartextTraffic`，未改 profile/release。
- release 继续使用 targetSdk 36 的默认 HTTPS-only；debug 可通过 `adb reverse` 使用 `http://127.0.0.1:<port>`。
- `allowBackup=false` 已关闭云备份；Android 12+ 设备到设备迁移是否仍复制应用数据未验证，`dataExtractionRules` 未加，留待 release 安全门禁确认。
- 本轮未执行 Manifest 合并、`aapt2` 编译或 Gradle 构建；只做 XML 解析与 diff 静态检查。

### API URL 注入

- 下一切片统一读取编译期常量 `LOVEDAY_API_BASE_URL`，通过 `--dart-define=LOVEDAY_API_BASE_URL=...` 注入；该值只含 scheme/host/port，不含 `/api/v1` 或查询串，请求路径统一加 `/api/v1`。不在代码中写死真实环境地址或凭据。
- debug 真机回环示例：`--dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:3000`；服务端当前监听 3000，配合 `adb reverse tcp:3000 tcp:3000`。正式构建必须使用 `https://`，具体域名待部署确定。
- 解析时校验绝对 URI、无 userinfo/query/fragment；release 拒绝非 HTTPS；debug 仅允许 HTTPS 或 host 恰为 `127.0.0.1` 的 HTTP。缺省值不指向生产；下一切片实现时再明确缺省或启动失败策略。
- `--dart-define` 的值会编入 APK，只放非敏感地址，不放 token、账号或密钥。

### B1 直接依赖候选（核对于 2026-12-07；同日后续获批并安装）

当前 `mobile/pubspec.yaml` 的运行时依赖只有 Flutter SDK、`material_ui ^1.1.0` 和 `cupertino_icons ^1.0.8`；四个候选均未在工程或本机 pub 缓存中，drift/workmanager 不在 B1。版本、环境和依赖取自 pub.dev API 与对应版本归档的 `pubspec.yaml`；归档字节为 pub 包压缩归档大小，不含传递依赖，不等于安装后体积或 APK 增量。许可取自归档 `LICENSE`。安全查询为 OSV Pub 生态，只覆盖该库已知漏洞，不等同完整供应链审查。

| 候选（精确版本） | 用途与现有能力缺口 | 许可；归档字节；发布 | 兼容与构建影响 | 安全与运行注意 |
|---|---|---|---|---|
| [flutter_riverpod](https://pub.dev/packages/flutter_riverpod) 3.5.0 | 为认证状态、会话恢复和依赖注入提供可测试的状态容器；Flutter SDK 自带 `StatefulWidget`/`InheritedWidget` 能做局部状态，但没有项目选定的异步缓存、自动释放和依赖覆盖模型 | MIT；60,613；2026-11-06 | Dart `^3.12.0`、Flutter `>=3.0.0`，当前 3.14.0/3.50.1 满足；纯 Dart；新增 `riverpod`、`state_notifier` 等传递包；声明 `flutter_test` 为运行时依赖，会进入解析图，release tree-shaking 未测；依赖 `material_ui ^1.0.0`，当前锁 1.12.0 满足 | 状态容器可能持有 token 或账号信息，必须限制日志与调试输出；OSV 无已知通告 |
| [dio](https://pub.dev/packages/dio) 5.11.1 | 提供 HTTP 客户端、超时、拦截器、取消和统一错误映射；Dart SDK `HttpClient` 或 `package:http` 只能覆盖基础请求，拦截器、单飞刷新和错误码映射需自建 | MIT；131,286；2026-09-04 | Dart `>=2.18.0 <4.0.0`，当前满足；纯 Dart；新增 `dio_web_adapter`、`http_parser`、`mime` 等传递包；无原生模块 | 历史通告 GHSA-9324-jv53-9cc8（CRLF 注入）只影响 `<5.0.0`，候选不受影响；拦截器不得记录 Authorization、完整响应体或签名 URL；OSV 无其他已知通告 |
| [go_router](https://pub.dev/packages/go_router) 18.1.5 | 提供声明式路由、登录态 redirect 和页面栈恢复；Flutter Navigator 1.0/2.0 可直接用，但登录守卫、重定向和返回栈需手写 | BSD-3-Clause；341,944；2026-11-30 | Dart `^3.12.0`、Flutter `>=3.44.0`，当前满足；纯 Dart；新增 `logging` 等传递包；依赖 `material_ui ^1.0.0`、`cupertino_ui ^1.0.0`，当前锁 1.12.0/1.1.7 满足 | 不要把 token 或验证码放进 URL/路由参数；OSV 无已知通告 |
| [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage) 11.2.0 | 使用 Android Keystore 后端保存刷新凭据和注册幂等元数据；Flutter SDK 没有安全存储，`SharedPreferences` 是明文，直接写 Keystore 平台通道需自建加密与迁移 | BSD-3-Clause；385,215；2026-09-16 | Dart `>=3.8.0 <4.0.0`、Flutter `>=3.19.0`，当前满足；Android 插件实际 `minSdk 24`（README 写 23，当前工程 26）、Java 17；新增 `flutter_secure_storage_*` 联邦包与 `com.google.crypto.tink:tink-android:1.23.0`（Apache-2.0，jar 3,320,451 字节）及 AndroidX/Gson 等依赖；release R8/混淆兼容未验证 | 默认 `AndroidOptions()` 为 Keystore + RSA OAEP + AES-GCM；`resetOnError=true` 会在密钥失效或数据损坏时清空数据，应视为登出并重新登录；备份/恢复或 Keystore 失效后密文可能不可解，不能把“读不到”当崩溃；不存密码；B1 不启用生物识别；OSV 无已知通告 |

Tink 1.23.0 的 POM 直接传递依赖为 `androidx.annotation:annotation-jvm:1.8.2`、`com.google.code.findbugs:jsr305:3.0.2`、`com.google.code.gson:gson:2.13.2`、`com.google.errorprone:error_prone_annotations:2.41.0`；这些传递包未逐项做许可、漏洞与安装脚本审计。

状态说明：`riverpod`、`dio`、`go_router` 属于已确认客户端栈，但精确版本与锁文件变更仍按 [AGENTS.md §3](../../AGENTS.md) 需要用户确认；`flutter_secure_storage` 不在现有已确认栈中，是新增候选，必须单独获得用户批准。Orca 的通用自动答复不构成新增依赖授权。该表记录前置切片当时的只读核对；用户随后批准了四个精确版本，安装、锁定树、构建和会话策略见本节下方“M1 B1 Android 认证依赖与会话策略”。

### B1 依赖与真机验收授权

用户已批准精确锁定 flutter_riverpod 3.5.0、dio 5.11.1、go_router 18.1.5 和 flutter_secure_storage 11.2.0，并更新 pubspec.yaml 和锁文件。

用户已批准约 30–45 分钟的 USB 真机隔离联调，使用一次性 PostgreSQL、Redis、MailHog、合成账号与本机回环 API。重开 App 验证会话刷新，无需额外等待 15 分钟。完整执行与结果记录在 DELIVERY.md。

## M1 B1 Android 认证依赖与会话策略

2026-12-07 在 `dev-3` 承接 `9287b5e` 与两份未提交前置切片（Android Manifest/调试网络配置、`AppConfig`/认证响应模型）实施 B1。按用户批准只新增四个直接依赖并精确锁定：`flutter_riverpod 3.5.0`（MIT）、`dio 5.11.1`（MIT）、`go_router 18.1.5`（BSD-3-Clause）、`flutter_secure_storage 11.2.0`（BSD-3-Clause）；未引入 drift、workmanager、测试工具或额外插件，未升级其他直接依赖。

锁定树证据：`mobile/pubspec.lock` 从 32 个包条目增至 76 个（含根条目之外的直接与传递包），新增 44 个、移除 0 个、既有版本变化 0 个；`sdks` 仍为 Dart `>=3.14.0 <4.0.0`、Flutter `>=3.47.0`。新增传递包许可为 BSD、MIT 或 Apache-2.0，未发现 GPL/AGPL；`flutter_web_plugins` 为 Flutter SDK 包。Pub 依赖不含 `preinstall`/`install`/`postinstall` 安装脚本。对 43 个新增宿主包按锁定版本查询 OSV，均为 0 个已知通告；`dio 5.11.1` 不带历史 CRLF 注入通告的受影响范围。`flutter_secure_storage` 的 Android 实现带 `com.google.crypto.tink:tink-android:1.23.0`（Apache-2.0，JAR 3,320,451 字节；OSV 0），其 AndroidX/Gson/jsr305/error-prone 传递包由 Gradle 解析，未逐项做完整法律或供应链审查。该结果只覆盖 registry/OSV 漏洞库与本次锁定版本，不等于完整安全审计。

Android 原生构建风险：`flutter_secure_storage` 的 Windows 联邦实现依赖 `path_provider`，后者在 Android 解析出 `path_provider_android 2.3.1`，并带入 `jni 1.2.1` 与 `jni_flutter 1.1.0`；`.flutter-plugins-dependencies` 将 `jni`/`jni_flutter` 标记为 `native_build=true`，`jni` 的 Android Gradle 使用 CMake。构建前 SDK 已装 NDK `28.2.13676358`，但没有 CMake 组件。执行会话未收到单独授权，仅收到 Orca 的自动提示，`flutter build apk` 由 AGP 自动安装 `CMake 3.22.1`（安装到 `D:\softWare\android-sdk\cmake\3.22.1`），未改 Gradle 版本或已批准依赖。该选择需在 B2/发布前复核。最终 debug APK 同时包含 `lib/arm64-v8a/libdartjni.so`、`lib/armeabi-v7a/libdartjni.so` 与 `lib/x86_64/libdartjni.so`，即使构建参数为 `--target-platform android-arm64`；release R8/裁剪和 APK 体积尚未验证。 用户在对话中明确允许此次官方 SDK 安装。PM 已发送授权，Orca 回报执行会话结束前未收到该消息。

B1 会话策略（已实现）：

- access token 只保存在 `AuthController` 内存；refresh token、轮换标记和注册幂等元数据写入 `flutter_secure_storage` 的单个记录 `loveday.session.v1`。记录不保存密码、验证码、完整邮箱或 access token；Android 使用默认 Keystore + AES-GCM，`resetOnError=true`。
- 每次刷新前先写入 `rotationPending` 标记，成功后在同一记录保存新 refresh 并清除标记。刷新网络结果不确定、超时或非 429/503 的服务异常时结束本机会话并要求重新登录，不使用旧 refresh 自动重试；若进程在标记写入后中断，下次启动也不自动使用该 refresh。429/503 视为服务端未轮换，保留 refresh、清除标记并按 `Retry-After` 显示延后重试，不自动循环。
- 同一会话同一时刻只有一个刷新 Future，其他受保护请求等待同一结果；每个受保护请求最多重放一次。晚到的旧 access 401 与当前 access 不同时，直接用当前凭据重放一次，不再发起刷新；重放后仍 401 才遣散会话。
- 会话代号（epoch）用于丢弃登出、重置、重新登录或刷新后的迟到结果；安全存储的读改写通过串行队列执行。刷新或登录写入后发现代号已变化时，仅当记录中的 refresh 仍等于刚写入的值才删除，避免迟到写入在登出后恢复旧会话，也避免误删新登录凭据。
- 服务端登出使用当前 access token 对应的 sid；成功或返回 401 后清除本地安全存储并回到登录。网络、429、5xx 时保留会话并显示可重试错误，不宣称服务端已撤销；用户可重试。没有网络证据时不清空本地会话是本次选择的取舍，B2 可复核。
- 注册幂等键由 `Random.secure()` 生成 24 字节并 base64url 编码为 32 字符，成功后与 challengeId 一起保存；同一挑战的重试复用该键，`EMAIL_TAKEN` 或 `IDEMPOTENCY_CONFLICT` 时清除，成功登录后清除；不保存密码或验证码。

## M2-1 个人本

- 新账号在注册事务内插入唯一 `PERSONAL` 本；UUID v4 由 Node 生成，`version=1`，`ACTIVE`，沿用 `owner_user_id UNIQUE`。注册重放沿用既有 `challengeId` + `Idempotency-Key` 路径，不产生第二本。
- 已有有效账号通过 node-pg-migrate 的 JS 迁移补建；只处理 `deletion_requested_at IS NULL` 且无 owner 个人本的用户，参数化插入应用生成 UUID，`ON CONFLICT (owner_user_id) DO NOTHING` 吸收重复与并发。不更新已有本；回滚不删除本或日记。部署顺序为切换到新版注册或暂停旧注册后再补建。
- 列表排序采用个人本、活跃情侣本、已归档情侣本，再按 `createdAt`/`id` 升序。游标为 HMAC 校验的不透明值并绑定当前用户；签名子密钥由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF 派生，不新增环境变量或依赖。跨用户或无效游标使用既有 `INVALID_CURSOR`。
- `GET /notebooks` 复用 `GET /me` 的同类读阈值 120 次/分钟/用户，但使用独立 Redis 桶；不改变 `GET /me` 预算。未新增错误码、DTO 字段、依赖或数据库扩展。

## M2-2 只读日记与月历

- 本切片仅开放个人 `PERSONAL` 本的文字日记读取；情侣本、媒体、创建/编辑/删除/恢复后置。归属和可读性在 SQL 内按 notebook 所有者、entry 作者和未删除状态判断，不可读统一 404。
- `record_date` 在 Kysely 中按 `YYYY-MM-DD` 字符串建模，读写边界使用 SQL `date`；响应用 `to_char`，不使用本地时区 `Date`。日期入参校验真实日历日期并排除 `0000`，`from <= to`；月份按 `YYYY-MM` 校验。
- 列表摘要的 `bodyPreview` 由 SQL `left(body,200)` 生成，`media` 固定为空数组。`q` 使用参数化 `strpos(lower(...), lower(...))`，`%`/`_` 不解释为通配。
- 游标沿用 M2-1 的 HMAC + HKDF 子密钥模式，绑定用户、notebook、筛选、查询类型和位置；活跃列表按 `record_date`+ID，最近删除按 UTC 六位微秒 `deleted_at`+ID。过滤变化统一 `INVALID_CURSOR`。
- 最近删除仅返回 `purge_after > now()` 的本人墓碑，按 `deleted_at`、ID 降序；30 天到期恢复拒绝和物理清理仍按后续切片。写入端点留给接续切片。

## M2-2 日记写入幂等保留期

用户确认成功写入的幂等结果保留 30 天，覆盖离线重试。仍有访问资格时，同用户同幂等键与同一请求重放原结果。超过 30 天的未确认写入，客户端先核对结果，不自动换新幂等键重发。前台离线流程的客户端接入由 M2-4 交付。

## M2-2 文字日记写入

- 本切片只开放个人 `PERSONAL` 本文字日记的创建、编辑、软删除和恢复；情侣本、媒体、附件、账户删除联动和物理清理后置。写事务内按当前用户、notebook 所有者、`kind='PERSONAL'`、未归档和 entry 作者判断，失效或他人资源统一 404。
- 严格 DTO：`EntryCreate`/`EntryUpdate` 拒绝未知字段；标题必填但允许空串，最长 120；正文必填、最长 20000、必须含非空白文字并按原样保存不 trim；`recordDate` 用 `YYYY-MM-DD` 写入 SQL `date`；`mediaIds` 为最多 20 个唯一 UUID；ID 由 Node `randomUUID()` 生成。文字阶段 `mediaIds`/`permanentDeleteMediaIds` 非空返回 409 `MEDIA_NOT_READY`，单独 `confirmationToken` 返回 409 `CONFIRMATION_INVALID`，不静默忽略、不写 `entry_media`。（历史文字阶段规则；已由文末“2026-12-16 日记媒体绑定与显式替换”取代。）
- 编辑按 `version` 校验，成功 `version+1`；墓碑、他人、未知资源 404；旧版本 409 `VERSION_CONFLICT`。删除在单事务内一条更新写 `deleted_at=now()`、`purge_after=now()+interval '30 days'`、`version+1` 和 `updated_at`，保留全部数据，不做物理删除。恢复要求作者、`deleted_at IS NOT NULL`、`purge_after > now()` 且版本一致；未删除 409 `ENTRY_NOT_DELETED`，`purge_after <= now()` 410 `PURGE_EXPIRED`，旧版本 409 `VERSION_CONFLICT`；30 天边界统一用数据库 `now()` 与 `>`/`<=`。
- 幂等复用现有 `idempotency_keys` 表与 `(user_id,key)` 主键，不新增表、迁移或依赖。指纹为 HMAC-SHA256，输入为规范化的操作、目标、版本和实际内容；子密钥由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-entry-idempotency:v1` 派生。业务写入、响应快照和幂等记录在同一事务完成；同键先取事务级 PostgreSQL advisory lock 再 `SELECT ... FOR UPDATE`，同键并发只写一次、只递增一次版本；失败回滚，不保留幂等记录或半成品。
- 30 天内同键同请求重放原状态与响应（201/200/204 及响应体），不同请求 409 `IDEMPOTENCY_CONFLICT`；重放前仍校验当前作者与个人本访问资格，但不以当前版本、墓碑或到期状态拒绝原操作已产生的结果。成功结果保留 30 天（用户确认），`expires_at=now()+interval '30 days'`；超过后记录逻辑过期，下一次同键请求替换该行。物理清理和批量删除留给后续清理作业，本轮不新增作业。
- 日志只记录用户、日记、操作和是否重放；不记录正文、标题、查询词、幂等键、请求摘要、响应快照、凭据或邮箱。未改 `schema.sql`、`openapi.yaml`、错误码表、迁移或依赖。

## M2 离线会话与整本文字缓存（2026-12-11 用户确认）

用户于 2026-12-11 明确批准完整离线方案，并覆盖此前“refresh token 30 天绝对期限、轮换不延长”的规则。现行规则如下，旧规则只保留为历史记录：

- 会话：refresh token 有效期 30×24h，从最近一次成功在线会话验证的服务端 `now()` 滚动计算。注册、密码登录的初次签发与每次成功 refresh 轮换都产生新的 30 天到期时间；轮换沿用同一 `family_id`，撤销旧令牌，检测到旧凭据重放时撤销整个 family。事务先拒绝 `expires_at <= now` 和已撤销/已轮换的凭据，再执行轮换；过期行不续期、不复活。Access token 仍为 15 分钟，原限流与 TokenPair 形状不变。
- 兼容：`sessions.expires_at` 是有效性的唯一权威；旧列 `absolute_expires_at` 与 `expires_at` 同写同一服务端到期时间，只用于兼容旧行、旧服务版本与回滚。旧行在 `expires_at` 到期前正常验证和续期，到期后统一拒绝。无服务端表结构迁移，只更新基线 DDL 中过时的绝对期限说明。
- 离线：客户端连续 30 天未通过服务端会话验证仍可本地查看和编辑；恢复联网并由服务器确认会话过期后要求重新登录，重新登录前保留本地数据和待同步改动。客户端实现由 mobile 工作流与 PM 文档维护。
- 整本下载：新增 `GET /api/v1/entries/offline`，必传 `notebookId` UUID，`limit` 默认 25、范围 1–50；按不可变 `entries.id ASC` keyset 分页。游标沿用现有不透明 HMAC 签名格式，绑定账户、notebook、offline 查询类型和位置；个人本归属、作者、未删除过滤与 entries 限流复用。200 固定返回 `{items:[{id,notebookId,recordDate,title,body,version,createdAt,updatedAt,isAuthor}],nextCursor:string|null}`，不含附件数据。跨账户不可读返回 404，跨账户/跨本/跨模式或无效游标返回 400 `INVALID_CURSOR`，墓碑不可读取或下载。
- 契约：同步更新 `openapi.yaml`、`contracts/error-codes.yaml`、`API.md`、`ARCHITECTURE.md` 与本文件；不新增错误码，不破坏现有公开端点。

## M2-4 已确认的依赖、草稿保留与离线边界（2026-12-09）

用户随后明确批准下述四个依赖版本及草稿加密、保留、账号隔离和离线恢复规则，并指示开始实施、执行 USB 真机最小验证。原准备任务仍按其只读范围执行，未安装或构建。使用已解析的 sqlite3 3.9.3 作为传递依赖，通过官方 SQLite3MultipleCiphers 原生资产完成加密，不新加直接版本钉或镜像。

- 环境：Dart `3.14.0`、Flutter `3.50.1`、Android `minSdk 26`/`compileSdk 36`/AGP `9.3.1`，候选 SDK 约束均满足。只读核对结论：该组合在版本、许可和解析层面可行，按用户已批准的组合实施；首次构建的 GitHub 下载与 `sqlite3 3.9.3` 发布仅 3 天是主要风险。
- 候选直接依赖：`drift 2.35.4`、`path_provider 2.1.6`；开发依赖：`drift_dev 2.35.3`、`build_runner 2.16.2`。使用 `drift/native` 的 `NativeDatabase.createInBackground`，复用现有 `flutter_secure_storage` 与 Dart；不引入 `drift_flutter`、`sqlite3_flutter_libs`、`workmanager`。
- 只读解析：在 `.tmp` 的临时 pubspec/lock 副本执行 `dart pub get --dry-run`，结果为 36 个新增包 + `path_provider` 由传递改直接，既有版本不变；解出 `sqlite3 3.9.3`、`build 4.0.11`、`build_config 1.3.3`、`analyzer 14.7.0`、`source_gen 4.3.1`、`native_toolchain_c 0.19.6`。未安装到工程、未改 `mobile/pubspec.yaml` 或 `pubspec.lock`。
- 原生候选：应用根 `hooks.user_defines.sqlite3.source: sqlite3mc`，由 `sqlite3 3.9.3` 的 build hook 下载预编译 SQLite3MultipleCiphers（包 changelog 记录 3.9.2 更新到 2.7.0，3.9.3 未声明再次更新）；Android arm64 库约 2.09 MB（SHA-256 `a50c9218cfae18d6e182c485e9cdc3c2f932ae6ff3d508bd4578d432c23f6e89`），默认不编译 C，但首次构建依赖 GitHub Releases 网络；内网镜像/自定义 source 需另行批准。
- 加密实现：按 API origin 和账号分库。每库使用随机 32 字节密钥，存独立 `flutter_secure_storage` 命名空间（`storageNamespace: loveday.drafts.v1`、`resetOnError: false`），与 `loveday.session.v1` 分开。SQLite3MC 2.7.1 真机资产支持 `PRAGMA cipher`，`PRAGMA cipher_version` 无返回行。打开时以 `PRAGMA cipher` 为探针，固定 `chacha20`，检查密钥后的活动 cipher 和加密文件头；缺失后端或密钥时失败关闭，保留原文件供处理。
- 草稿规则：未同步草稿不因 30 天服务器幂等窗口到期、退出登录、账号切换、升级或后台清理而删除；显式退出/401/撤销后锁定，仅同账号重新登录解锁；其他账号不能读取或发送。未显式退出的断网冷启动可打开上次账号的本地草稿，但不把本地状态当服务端鉴权。
- 同步规则：回网且服务器会话有效后，前台按顺序单飞提交，复用原幂等键；成功确认后删除对应草稿/待同步项。30 天内同键重试；超过 30 天的未确认写入先核对结果，不自动换键重发。版本冲突保留用户输入；404/410/409 不自动删除草稿；手动删除草稿必须用户二次确认。仅文字，不加附件、后台任务或跨端同步。
- 许可与漏洞：`drift`/`drift_dev`/`sqlite3`/SQLite3MultipleCiphers 为 MIT，`build_runner`/`path_provider` 为 BSD-3-Clause；OSV 对直接依赖及关键传递包查询无已知通告，不等同完整 CVE/供应链审计。证据、命令、原生体积与 USB 方案见[交付](DELIVERY.md#m2-4-只读准备依赖加密草稿与离线边界2026-12-09)。
- 未执行：未安装或锁定依赖、未改源码或设置、未构建/安装 APK、未操作手机、未向 LoveDay API 发请求、未启动容器或服务、未迁移、未跑测试、未暂存/提交/推送。

### M2-4 第一切片实施（2026-12-09）

- 已按批准精确安装四个直接依赖；36 个新增包、0 个既有版本变化；`sqlite3 3.9.3` 仍为传递解析，`hooks.user_defines.sqlite3.source: sqlite3mc` 已写入 `mobile/pubspec.yaml`。本轮未触发 `sqlite3` 原生 hook 下载。
- 文件命名采用随机 `fileId` + `flutter_secure_storage` 索引，而非准备建议的账号 SHA-256 截断；原因是避免新增直接 `crypto` 依赖、降低文件名可关联性，并在索引丢失或存在未登记文件时失败关闭。该选择待独立审核确认。
- 数据库 schema v1、状态枚举、事务规则和 `confirmSynced` 的版本匹配语义见 `DELIVERY.md` 的“M2-4 第一切片：加密草稿库与持久化待同步状态”小节；未执行 Android/USB/加密运行时断言，未提交。

## M3-1 情侣本邀请、接受与归档（2026-12-12 用户确认）

用户已确认本批使用固定 24 小时邀请有效期、按 UUID 升序锁双方账号、实施后隔离验证和独立复核。实现复用基线已有的 `couple_invitations`、`notebooks`、`notebook_members` 与 `idempotency_keys`，不新增迁移、表或依赖。

- 邀请：32 字节密码学随机 base64url 邀请码；数据库只保存由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-couple-invitation-code:v1` 派生子密钥计算的 HMAC-SHA256。`created_at` 与 `expires_at` 由同一条插入的数据库 `now()` 生成，`expires_at=now()+24h`，接受不延长。新邀请使用新幂等键；同键同请求重放原 201 快照，即使邀请已到期也返回原邀请码和原 `expiresAt`。
- 接受：READ COMMITTED 单事务。锁顺序为事务级幂等 advisory lock、按 UUID 升序的两行 `users`、邀请行。取得用户锁后重新读取并锁邀请，使用锁后 `clock_timestamp()` 以 `<=` 复核截止边界；再核对两账号 `deletion_requested_at IS NULL` 和双方均无 `kind='COUPLE'` 且 `archived_at IS NULL` 的成员本。有效邀请因任一方活跃返回统一 409 `ACTIVE_COUPLE_NOTEBOOK_EXISTS`，不泄露哪一方、不写消费时间。通过后原子提交 `consumed_at`、新情侣本和两条成员；失败全回滚。不存在、过期、已消费、自邀或账号不可用统一 404。
- 归档：先读取目标情侣本成员并要求当前用户为成员且恰为两人；按与接受相同的 UUID 升序锁两名用户，再锁目标本并重新检查成员、状态和版本。版本落后或超前返回 409 `VERSION_CONFLICT`；已归档且版本一致返回现状；首次归档只递增一次版本并保留成员。归档重放仍检查成员可访问；接受和归档都不改变个人本。
- 幂等与隐私：三端点复用 `(user_id,key)` 主键和成功结果 30 天保留，并与日记写共用 `entry-write:v1:${userId}:${key}` 事务级 advisory lock。请求指纹使用独立域 `loveday-couple-idempotency:v1`；响应快照使用 `loveday-couple-idempotency-response:v1` 派生的 AES-256-GCM 子密钥加密，AAD 绑定版本、用户、幂等键和请求摘要，不把邀请码或响应明文落库。日志不记录邀请码、哈希、幂等键、请求摘要、快照或凭证。
- 限流：新增独立 120 次/分钟/用户 Redis 桶，三端点共用；429 带至少 1 秒 `Retry-After`。未改现有日记、列表和 `GET /me` 桶。
- 状态：2026-12-12 在一次性隔离 PostgreSQL 16/Redis 7 完成 97 项定向断言，类型检查与构建退出 0；独立复核、共享环境部署和 Android 接入尚未进行。本记录不表示独立复核已通过。

## M3-2 情侣文字日记读写（2026-12-12）

用户已确认本批扩展现有 `entries` 与 `calendar` 读写，不新增表、迁移或依赖。`PERSONAL` 本保持仅所有者读写，`GET /entries/offline` 仍只读本人个人本；`COUPLE` 本按 `notebook_members` 成员资格读取，活跃本成员可写，归档本成员只读。列表、详情和月历共享双方日记；作者昵称与 `isAuthor` 按请求人计算。编辑、软删除、恢复仅限作者，最近删除只列本人作者且所在本可写可恢复的条目；非成员、非作者、不可写本写入统一 404。

写入锁顺序确定为：事务级幂等 advisory lock → 目标 `notebooks` 行 `FOR UPDATE` → 写资格/归档状态复核（编辑类还包括作者复核）→ 幂等快照读取或业务更新。M3-1 归档的锁顺序为幂等 advisory lock → 按 UUID 升序锁两名用户 → 目标本行，因此归档与日记写在同一本行上串行。权限复核在幂等快照读取之前执行，归档或失去写资格后不重放旧结果；原写入造成的版本递增或墓碑状态不阻止同键重放。游标继续绑定用户、目标本、查询类型和过滤条件，账号切换、跨本和重新绑定后的新本不能复用。

2026-12-12 在一次性隔离 PostgreSQL 16/Redis 7 用三个合成账号完成定向断言，`npm run typecheck` 与 `npm run build` 退出 0；共享环境、真实部署、Android 和独立复核尚未进行。本条不表示独立复核已通过。

## M4 已确认范围与规则（2026-12-12）

用户确认按媒体契约与数据基础、预留上传、上传确认与管理、图片处理、日记关联、Android 图片、草稿断网恢复、音视频、普通文件、附件回收站、语音转正文、阶段收口的顺序推进。M4-3 技术验收通过，流程偏差见 DELIVERY。当前实施 M4-4。下列规则是后续实现的依据，不代表功能已上线。

**M4-4 用户确认的十项决定**

1. JPEG、PNG、WebP 保持原格式。带透明通道的 HEIC、HEIF 转 PNG，保留透明度。其余 HEIC、HEIF 转质量 92 的 JPEG。正式图片与缩略图均保留透明效果。（2026-12-13 补充：不带透明通道的 HEIC、HEIF 宽或高超过 65500 像素时改转 PNG；原条目保留作历史记录，现行规则见下方补充确认。）
2. 纠正方向后保留原始分辨率，清除敏感元数据。JPEG 重编码质量 92。
3. 只支持静态图片，拒绝动态 WebP、APNG 等多帧内容。
4. 解码最多 1 亿像素，上传上限仍为 20 MiB。（2026-12-16 已调整为总像素最多 40,000,000；见本文件末尾“2026-12-16 图片总像素上限调整”。）
5. 临时故障最多执行 5 次，退避 30、120、600、1800 秒。格式错误直接失败。
6. 缩略图单独有限重试，最终失败不影响正式图片下载。
7. 下载签名独立按账号每分钟限流 120 次，下载链接有效 300 秒。
8. 独立图片处理身份读隔离区、写正式图片及缩略图，上传、下载和清理身份权限隔离。
9. 从未绑定的图片首次 READY 满 7 天即停止下载、绑定并退出日常配额，后台清理。
10. 本阶段清理处理流程中已知的残留对象，全量孤立对象巡检单独安排。

**M4-4 补充确认**

- 允许使用官方基础镜像与发行版软件源，建立独立图片处理 Docker 镜像，安装 ImageMagick 7、libheif、WebP 编解码组件。仅用于本机隔离验证，不修改共享或生产环境。
- 允许新增一条可回滚的增量迁移，扩展 jobs 类型与关联约束，新增 THUMBNAIL_MEDIA、CLEANUP_QUARANTINE 两类独立重试任务，保留现有五种任务。历史迁移和 media 表不变，仅在阶段末隔离库执行。
- 缩略图 WebP 质量 85，最多执行 3 次，重试前分别等待 30、120 秒。耗尽后正式图片仍可下载。
- 实际内容校验最终失败时释放配额，清理对象，保留 FAILED 与安全错误码供上传人查询。仅用户取消后转入删除流程。
- 用户确认图片宽、高各不超过 100000 像素，仍须满足总像素不超过 100000000、原件不超过 20 MiB。正式图片编码后最多 128 MiB（134217728 字节），等额允许。超出时保留 FAILED，使用 OUTPUT_TOO_LARGE 提示用户缩小图片后重新上传。不得为满足上限丢弃透明度、改用不透明格式或降低正式图片分辨率。（2026-12-16 总像素上限调整为 40000000，其余单边、原件、输出上限与失败语义不变；见本文件末尾“2026-12-16 图片总像素上限调整”。）
- 单边宽高或总像素超过上限（包括镜像宽高策略先行拒绝）时，媒体异步最终失败，`status=FAILED`、`failureCode=PIXEL_LIMIT_EXCEEDED`，提示「图片宽高或总像素超过限制，请缩小图片后重新上传」；正式图片输出超过 134217728 字节时 `failureCode=OUTPUT_TOO_LARGE`，提示「图片处理后超过 128 MiB，请缩小图片后重新上传」。两者均为异步失败码，不是 HTTP 错误码；恰好等于上限允许。
- 2026-12-13 补充确认，不带透明通道的 HEIC、HEIF 在通过宽、高各不超过 100000 像素及总像素不超过 100000000（2026-12-16 调整为 40000000）的校验后，宽或高超过 65500 像素时转 PNG 并保留完整分辨率；宽和高均不超过 65500 像素（含恰好 65500）时仍转质量 92 的 JPEG。该边界来自当前 JPEG 编码器的单边 65500 像素限制。带透明通道的 HEIC、HEIF 一律转 PNG。JPEG、PNG、WebP 保持原格式；缩略图仍输出 WebP；正式图片 134217728 字节上限及超限 OUTPUT_TOO_LARGE 不变。不得为规避该限制降低分辨率或改用其他有损格式。

- 账号日常存储上限为 10 GiB，按每个媒体上传时的原始字节数计一次，重复引用和缩略图不另计，处理后文件大小变化不改变计量。上传人的附件回收站另有独立的 10 GiB。附件回收站保留 30 天。删除整篇日记仍按日记墓碑规则保留关联、对象和配额 30 天。
- 编辑日记采用显式替换。可选字段 `replaceMedia` 缺省或为 `false` 时，`mediaIds: []` 保留原有附件及顺序。只有明确传 `true` 才按列表替换或清空。旧版和离线文字草稿的空数组继续按保留处理。新建日记不使用此开关。
- 未完成上传的预留保留 24 小时。上传链接最多有效 15 分钟，且不得晚于预留截止时间。下载链接有效 5 分钟。
- M4-2 用户确认同一上传账号、同键同请求重试时，先复核权限。失去权限返回 404 NOT_FOUND。原预留仍有效且处于 RESERVED 时复用媒体 ID 并重新签发链接，不延长预留、不重复计费。预留已过期或状态已变化返回 409 MEDIA_STATE_CONFLICT。
- 上传初始化按上传账号独立限流，每分钟 60 次，含重试。幂等记录保留 30 天。
- M4-2 使用独立上传签名身份。服务端通过 `S3_UPLOAD_ACCESS_KEY` 和 `S3_UPLOAD_SECRET_KEY` 读取凭据，仅授予目标私有桶上传所需的写权限。保留原有 `loveday-app` 只读身份。缺少上传签名配置时，上传初始化返回 503 SERVICE_UNAVAILABLE，不回退到只读或管理身份。仅在一次性隔离环境验证，保持共享和生产权限不变。
- M4-3 用户确认查询、上传确认、取消删除分别按账号独立限流，每分钟依次为 120、60、60 次，重试也计数。确认与取消删除幂等记录均保留 30 天。先复核权限，同键同请求重放成功结果，换键提交旧版本返回版本冲突。
- 对象未到、大小与声明不符、声明类型或 SHA-256 不匹配时，拒绝确认并保持原预留，允许在原期限内重新上传。对象缺失返回 409 MEDIA_STATE_CONFLICT，实际超出该类文件上限返回 413 FILE_TOO_LARGE。正常确认与校验任务在同一事务提交，返回 202 PROCESSING。下载签名留到 M4-4。
- 取消上传时立即释放日常配额。物理删除最早可在「取消时刻加 15 分钟」与「预留创建时刻加 24 小时」两者中的较早时刻，再加 15 分钟后执行。该宽限期用于等待在途 PUT。超长上传仍可能产生孤立对象，后续补巡检，本阶段不实现巡检。
- 允许取消未引用的 PROCESSING 媒体，立即禁止后续确认、释放日常配额，停止处理或丢弃迟到结果。清理隔离对象须等已签发的上传链接失效并考虑在途上传，删除前复核引用。清理任务最多执行 5 次，逐次延长间隔，最终失败保留记录并告警。
- 后台清理使用独立身份，仅授予目标私有桶所需删除权限，不复用上传或管理凭据。若本地存储不能单独授权删除，先说明实际权限粒度并向用户确认。未经批准不扩大权限。
- M4-3 补充确认，初始化已预留配额，确认上传时不再核额，移除该端点的 `QUOTA_EXCEEDED` 映射。核对实际对象时，超过该类单文件上限优先返回 413 `FILE_TOO_LARGE`，未超限但与声明不符返回 409 `MEDIA_STATE_CONFLICT`。
- 取消时先复核上传人和可写本权限。同键同请求在幂等期内重放原 202。新键携带旧版本返回 409 `VERSION_CONFLICT`，携带当前版本且状态为 `DELETING` 或 `DELETED` 返回 409 `MEDIA_STATE_CONFLICT`，不重复清理。仅仍有访问资格的上传人可查询 `DELETING`，清理完成后查询返回 404 `NOT_FOUND`。
- SeaweedFS 4.56 隔离验证使用两套独立的私有桶策略。上传身份仅允许 `s3:PutObject`，清理身份仅允许 `s3:DeleteObject`，分别验证允许和拒绝的操作。保留只读身份，共享和生产配置不变。
- 2026-12-13 确认，未绑定附件自首次进入 `READY` 起保留 7 天。处理耗时不占用这 7 天，重试和缩略图更新不重置期限。首次绑定后停止计时，编辑移除最后一个引用时走 30 天附件回收站规则。
- 2026-12-13 确认，上传取消成功或媒体处理最终失败时立即释放日常配额，后台随后清理未引用对象。重试中的暂时失败和独立的缩略图失败不触发释放。重复取消或清理不重复释放。整篇日记删除仍按 30 天墓碑规则处理。
- 2026-12-13 补充确认，仍处于 `RESERVED` 的预留自创建满 24 小时即不能确认上传。仍处于 `READY` 且从未绑定的附件自首次就绪满 7 天即不能绑定。两者在截止时刻起均立即退出上传人的日常配额计算，不等待后台任务运行。后台只清理未引用对象，不重复释放额度。已受理并处于 `PROCESSING` 的媒体不受预留截止时间限制。首次绑定后不再适用未绑定期限，整篇删除的墓碑及编辑移除最后引用的回收站期限各按原规则执行。
- 图片支持 JPEG、PNG、WebP、HEIC、HEIF，保留原始分辨率，清除敏感元数据，单独生成缩略图。视频容器支持 MP4、MOV、WebM，首批视频编码为 H.264、H.265、VP8、VP9。音频支持 M4A、AAC、MP3、WAV、OGG。普通文件和各类大小限制沿用 API 约定。
- 个人本后续允许离线选择附件、保存本地待上传内容，回网后前台自动续传。情侣本仅在线。稳定后再接入 WorkManager。语音转正文优先使用 Android 系统语音识别，不可用时允许手动输入。
- 每步最小验证、独立复核后按内容提交，子阶段通过后推送。新增依赖仍需按实际用途另行确认。

### M4-4 隔离图片处理器镜像静态核对（2026-12-13）

本步只新增 `infra/Dockerfile.image-processor` 与 `infra/image-processor/policy.xml`，未拉取镜像、未构建、未运行容器，未改共享或生产配置，未暂存、提交或推送。构建上下文固定为 `infra/image-processor/`，只含策略文件，避免 `infra/.env` 进入 Docker 构建上下文；不得改用 `infra/` 或仓库根目录作为上下文，除非另行批准 `.dockerignore`。

模型核对：Orca `worker-show` 的 requested 与 effective 均为 `opencode-go/deepseek-v4.1-flash#max`；本工作区 OpenCode 会话元数据为 `providerID=opencode-go`、`id=deepseek-v4.1-flash`、`variant=max`，一致，无偏差。

**基础镜像与软件包（只读核对，2026-12-13）**

- 基础镜像：Docker Hub 官方 `library/debian` 的 `debian:13-slim`，OCI index digest `sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0`（2026-11-24 推送）。Dockerfile 固定该 digest；构建时 `apt-get update` 从 Debian 13 stable 解析当前安全更新，不锁定 apt 包版本，因此镜像内容不完全可复现，构建记录需保存实际版本。
- Debian `imagemagick` `8:7.1.1.43+dfsg1-1+deb13u14`，依赖 `imagemagick-7.q16`；`debian/rules` 明确 `--with-heic --with-webp --sysconfdir=/etc` 和 `--with-security-policy=debian`。实际二进制为 `magick-im7.q16`，包 postinst 通过 alternatives 提供 `/usr/bin/magick`。
- `imagemagick-7-common` 安装 `/etc/ImageMagick-7/policy.xml`；镜像在 apt 安装后覆盖该文件。

| 能力 | Debian trixie 包与版本 | 核对依据 |
|---|---|---|
| ImageMagick 7 | `imagemagick` 8:7.1.1.43+dfsg1-1+deb13u14 → `imagemagick-7.q16` | 包控制字段、`debian/rules` 的 HEIC/WebP 构建开关、包内 `/etc/ImageMagick-7/policy.xml` 与 `magick-im7.q16` |
| HEVC 解码 | `libheif1` 1.23.6-2~deb13u1；`libheif-plugin-libde265` 同版本；`libde265-0` 1.0.15-1+deb13u2 | `libheif1` 硬依赖 `libheif-plugin-libde265`；插件硬依赖 `libde265-0` |
| WebP | `libwebp7` 1.5.0-0.1；`libwebpdemux2`、`libwebpmux3` 同版本 | `libmagickcore-7.q16-10` 直接依赖 `libwebp7`、`libwebpdemux2`、`libwebpmux3` |
| JPEG | `libjpeg62-turbo` 1:2.1.5-4 | `libmagickcore-7.q16-10` 直接依赖 |
| PNG | `libpng16-16t64` 1.6.48-1+deb13u6 | `libmagickcore-7.q16-10` 直接依赖 |

`libmagickcore-7.q16-10` 包内同时包含 `coders/heic.so`、`coders/webp.so`、`coders/jpeg.so`、`coders/png.so`，不需要安装 `-extra` 包；`libheif-plugin-libde265` 安装 `plugins/libheif-libde265.so`。

`libheif1` 还会硬依赖 `libheif-plugin-dav1d`（AV1 解码，用于 AVIF）；`--no-install-recommends` 避免 `libheif-plugin-x265`、`libheif-plugin-aomenc` 等编码插件。策略的 coder 白名单只允许 `HEIC/HEIF` 读取和 `JPEG/PNG/WEBP` 读写，不列出 `AVIF/AVCI`；但 ImageMagick 的 HEIC coder 与 libheif 共用，`coders/heic.c` 在检测到 AVIF 品牌时仍可能在 HEIC 读取路径内解码 AVIF。因此 AVIF 必须由宿主头部检查先拒绝（`media-image-header.ts` 已拒绝 `avif/avis/avio`），不能仅依赖 coder 名称白名单。该 coder 还注册 `AVCI`；宿主当前只按主品牌判断序列品牌，兼容品牌中的 `AVCI/AVCS` 未在本步验证，阶段验收需确认不会进入非 HEVC 解码路径。`libmagickcore` 还链接 TIFF、JP2、RAW、XML、X11、OpenMP 等 Debian 构建依赖；本镜像未做源码裁剪，安全边界依赖策略拒绝这些 coder/delegate/module，不能把“包已安装”理解为“入口允许”。

**策略与隔离**

- 非 root：UID/GID `10001:10001`，无 home 创建，shell 为 `/usr/sbin/nologin`；`HOME`、`TMPDIR`、`MAGICK_TEMPORARY_PATH` 均指向 `/tmp`。
- coder 白名单：先 `rights="none" pattern="*"`；`{HEIC,HEIF}` 只允许 `read`，`{JPEG,PNG,WEBP}` 允许 `read|write`，容器不编码 HEVC。`delegate`、`filter` 全禁；`module` 禁 `{MSL,URL,VIDEO}`；路径禁 `@*`、`|*`、`*../*`、`/etc/*`、`/proc/*`、`/sys/*`、`/root/*`、`/home/*`、`/run/*`、`/var/run/*`、`fd:*`，仅保留 `-` 的 stdin/stdout 例外。ImageMagick 7.1.1-43 的 `-` 直接使用 stdin/stdout，不依赖 `fd:` 路径。
- 资源上限：线程 2、处理时间 120 秒、打开缓存文件 256、堆内存 512 MiB、映射 512 MiB、区域 100 MP、磁盘 768 MiB、序列 8 帧、宽高各约 100000 px、临时目录 `/tmp`、单次分配上限 1 GiB、单体 profile 20 MiB。`area` 是缓存阈值而不是硬拒绝，100 MP 像素上限必须由宿主在调用前核对；宽高上限是额外的硬限制，profile 上限与单文件 20 MiB 上限一致，不会额外拒绝合规文件。
- 只读根兼容：策略、编码器和配置只读；唯一运行期可写位置是宿主提供的 `/tmp` tmpfs。ImageMagick 7.1.1-43 的 HEIC/HEIF coder 标记 `CoderDecoderSeekableStreamFlag` 且关闭 blob 支持，stdin 不是可寻址流时依赖 `/tmp` 临时文件；若未挂载 tmpfs，HEIC/HEIF 路径会失败，宿主必须挂载。
- 策略是纵深防御，不是唯一校验：宿主仍需在调用前核对实际容器格式、静态/动画、尺寸/像素、声明 MIME 与 SHA-256；容器内策略负责拒绝非白名单 coder、delegate 和危险路径。

**许可与专利注意点**

| 组件 | 许可 | 注意点 |
|---|---|---|
| ImageMagick | ImageMagick License（Apache-2.0 风格加前言，含专利授权） | 再分发需保留许可与归属；第三方 delegate 许可另行核对 |
| libheif | LGPL-3+ | 库为 LGPL-3+，示例程序为 MIT/Expat；镜像仅本地验证 |
| libde265 | LGPL-3+ | 解码库为 LGPL-3+，示例程序 GPL-3+；镜像只安装运行时库 |
| libwebp | BSD-3-Clause + WebM 专利授权 | 含 Google WebM 专利授权条款 |
| libjpeg-turbo | BSD 风格 + IJG/Zlib | IJG 历史说明算术编码曾受专利限制；基线 JPEG 使用需在发布前复核 |
| libpng | libpng License（BSD 风格） | 允许商业使用，保留版权声明 |

HEVC 专利池（MPEG LA/HEVC Advance/Access Advance 等）不因 libheif/libde265 的 LGPL 许可而获得授权。该镜像仅用于本机隔离验证，不对外分发、不用于商业发布；若后续要随产品分发镜像或处理用户 HEIC，须单独做 HEVC 专利与 LGPL-3+ 再分发合规评估。Debian 基础镜像及传递依赖未逐包做法务审查。

**后续调用约定**

构建（全部修改完成后执行，本步未执行）：

```powershell
docker build -f infra/Dockerfile.image-processor -t loveday-image-processor:local infra/image-processor/
```

宿主 worker 统一使用以下隔离参数，不挂载宿主目录、不挂载 Docker socket、不传额外文件描述符。宿主进程直接以 stdin/stdout 管道连接容器；下面的 `<`/`>` 只是重定向示意，不表示 PowerShell 支持该语法：

```text
docker run --rm -i --network none --read-only \
  --tmpfs /tmp:rw,noexec,nosuid,nodev,size=1g \
  --cap-drop ALL --security-opt no-new-privileges \
  --pids-limit 64 --memory 2g --memory-swap 2g --cpus 2 \
  loveday-image-processor:local \
  - -auto-orient -strip -quality 92 jpeg:- < input.jpg > output.jpg
```

- 探测：`... loveday-image-processor:local identify -format '%w %h %[channels] %n' - < input.heic`，stdout 为文本；用返回的宽高、通道和帧数核对 100 MP、透明通道和静态帧。不要用 `info:`，它不在 coder 白名单内。
- 正式图片：JPEG/PNG/WebP 保持原格式；HEIC/HEIF 有透明通道，或无透明通道但通过尺寸校验后宽或高超过 65500 像素时，输出 `png:-`；其余 HEIC/HEIF 输出 `jpeg:-` 并传 `-quality 92`。缩略图：`- -auto-orient -strip -thumbnail '512x512>' -quality 85 webp:-`。格式前缀只用 `jpeg:-`/`png:-`/`webp:-`，不要用未列入白名单的别名如 `jpg:-`。
- 宿主必须缓冲 stdout，仅在退出码为 0 时接受输出；stderr 只用于诊断且不得回显用户。外部超时应短于策略的 120 秒或与其协调；超时和资源错误按临时失败，格式/解码损坏按永久失败，不能把所有非零退出一律重试，也不能把部分输出写入正式对象。
- 宿主不得把用户提供的文件名、格式前缀或 ImageMagick 选项拼进参数；输入只走 stdin，输出格式由宿主按已校验的 MIME 枚举决定，参数固定为受控模板。只加 `-i`，不要加 `-t`，避免 TTY 改写二进制 stdout。
- `--memory=2g` 与 `/tmp` 1 GiB 是按 100 MP Q16 RGBA 约 800 MiB 估算的起点；动态验证需实测峰值，若 OOM 或超时再调整，不能静默放宽策略。

**像素缓存与 100 MP 实测（2026-12-14）**

模型核对：本 Dispatch 的 Orca requested/effective 和本会话 OpenCode 元数据均为 `opencode-go/deepseek-v4.1-flash#max`，一致。本轮仅在本机隔离镜像内尝试调整 `policy.xml`，未改程序、脚本、原测试或其他镜像。

- 原策略（memory 512MiB、map 512MiB、area 100MP、disk 768MiB）下，10000x10000、8 位、PNG color type 2 的 100 MP 共享合成样本完整 PNG 编码失败，固定标记为 `cache resources exhausted`；cgroup `memory.peak` 609,656,832 B，`/tmp` 0.1 秒采样峰值 600,317,952 B，临时缓存文件 600,000,000 B。缩略图 WebP 成功，`memory.peak` 651,653,120 B。
- 仅把 `area` 提到 101MP 仍失败，说明单张 600 MB 缓存超过 512 MiB 的 memory/map 上限并整块落盘（`area` 是 ImageMagick 缓存阈值，不是产品像素上限；产品 100,000,000 像素与 100KP 宽高限制未变）。把 `memory` 提到 1024MiB 后，完整编码在打开后续缓存时仍失败，`memory.peak` 1,411,129,344 B，`/tmp` 采样峰值 800,002,048 B，临时缓存文件 800,000,000 B；`disk` 提到 832MiB 后仍失败。把 `memory/map/disk` 放大到 1536/832/1024MiB 的候选在 cgroup 处 OOM（exit 137，`memory.peak=2,147,483,648 B`）。
- 用 5000x5000 样本的 `-debug cache` 校准，PNG 输出同时保留 3 个全尺寸缓存：3 通道输入约 150 MB，加两个 4 通道缓存各约 200 MB；按 100 MP 推算为 600 MB + 800 MB + 800 MB，约 2.2 GB，超过固定 2 GiB。WebP 输出只保留 3 通道输入缓存。故 `area/memory/map/disk` 只能改变缓存落点，不能消除 PNG 编码器的两份 4 通道缓存。
- 非产品诊断：同一 100 MP 样本加 `-define png:color-type=2` 后成功（5.6 秒，`memory.peak` 611,704,832 B，输出 312,031 B），但该参数不在现有固定命令中，需改宿主程序，本轮未采用。
- 结论：在固定 2 GiB 内存、1 GiB tmpfs、2 CPU 和现有固定命令下，没有仅靠 `policy.xml` 的调整能让 100 MP 彩色 PNG 完整编码成功。本轮已恢复 `policy.xml` 原值，未更新 `loveday-image-processor:local`。本轮复验的 dist 为 08:54:13 的 codec `5bf6dcb`/process `2902e13` 构建，不含工作树 `f59f24a` 的 IHDR 提前检查，100001 结果只证明旧警告映射路径。完整证据见本机 `docs/test/m44-cache-report.md` 与 `docs/test/m44-cache-run.log`。
- 2026-12-14 用户决定暂不改动服务端 PNG 编码参数，保留 1 亿像素彩色 PNG 完整转码失败这一验收阻塞。维持现有 2 GiB 容器、1 GiB 临时盘、1 亿像素含等号和 128 MiB 正式输出上限。实验参数的结果不计入产品验收。（2026-12-16 总像素上限已调整为 40,000,000；其余历史记录保留。）

**未执行与待验证**

未拉取镜像、未构建、未运行容器，未执行 `magick -version`、`magick identify` 或任何实际解码；未验证 HEIC/HEIF 透明通道、方向（libheif 与 `-auto-orient` 是否重复应用）、HEVC 解码、WebP/JPEG/PNG 往返、动画拒绝、100 MP 峰值内存、只读根与 tmpfs 行为。镜像内的 `RUN /usr/bin/magick -version` 与 `RUN /usr/bin/magick identify -list policy` 只会在后续构建时执行，用于确认 alternatives 和策略文件可加载。极端宽高比超过约 100000 px 的 100 MP 以内图片会被策略拒绝，这是资源隔离取舍，需在阶段验收时确认是否接受。

## 2026-12-16 图片总像素上限调整

用户确认将图片总像素上限从 100,000,000（1 亿）全局调整为 **40,000,000（4000 万，含等号允许）**，统一适用于所有支持的静态图片格式（JPEG、PNG、WebP、HEIC、HEIF）；单文件上限 20 MiB、单边上限 100,000 像素、正式图片输出上限 128 MiB（134,217,728 字节）、`PIXEL_LIMIT_EXCEEDED` 与 `OUTPUT_TOO_LARGE` 异步失败语义和现有提示文案保持不变。超过新总像素上限仍由 worker 异步最终失败，`status=FAILED`、`failureCode=PIXEL_LIMIT_EXCEEDED`，并立即且仅一次释放日常配额。

依据（2026-12-16 隔离实测，原 `policy.xml`、当前生产命令、2 GiB 内存 / 1 GiB tmpfs / 2 CPU）：40 MP 的 RGB/RGBA 完整转码、`10000×4000`、`4000×10000`、`100000×400`、`400×100000` 以及缩略图路径全部通过；42/44 MP RGBA 单一样本通过，45 MP RGBA 起失败，50 MP RGB 通过但 60 MP RGB 失败。为留有余量选定 40,000,000。本决定取代本文件此前关于 100,000,000 总像素上限的现行规则；早期 100 MP 实验记录保留为历史。同步更新 `openapi.yaml`、`contracts/error-codes.yaml`、`API.md`、`ARCHITECTURE.md`、服务端常量、边界测试与相关文档。

## 2026-12-16 日记媒体绑定与显式替换（M4-5 前置）

用户确认本轮按现有契约实现日记创建/编辑的媒体绑定、显式替换/清空、移除最后引用入回收站、回收站配额与首次 413 确认流程，并返回真实 `MediaSummary`；回收站列表、恢复与 30 天到期物理清理拆分为后续切片，明确未实现。

- 绑定：`POST /entries` 与 `PUT /entries/{id}` 的 `mediaIds` 保持最多 20 个唯一 UUID 并按数组顺序写入 `entry_media.position`。媒体必须属于当前上传人、同一日记本、处于保留期内且 `status=READY`；非 READY（非过期 RESERVED/PROCESSING/FAILED）返回 409 `MEDIA_NOT_READY`，不存在、跨本、非上传人、回收站条目、满 24 小时 RESERVED 或满 7 天未绑定 READY 返回 404 `NOT_FOUND`。媒体首次被任何条目引用时只在 `first_bound_at` 为空且无既有引用时写入一次；共享引用、幂等重放和重新绑定不改写。锁顺序为条目幂等 advisory lock → 回收站配额 advisory lock（仅替换）→ 日记本行 → 条目行 → 按 UUID 排序的媒体行；事务内复核权限、版本、归属与归档状态。
- 显式替换：`replaceMedia` 缺省或 false 时 `mediaIds` 必须为空数组，保留原附件及顺序；非空 `mediaIds` 返回 400 `VALIDATION_ERROR`。只有 `replaceMedia=true` 才按 `mediaIds` 全量替换或清空。列表/详情/最近删除按条目内位置返回真实 `MediaSummary`；列表批量查询媒体关联，缩略图 URL 只在响应时签发且不进入幂等快照（快照中的 `thumbnailUrl` 为 null），重放返回原快照、不重新签发链接。
- 回收站配额：移除引用时只有不再被任何条目（含 30 天墓碑）引用的媒体才处理；共享引用不回收。可放入回收站的媒体写入上传人 `media_recycle_bin`（保留 READY 状态与原对象，不递增媒体版本、不物理删除对象），日常配额不再计、回收站配额计入；回收站容量按未到期条目的原始 `size_bytes` 求和，恰好等于 10,737,418,240 字节允许，过期条目不计入逻辑用量但不提前物理删除。用户确认永久删除的受阻媒体不写回收站。
- 首次 413 与确认：容量不足时不修改条目、关联、媒体或幂等快照，返回 413 `RECYCLE_BIN_QUOTA_EXCEEDED`，details 含原日记版本、10 GiB 上限、当前已用/剩余字节、15 分钟有效 `confirmationToken`、到期时间和按原顺序计算的受阻附件清单。新增迁移 `server/migrations/1797380000000_entry-media-recycle-confirmations.sql` 的 `entry_media_recycle_confirmations` 保存原编辑摘要、请求摘要、首次幂等键与确认挑战 24 小时；令牌由服务端密钥对挑战 UUID 计算 HMAC 派生，不存明文。同键同请求重放原 413 快照；同键不同请求返回 409 `IDEMPOTENCY_CONFLICT`。确认请求必须换新幂等键，保持原编辑内容与原版本，携带 `confirmationToken` 与 `permanentDeleteMediaIds`；令牌须未过期未使用、ID 全部来自令牌绑定的受阻清单且不在本次 `mediaIds` 中，并覆盖重新计算后仍放不下的全部附件，否则 409 `CONFIRMATION_INVALID` 且不产生部分删除。确认成功后令牌失效；确认永久删除的媒体转 `DELETING`、版本递增、停止相关处理任务并提交 `DELETE_MEDIA` 任务，请求内不访问对象存储。
- 当前迁移已获批准并仅在一次性隔离 PostgreSQL 16 验证升级、回滚与再次升级；共享开发库与生产未应用。本切片未新增依赖、未改 `schema.sql`/历史迁移、未改既定错误码含义。历史上文及更早记录中“文字阶段拒绝 `mediaIds`”“回收站尚未实现”的表述保留为历史，以本节及 `ARCHITECTURE.md`/`API.md`/`DELIVERY.md` 的当前记录为准；回收站列表、恢复端点与到期清理 worker 仍待后续切片。

## 缺少可读原文的事项

用户确认没有可读原文可供补充。以下逐项保留为待确认，在对应任务需要时向用户核实。

| 待确认事项 | 何时需要 | 已有依据 |
|---|---|---|
| 具体页面导航与原设计稿细节 | 实现对应页面前 | 用户操作和权限见 [产品](PRODUCT.md)。 |
| 暖白、墨色的精确色值和字体清单 | 确定客户端主题前 | 已有主色、对比度、触控尺寸见 [客户端](CLIENT.md)。 |
| M1、M2 各自的交付清单 | 拆分注册至日历的开发任务时 | 两阶段共同目标已有记录。 |

新增依赖按实际调用引入，记录用途、已有能力为何不足、维护状态、许可证、安全风险、体积与构建影响。调整既定版本先记录理由、兼容性和迁移影响。
