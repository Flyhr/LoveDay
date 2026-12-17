# HTTP 接口、错误码与字段字典

基线版本为 OpenAPI 3.1、API 0.1.0，前缀为 `/api/v1`。本页按[机器契约](../../openapi.yaml)和[错误码表](../../contracts/error-codes.yaml)重建。客户端按端点实际声明发送参数和鉴权信息。时间统一 UTC，recordDate 仅为 YYYY-MM-DD。列表游标不透明并与过滤条件绑定。

## 健康检查

两个 GET 接口均公开。/health 检查进程存活；/health/ready 检查数据库、Redis 和对象存储。两个接口成功时均为 HTTP 200，JSON 恰为 `{"status":"ok"}`。就绪失败为 503，code 为 SERVICE_UNAVAILABLE，message 提供安全可操作的中文提示，requestId 关联请求。429 和 503 响应须携带 Retry-After，取至少 1 的整数秒。普通 Error 的 details 可省略，附件回收站容量错误另有必填结构。

## 版本、幂等与注册重放

- `users`、`notebooks`、`media` 与日记一样使用整数 `version`，最小 1。读接口返回当前版本：`GET /me` 的 User、`GET /notebooks` 与归档响应的 Notebook、`GET /media/{id}` 的 Media、`POST /media` 的媒体预留响应（schema 名 `MediaUpload`）。修改请求必须在执行处携带版本，并重新校验权限与资源归属。
- `PATCH /me` 在请求体携带版本；`POST /notebooks/{id}/archive`、`POST /media/{id}/complete`、`DELETE /media/{id}` 在 query 携带必填版本。版本一致时执行并在同一事务递增；不一致返回 409 VERSION_CONFLICT，不产生副作用。媒体预留从 1 开始，complete、worker 状态与缩略图状态变化、取消或删除都递增。
- 归档已归档且版本仍一致时返回当前 Notebook，不重复产生副作用；版本过期仍返回 VERSION_CONFLICT。状态不允许时分别保留 MEDIA_STATE_CONFLICT 与 MEDIA_IN_USE，即使版本一致也不得越权执行。
- 声明 Idempotency-Key 的写接口在同一请求重试时复用键；相同键对应不同请求返回 IDEMPOTENCY_CONFLICT。媒体 complete、删除和归档在访问资格仍成立时重放原结果，不重复创建任务或扣减配额；媒体 complete 与删除的幂等记录保留 30 天；失去资格后不重放，统一返回 404。已成功的 complete 或日记绑定请求在 24 小时/7 天截止后仍按原幂等键重放原结果；截止只阻止新的确认或绑定，不改变已受理结果。换新键提交旧版本仍返回 VERSION_CONFLICT。
- 情侣邀请、接受与归档复用 `idempotency_keys` 的 `(user_id,key)` 主键和成功结果 30 天保留。请求指纹与响应快照分别由 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按独立域派生；快照为 AES-256-GCM 认证加密信封，不把邀请码或响应明文写入表。三端点与日记写共用 `entry-write:v1:${userId}:${key}` 事务级 advisory lock，避免同键并发首次写入触发主键冲突。
- 注册公开，新增必填 Idempotency-Key；成功返回 201 TokenPair 并直接进入已登录状态。服务端按 challengeId 与幂等键绑定并校验同一请求：原挑战有效且原会话未撤销、未轮换、未失效时，只重放原 TokenPair 与原会话，不延长期限；挑战过期、原会话失效或已不可重放时返回 409 EMAIL_TAKEN，客户端改走登录。成功事务同时创建账号、消费一次验证码、创建一个会话并保存独立重放记录；记录只含服务端密钥保护的请求摘要、会话关联、到期和认证加密的响应，不含密码、验证码或令牌明文，也不使用 user_id 作用域的通用幂等表。

## 附件、墓碑与幂等

- 每篇混合附件最多 20 个，ID 唯一。图片与普通文件各最多 20 MiB，音频 50 MiB，视频 200 MiB。等于上限可通过，超出返回 413 FILE_TOO_LARGE。普通文件允许 PDF、DOCX、XLSX、PPTX、TXT、CSV；FILE 必填带扩展名的 displayName，其他类型的初始化请求不传此字段。图片允许 JPEG、PNG、WebP、HEIC、HEIF；视频容器允许 MP4、MOV、WebM，视频编码允许 H.264、H.265、VP8、VP9；音频允许 M4A、AAC、MP3、WAV、OGG。允许的 MIME 类型、视频容器和编码见机器契约 `x-mediaPolicy`。上传初始化只校验声明的 MIME 类型、容器和文件扩展名，不支持时返回 415 UNSUPPORTED_MEDIA_TYPE；实际内容（包括视频编码）在 complete 受理后异步校验，失败时媒体转为 FAILED，不返回 415。
- 图片初始化保持原始上传格式和字节数。正式图片中 JPEG、PNG、WebP 保持原格式；带透明通道的 HEIC、HEIF 转 PNG 并保留透明度；不带透明通道的 HEIC、HEIF 在通过宽高与总像素校验后，宽或高超过 65500 像素时转 PNG 并保留完整分辨率，宽和高均不超过 65500 像素（含恰好 65500）时转质量 92 的 JPEG。JPEG 重编码质量 92；仅处理静态图片，动态 WebP、APNG 等多帧内容不在支持范围；宽、高各最多 100,000 像素且总像素最多 40,000,000（4000 万），上传上限仍为 20 MiB；正式图片编码后最多 134,217,728 字节（128 MiB）。以上均为含等号上限，恰好等于允许，超出才失败。输出纠正方向、保留原始分辨率并清除 EXIF GPS 等敏感元数据；不得为满足上限或规避 JPEG 单边 65500 像素限制丢弃透明度、改用不透明格式、降级为 JPEG 或降低正式图片分辨率。单边或总像素超限时异步最终失败，status=FAILED、failureCode=PIXEL_LIMIT_EXCEEDED，提示「图片宽高或总像素超过限制，请缩小图片后重新上传」；正式输出超限时 status=FAILED、failureCode=OUTPUT_TOO_LARGE，提示「图片处理后超过 128 MiB，请缩小图片后重新上传」。两者均为异步失败码，不是 HTTP 错误码，不改变响应字段；最终失败立即且仅一次释放日常配额，sizeBytes 仍为原始上传字节数。缩略图最长边 512px，等比缩小且不放大，输出 WebP，并保留透明度。READY 图片的 mimeType 为实际正式对象格式，图片处理和缩略图不改变初始化声明的格式、大小或配额计量。
- 上传初始化预留自创建起保留 24 小时，每次签发的 PUT URL 最长有效 900 秒，且不得晚于原预留截止时间到期；仍为 RESERVED 的预留满 24 小时即不能 complete，返回 409 MEDIA_STATE_CONFLICT，也不能再绑定，返回 404 NOT_FOUND；已受理并处于 PROCESSING 的媒体不受此限。下载签发前重新校验权限，下载签名独立按账号每分钟限流 120 次，含重试，媒体下载 URL 有效 300 秒。初始化 checksumSha256 使用符合 schema 的 Base64 编码 SHA-256。从未绑定媒体自首次进入 READY 起保留 7 天，满 7 天即不能绑定或签发下载 URL，返回 404 NOT_FOUND；处理耗时不占用这 7 天，重试和缩略图变化不续期，首次绑定后停止计时。两类截止时刻起媒体立即退出上传人日常配额计算，不依赖后台进度；后台只清理未引用对象，不重复释放。已成功的 complete 或绑定请求按幂等键重放原结果，不受截止影响。缩略图状态独立，普通文件为 NOT_APPLICABLE，缩略图失败只改 thumbStatus，不改变媒体状态或配额。
- 账号日常存储与上传人回收站各自独立，上限均为 10,737,418,240 字节（10 GiB），数值见机器契约 `x-mediaPolicy.quotaBytes`。日常配额按每个媒体 ID 原始上传字节数计一次，重复引用、缩略图和处理后文件大小变化不重复计，也不按文件 hash 跨资源去重；恰好等于额度可用，超出才返回 413 QUOTA_EXCEEDED 或 RECYCLE_BIN_QUOTA_EXCEEDED。上传取消成功或媒体处理最终失败时立即且仅一次释放日常配额，后台随后清理未引用对象；重试中的暂时失败和独立缩略图失败不触发释放，重复取消或清理不重复释放。仍为 RESERVED 的预留满 24 小时、未绑定 READY 满 7 天时，自截止时刻起立即退出日常配额计算，即使后台尚未清理也不占额度；已受理 PROCESSING、已绑定、整篇 30 天墓碑及附件回收站不按该规则释放。删除整篇日记时，30 天墓碑期间附件关联、对象和日常配额仍保留。编辑时只有移除最后一个引用，附件才进入上传人的回收站，不再占用日常配额，改计入回收站配额；回收站保留期自移入起算 30 天，到期后逻辑容量立即释放，物理对象随后清理。从回收站恢复时重新检查日常配额，恢复后不得超出上限。
- 回收站放不下时，首次 413 返回受阻附件、原版本、容量和 confirmationToken。保存原编辑摘要和确认挑战 24 小时；令牌有效 15 分钟，成功后失效。确认时保持原编辑内容和原版本，携带令牌与逐项确认的附件 ID，并满足端点的幂等键约束；必须覆盖仍放不下的全部附件。用户取消或只确认一部分不能产生部分删除。
- 附件恢复时先取得原日记当前版本，恢复到原日记末尾。详情返回 404 时保留回收站条目并结束操作。VERSION_CONFLICT 后重新取得版本并换新幂等键。恢复同时校验日常配额，恰好等于上限可用，超出返回 413 QUOTA_EXCEEDED。超过回收站期限但尚未物理清理时返回 410，清理后返回 404。
- 对声明 Idempotency-Key 的接口，同一请求重试复用键；相同键对应不同请求按映射返回 IDEMPOTENCY_CONFLICT。服务端在执行操作处检查本人、成员关系和作者权限。

## 按端点查询

参数注明位置，带 * 的参数必填。每项列出成功响应；错误行引用下方错误码表的 HTTP 状态和用户动作。

### GET /health

检查应用存活。

- 鉴权：公开。
- 成功：200 Health。
- 错误：无声明。

### GET /health/ready

检查数据库、Redis 与对象存储就绪。

- 鉴权：公开。
- 成功：200 Health。
- 错误：SERVICE_UNAVAILABLE。

### POST /auth/codes

发送注册或重置验证码；无论账号是否存在均返回202；challengeId 为随机标识。202 只表示请求已被接受，不代表该邮箱一定实际收到邮件。合资格时 202 只在验证码、加密发件箱和 `SEND_EMAIL` 作业于同一事务写入后返回；REGISTER 邮箱已存在或 RESET_PASSWORD 邮箱不存在时返回同形 202 CodeSent，但照常计入限流、不创建有效挑战、不入队、不投递。发码密钥、必需表或权限缺失时统一返回 503，不以 202/503 区分邮箱资格。SMTP 投递异步，成功入队后的短期不可用不回滚 202。发件箱与 challenge 一对一，只保存认证加密邮件信封，不保存明文邮箱或验证码。

- 鉴权：公开。
- JSON 请求体：CodeRequest。
- 成功：202 CodeSent。
- 错误：VALIDATION_ERROR、RATE_LIMITED、SERVICE_UNAVAILABLE。

实现说明：`REGISTER` 仅对未注册邮箱、`RESET_PASSWORD` 仅对已注册邮箱实际入队投递；不合资格时仍返回同形 202 CodeSent，但不创建挑战、发件箱或邮件作业。发码限流为同一规范化邮箱与用途冷却 60 秒、同一邮箱每小时最多 5 次、同一 IP 每小时最多 10 次；来源地址取直连 socket，不信任代理头。资格分支前统一检查现用密钥与必需表/列/约束/权限；配置缺失或迁移未应用时两类邮箱均返回通用 503。通过参数校验并计入限流后，因发码依赖异常返回 503 时保留已计次数和 60 秒冷却。`Retry-After` 为至少 1 的整数秒。

### POST /auth/register

验证 challenge 与邮箱、用途、有效期；按 Idempotency-Key 重放或原子消费验证码并创建账号；成功签发会话并自动登入。同一键与同一请求仅在原挑战有效期内重放原 201 和原会话；挑战过期或原会话撤销、轮换、失效时返回 EMAIL_TAKEN，客户端改走登录。

- 鉴权：公开。
- 参数：header Idempotency-Key*（string，最短 16，最长 128）。
- JSON 请求体：Register。
- 成功：201 TokenPair。
- 错误：VALIDATION_ERROR、INVALID_CODE、EMAIL_TAKEN、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：请求头 `Idempotency-Key` 为 16–128 字符。注册按邮箱每小时 5 次、IP 每小时 20 次限流；重放请求也计入限流。成功事务写入账号、消费验证码、创建会话和 `registration_idempotency`；重放记录只保存服务端 HMAC 请求摘要与只含 TokenPair 的认证加密信封。原挑战有效且原会话未撤销、未轮换、未过期时返回原 201 与令牌；请求摘要不一致返回 `IDEMPOTENCY_CONFLICT`；挑战过期、会话失效或响应不可解密返回 `EMAIL_TAKEN`。验证码错误在事务内递增尝试次数并提交后再返回 `INVALID_CODE`；未验证挑战不返回账号是否已存在。成功事务还在账号后创建唯一 `PERSONAL` 个人本（应用生成 UUID v4、`version=1`、`ACTIVE`）；同一幂等键重放直接返回原会话与令牌，不创建第二本。成功首次签发的 refresh 从服务端当前时间起算 30 天滚动有效期，注册重放不延长期限。

### POST /auth/login

验证密码，签发 access/refresh；错误统一401。

- 鉴权：公开。
- JSON 请求体：Login。
- 成功：200 TokenPair。
- 错误：VALIDATION_ERROR、INVALID_CREDENTIALS、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：登录按邮箱每 15 分钟 5 次失败、IP 每 15 分钟 30 次失败限流；只有失败请求计数，超限返回 429。账号不存在、已请求注销或密码错误统一返回 401 `INVALID_CREDENTIALS`，不区分账号是否存在。成功登录签发新的会话，refresh 从服务端当前时间起算 30 天滚动有效期。

### POST /auth/refresh

原子轮换 refresh token；检测重放时撤销 family；每次成功轮换从服务端当前时间滚动 30 天有效期。

- 鉴权：公开。
- JSON 请求体：Refresh。
- 成功：200 TokenPair。
- 错误：VALIDATION_ERROR、INVALID_REFRESH_TOKEN、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：refresh token 为不透明随机值，数据库只存哈希。服务端在事务内先拒绝 `expires_at <= now` 的会话和已撤销或已轮换的凭据，再轮换到同一 family 的新会话；新会话的 `expires_at` 与兼容列 `absolute_expires_at` 均写为服务端 `now()+30×24h`，旧令牌随即撤销。已撤销或已轮换的旧凭据重放会撤销整个 family 并提交后返回 401；过期行不会被续期或复活。离线期间客户端可继续使用本地缓存，恢复联网并确认会话过期后需重新登录。刷新按 family 每分钟 10 次、IP 每分钟 60 次限流，TokenPair 形状不变。

### POST /auth/logout

撤销当前 sid 会话；清理缓存；重复调用已撤销 token 返回401。

- 鉴权：Bearer token。
- 成功：204 无响应体。
- 错误：UNAUTHENTICATED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：只撤销 access token 中 `sid` 对应的当前会话，不撤销同一 family 的其他已轮换记录或其他登录会话；会话已撤销、已轮换或已过期时重复调用返回 401。

### POST /auth/password/reset

验证 RESET_PASSWORD 验证码，更新密码并撤销全部会话。

- 鉴权：公开。
- JSON 请求体：ResetPassword。
- 成功：204 无响应体。
- 错误：VALIDATION_ERROR、INVALID_CODE、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：按邮箱每小时 5 次、IP 每小时 20 次限流；验证码错误先提交递增后的尝试次数，过期或已使用同样返回 `INVALID_CODE`。成功时在同一事务内更新密码哈希并撤销该用户全部会话。

### GET /me

获取当前用户资料。

- 鉴权：Bearer token。
- 成功：200 User。
- 错误：UNAUTHENTICATED、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：校验 HS256 签名、kid、iss、aud、过期时间和 `sid` 会话有效性；已撤销、已轮换、已过期或用户已请求注销的会话返回 401。按用户每分钟 120 次限流。

### PATCH /me

按版本更新昵称，不允许修改邮箱或 owner。

- 鉴权：Bearer token。
- JSON 请求体：UpdateUser。
- 成功：200 User。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、VERSION_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

### POST /me/deletion-codes

向当前用户的已验证邮箱发送注销验证码。

- 鉴权：Bearer token。
- 成功：202 CodeSent。
- 错误：UNAUTHENTICATED、RATE_LIMITED、SERVICE_UNAVAILABLE、INTERNAL_ERROR。

### POST /me/deletion-requests

验证注销验证码，禁用账号及撤销会话，归档情侣日记本并移除系统账号标识，后台清理其余数据。

- 鉴权：Bearer token。
- 参数：header Idempotency-Key*（string，最短 16，最长 128）。
- JSON 请求体：DeleteAccount。
- 成功：202 无响应体。
- 错误：VALIDATION_ERROR、INVALID_CODE、UNAUTHENTICATED、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

### POST /me/exports

创建导出任务，以发起时可读且未删除的个人、活跃情侣和归档情侣日记，以及当时绑定在这些日记上的附件为清单。

- 鉴权：Bearer token。
- 参数：header Idempotency-Key*（string，最短 16，最长 128）。
- 成功：202 AccountExport。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

### GET /me/exports/{id}

查询本人的导出任务状态。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）。
- 成功：200 AccountExport。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

### GET /me/exports/{id}/download

重新核验导出包和包含内容的访问权限，为有效的已完成导出签发下载 URL。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）。
- 成功：200 Download。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

### GET /me/media/recycle-bin

分页列出本人附件回收站，按移入时间和 ID 倒序；到期条目在清理完成前不再返回。

- 鉴权：Bearer token。
- 参数：query cursor（string，最长 1024）；query limit（integer，最小 1，最大 100，默认 20）。
- 成功：200 RecycleBinPage。
- 错误：VALIDATION_ERROR、INVALID_CURSOR、UNAUTHENTICATED、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：2026-12-16 的日记媒体绑定切片已实现移除最后引用入回收站、回收站配额与首次 413 确认流程；本列表端点、恢复端点与 30 天到期物理清理尚未实现，留待后续切片。

### POST /me/media/recycle-bin/{id}/restore

将本人回收站中的附件恢复到原日记末尾。非本人、非作者或失去访问资格统一 404；仅对当前用户可披露的、未过 purgeAfter 的墓碑或归档本状态返回 409 ORIGINAL_ENTRY_UNAVAILABLE；再校验期限、版本、日常配额及 20 个附件上限。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）；header Idempotency-Key*（string，最短 16，最长 128）。
- JSON 请求体：RecycleBinRestore。
- 成功：200 Entry。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、VERSION_CONFLICT、ORIGINAL_ENTRY_UNAVAILABLE、ATTACHMENT_LIMIT_EXCEEDED、IDEMPOTENCY_CONFLICT、PURGE_EXPIRED、QUOTA_EXCEEDED、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：本恢复端点尚未实现，留待后续回收站切片；当前契约描述目标行为。

### GET /notebooks

分页列出当前用户的个人、活跃情侣和已归档情侣日记本。

- 鉴权：Bearer token。
- 参数：query cursor（string，最长 1024）；query limit（integer，最小 1，最大 100，默认 20）。
- 成功：200 NotebookPage。
- 错误：VALIDATION_ERROR、INVALID_CURSOR、UNAUTHENTICATED、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：个人本在注册事务中自动创建，已有有效账号由 M2-1 补建迁移补建。列表按个人本、活跃情侣本、已归档情侣本排序，同组按 `createdAt` 与 `id` 升序；游标不透明、经 HMAC 校验并绑定当前用户，跨用户、被篡改或格式无效统一返回 400 `INVALID_CURSOR`。端点按用户 120 次/分钟独立限流，429 带 `Retry-After`；返回字段与 `Notebook`/`NotebookPage` 不变。

### POST /notebooks/{id}/archive

任一成员可按版本解绑，原情侣日记本对保留成员只读。重复解绑返回当前归档状态；已归档且版本一致时不重复产生副作用。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）；query version*（integer，最小 1）；header Idempotency-Key*（string，最短 16，最长 128）。
- 成功：200 Notebook。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、VERSION_CONFLICT、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：只处理成员恰为两人的 `COUPLE` 本；个人本、非成员和未知资源统一 404 `NOT_FOUND`。事务内先读取成员，取得事务级幂等 advisory lock 后按 UUID 升序锁两名用户，再锁目标本并重新检查成员、状态和版本。版本不一致返回 409 `VERSION_CONFLICT`；已归档且版本一致返回当前 Notebook；首次归档在同一事务内写 `archived_at=now()` 并 `version+1`，保留两名成员，不改变任何个人本。同键同请求在成员资格仍成立时重放原 200 快照；失去成员资格后不重放，返回 404。三端点共用 120 次/分钟/用户情侣桶，429 携带 `Retry-After`。

### POST /couple/invitations

生成一次性邀请凭证，可作为邀请码或放入邀请链接。

- 鉴权：Bearer token。
- 参数：header Idempotency-Key*（string，最短 16，最长 128）。
- 成功：201 CoupleInvitation。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：邀请码为 32 字节密码学随机值的 base64url（43 字符），服务端以 `ACCESS_TOKEN_KEY_BASE64` 经 HKDF-SHA256 按 `loveday-couple-invitation-code:v1` 派生的子密钥计算 HMAC-SHA256；`couple_invitations` 只保存该哈希。`expires_at` 由数据库 `now()+interval '24 hours'` 生成，创建后不延长；新邀请必须使用新幂等键，同一发起人的不同键可各自生成有效邀请。同键同请求重放原 201 状态与响应快照，即使邀请已到期也返回原邀请码和原 `expiresAt`；成功快照保留 30 天。响应快照使用独立域派生的 AES-256-GCM 子密钥加密后写入 `idempotency_keys`，不保存邀请码明文；日志不记录邀请码、哈希、幂等键或凭证。

### POST /couple/invitations/accept

接受邀请时校验双方均无活跃情侣本，然后原子消费邀请并创建新本。任一方已有活跃本时返回 409 ACTIVE_COUPLE_NOTEBOOK_EXISTS，邀请保持未消费，响应不透露哪一方已有绑定。

- 鉴权：Bearer token。
- 参数：header Idempotency-Key*（string，最短 16，最长 128）。
- JSON 请求体：AcceptCoupleInvitation。
- 成功：201 Notebook。
- 错误：ACTIVE_COUPLE_NOTEBOOK_EXISTS、VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：`inviteCode` 按同一 HMAC 规则哈希后查找邀请；不存在、已消费、自邀、发起人账号不可用或按数据库时钟 `expires_at <= clock_timestamp()` 已到期（等于截止时间也过期）统一返回 404 `NOT_FOUND`，不写消费时间。有效邀请在 READ COMMITTED 单事务内先取得事务级幂等 advisory lock，再按 UUID 升序 `SELECT ... FOR UPDATE` 锁发起人与当前用户两行，随后锁邀请行并以取得锁之后的 `clock_timestamp()` 复核到期；然后复核两个账号 `deletion_requested_at IS NULL`，并检查双方是否已有 `kind='COUPLE'` 且 `archived_at IS NULL` 的成员本。任一方已有活跃本时返回 409 `ACTIVE_COUPLE_NOTEBOOK_EXISTS`，响应不透露哪一方、邀请保持未消费。通过后在同一事务提交 `consumed_at`、一个新 `COUPLE` 本（`version=1`）及两条成员；任一步失败全部回滚。同键同请求重放原 201 Notebook 快照，30 天内有效；不改变任何个人本。

### POST /entries

在可写日记本新增日记，正文非空或至少一个保留期内的 READY 附件。同一请求复用幂等键。

- 鉴权：Bearer token。
- 参数：header Idempotency-Key*（string，最短 16，最长 128）。
- JSON 请求体：EntryCreate。
- 成功：201 Entry。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、MEDIA_NOT_READY、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、NOT_FOUND、SERVICE_UNAVAILABLE。

实现说明：可写本为当前用户拥有的个人本，或当前用户作为成员的活跃情侣本；已归档情侣本、非成员和未知本统一 404 `NOT_FOUND`。标题允许空串；正文必须包含非空白文字并按原样保存，不 trim；`recordDate` 按 `YYYY-MM-DD` 写入 SQL `date`。`mediaIds` 最多 20 个唯一 UUID，按请求顺序保存位置；只能引用当前用户上传、同一日记本、保留期内的 READY 媒体。媒体非 READY 返回 409 `MEDIA_NOT_READY`；不存在、跨本、非上传人、回收站条目或已过期未绑定媒体（满 24 小时的 RESERVED 或满 7 天的 READY）返回 404 `NOT_FOUND`，不返回 `MEDIA_NOT_READY`。首次绑定时在媒体上写入一次 `first_bound_at`，重放和共享引用不改写。响应按顺序返回真实 `MediaSummary`；缩略图链接仅在读取时签发，成功幂等快照不含链接。`Idempotency-Key` 必填 16–128 字符，成功 201 的状态与 Entry 快照按用户与键在同一事务保存 30 天；同键同请求重放原 201，不同请求返回 409 `IDEMPOTENCY_CONFLICT`，失败请求不保留幂等记录。写入在幂等 advisory lock 之后锁定目标本行，再按 UUID 锁定本次引用的媒体行并重新校验写资格与归档状态；重放前仍重新校验，失去资格或本已归档时不重放，但不因原写入产生的版本或墓碑状态拒绝重放。

### GET /entries

列出所选日记本当前可读的未删除日记，按记录日期和 ID 倒序。

- 鉴权：Bearer token。
- 参数：query notebookId*（string，格式 uuid）；query from（string，格式 date）；query to（string，格式 date）；query q（string，最长 100）；query cursor（string，最长 1024）；query limit（integer，最小 1，最大 100，默认 20）。
- 成功：200 EntryPage。
- 错误：VALIDATION_ERROR、INVALID_CURSOR、UNAUTHENTICATED、RATE_LIMITED、INTERNAL_ERROR、NOT_FOUND、SERVICE_UNAVAILABLE。

实现说明：个人本只返回本所有者本人的日记；活跃或已归档情侣本返回双方成员的全部未删除日记，`isAuthor` 和 `authorDisplayName` 均按请求人计算。非成员、非所有者及未知本返回 404 `NOT_FOUND`。查询使用一次 join 读取作者昵称，不逐条查询。游标绑定当前用户、目标本、查询类型与过滤条件，账号切换、跨本或重新绑定后的新本均不能复用旧游标。

### GET /entries/deleted

列出本人在可写日记本中可恢复的日记，按删除时间和 ID 倒序。

- 鉴权：Bearer token。
- 参数：query notebookId*（string，格式 uuid）；query cursor（string，最长 1024）；query limit（integer，最小 1，最大 100，默认 20）。
- 成功：200 DeletedEntryPage。
- 错误：VALIDATION_ERROR、INVALID_CURSOR、UNAUTHENTICATED、RATE_LIMITED、INTERNAL_ERROR、NOT_FOUND、SERVICE_UNAVAILABLE。

实现说明：只返回当前用户作为作者、位于当前用户可写本中的墓碑；个人本要求本人所有，情侣本要求成员且未归档。归档情侣本、非成员或未知本返回 404 `NOT_FOUND`。当前用户不能看到或恢复另一成员的日记。

### GET /entries/offline

按不可变 `entries.id` 升序分页读取个人本纯文字日记，供客户端离线缓存。

- 鉴权：Bearer token。
- 参数：query notebookId*（string，格式 uuid）；query cursor（string，最长 1024）；query limit（integer，最小 1，最大 50，默认 25）。
- 成功：200 OfflineEntryPage。
- 错误：VALIDATION_ERROR、INVALID_CURSOR、UNAUTHENTICATED、RATE_LIMITED、INTERNAL_ERROR、NOT_FOUND、SERVICE_UNAVAILABLE。

实现说明：只读当前用户拥有的未归档 `PERSONAL` 本中作者为当前用户且 `deleted_at IS NULL` 的纯文字日记。分页为 `entries.id ASC` keyset，游标是 HMAC 签名的版本化 JSON，绑定当前用户、notebook、offline 查询类型与最后一条 ID；跨账户、跨本、查询类型不符或签名无效统一 400 `INVALID_CURSOR`，不可读本 404。每项只含 `id`、`notebookId`、`recordDate`、`title`、`body`、`version`、`createdAt`、`updatedAt`、`isAuthor`，不含附件、摘要或作者昵称；墓碑不返回。复用 entries 的 120 次/分钟/用户限流。

### GET /entries/{id}

获取当前用户有权读取的未删除日记。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）。
- 成功：200 Entry。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：个人本仅所有者可读；情侣本按成员资格读取，归档后保留成员仍可读取。非成员、非所有者和未知日记统一 404。

### PUT /entries/{id}

仅作者可在可写日记本替换内容。按版本校验；只有移除最后一个引用时才转入回收站，空间不足返回 413 和确认令牌供逐文件确认。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）；header Idempotency-Key*（string，最短 16，最长 128）。
- JSON 请求体：EntryUpdate。
- 成功：200 Entry。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、VERSION_CONFLICT、MEDIA_NOT_READY、IDEMPOTENCY_CONFLICT、CONFIRMATION_INVALID、RECYCLE_BIN_QUOTA_EXCEEDED、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：仅作者可编辑可写日记。个人本要求所有者，情侣本要求成员且未归档；归档情侣本、非成员、非作者、墓碑或未知资源统一返回 404，旧版本返回 409 `VERSION_CONFLICT`。锁顺序为幂等 advisory lock、回收站配额 advisory lock（仅替换时）、目标本行、条目行、按 UUID 的媒体行，再复核作者资格与归档状态。`replaceMedia` 缺省或 false 时必须传 `mediaIds: []`，保留已有附件及顺序；非空 `mediaIds` 返回 400 `VALIDATION_ERROR`。显式 `replaceMedia: true` 按 `mediaIds` 顺序全量替换或清空；新引用的媒体须为当前用户上传、同一日记本、保留期内的 READY 媒体；非 READY 返回 409 `MEDIA_NOT_READY`，不存在、跨本、非上传人、回收站条目或已过期未绑定媒体返回 404 `NOT_FOUND`。编辑移除引用后，只有不再被任何条目（含 30 天墓碑）引用的媒体才进入处理：回收站仍有容量时写入上传人回收站（不上调 media.version、不删对象、日常配额不再计、改为回收站配额），恰好等于回收站 10 GiB 上限允许；容量不足时首次返回 413 `RECYCLE_BIN_QUOTA_EXCEEDED`，details 含原版本、容量、受阻附件、15 分钟有效的 `confirmationToken`（挑战保留 24 小时），不修改条目、关联或媒体。同一幂等键重放首次请求返回原 413 快照，同一幂等键改请求返回 409 `IDEMPOTENCY_CONFLICT`。确认请求必须使用新幂等键、保持首次 413 的原编辑内容与原版本，携带 `confirmationToken` 与 `permanentDeleteMediaIds`；令牌须有效未使用、全部 ID 来自令牌绑定的受阻清单且不得仍在本次 `mediaIds` 中，并须覆盖重新计算后仍放不下的全部附件，否则返回 409 `CONFIRMATION_INVALID` 且不产生部分删除。确认成功后令牌失效，未确认受阻媒体不删除，确认永久删除的媒体转 `DELETING`、版本递增并提交 `DELETE_MEDIA` 任务（本请求不访问对象存储）。单独携带 `confirmationToken` 返回 409 `CONFIRMATION_INVALID`。请求指纹包含替换意图，缺省与 false 沿用变更前摘要，true 与两者不同；同键同请求重放原 200 快照（不含缩略图链接），同键改变意图返回 409 `IDEMPOTENCY_CONFLICT`，不重放，也不因写入后的版本递增或后续墓碑被误拒。当前切片尚未实现回收站列表、恢复与 30 天到期物理清理。

### DELETE /entries/{id}

仅作者可在可写日记本按版本软删除日记。30 天墓碑期保留附件关联、对象及日常配额，到期后清理。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）；query version*（integer，最小 1）；header Idempotency-Key*（string，最短 16，最长 128）。
- 成功：204 无响应体。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、VERSION_CONFLICT、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：仅作者且位于可写本且 `version` 匹配时软删除；个人本要求所有者，情侣本要求成员且未归档，归档本、非成员、非作者或墓碑统一 404。单个事务内写 `deleted_at=now()`、`purge_after=now()+interval '30 days'`、`version+1` 和 `updated_at`，保留标题、正文、日期、作者及附件关联，不做物理删除。成功与同键重放均返回 204，同键不同请求返回 409 `IDEMPOTENCY_CONFLICT`；墓碑或未知资源返回 404，旧版本返回 409 `VERSION_CONFLICT`。

### POST /entries/{id}/restore

仅作者可按版本恢复可写日记本中未到期的墓碑。

- 鉴权：Bearer token。
- 参数：query version*（integer，最小 1）；header Idempotency-Key*（string，最短 16，最长 128）；path id*（string，格式 uuid）。
- 成功：200 Entry。
- 错误：UNAUTHENTICATED、NOT_FOUND、ENTRY_NOT_DELETED、PURGE_EXPIRED、RATE_LIMITED、INTERNAL_ERROR、VALIDATION_ERROR、VERSION_CONFLICT、IDEMPOTENCY_CONFLICT、SERVICE_UNAVAILABLE。

实现说明：仅作者且位于可写本且 `version` 匹配时可恢复；个人本要求所有者，情侣本要求成员且未归档，归档本、非成员或非作者统一 404。`deleted_at` 为空返回 409 `ENTRY_NOT_DELETED`；`purge_after <= now()` 返回 410 `PURGE_EXPIRED`；旧版本返回 409 `VERSION_CONFLICT`。成功清除 `deleted_at`/`purge_after` 并 `version+1`，返回 200 Entry；同键同请求重放原 200 快照。30 天边界与最近删除列表一致。

### GET /calendar

统计所选日记本的未删除日记，返回指定月份的非零日期。

- 鉴权：Bearer token。
- 参数：query notebookId*（string，格式 uuid）；query month*（string）。
- 成功：200 Calendar。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、RATE_LIMITED、INTERNAL_ERROR、NOT_FOUND、SERVICE_UNAVAILABLE。

实现说明：个人本只统计本人日记；活跃或已归档情侣本统计双方成员日记，同日多篇按实际篇数计数。非成员、非所有者或未知本返回 404 `NOT_FOUND`。

### POST /media

在可写日记本预留上传人日常配额 24 小时，签发 PUT URL。链接最长有效 900 秒，且不得晚于原预留截止时间到期。

- 鉴权：Bearer token。
- 参数：header Idempotency-Key*（string，最短 16，最长 128）。
- JSON 请求体：MediaInit。
- 成功：201 MediaUpload。
- 错误：VALIDATION_ERROR、UNSUPPORTED_MEDIA_TYPE、UNAUTHENTICATED、MEDIA_STATE_CONFLICT、IDEMPOTENCY_CONFLICT、FILE_TOO_LARGE、QUOTA_EXCEEDED、RATE_LIMITED、INTERNAL_ERROR、NOT_FOUND、SERVICE_UNAVAILABLE。

按上传账号独立限流，每分钟 60 次，含重试。超限返回 429 `RATE_LIMITED` 并携带 `Retry-After`。幂等记录保留 30 天，不保存签名 URL。同一账号使用相同的 `Idempotency-Key` 提交不同请求时返回 409 `IDEMPOTENCY_CONFLICT`。

同键同请求重试时先复核日记本写权限。失去权限返回 404 `NOT_FOUND`。原预留已过期或媒体状态不再是 `RESERVED` 时返回 409 `MEDIA_STATE_CONFLICT`。原预留仍有效且状态为 `RESERVED` 时返回 201，复用原媒体 ID 并重新签发 PUT URL，不延长预留、不重复扣减配额。

实现说明：预留自创建起保留 24 小时；仍为 RESERVED 的预留满 24 小时即不能 complete，返回 409 `MEDIA_STATE_CONFLICT`，也不能再绑定，返回 404 `NOT_FOUND`，已受理并处于 PROCESSING 的媒体不受此限。初始化只校验声明的 MIME 类型、容器和文件扩展名，不支持时返回 415 `UNSUPPORTED_MEDIA_TYPE`；实际内容在 complete 受理后异步校验，失败时媒体转为 FAILED，不返回 415。截止时刻起预留立即退出日常配额计算，后台只清理未引用对象且不重复释放。

### POST /media/{id}/complete

由上传人按版本确认上传，核对对象存在、大小、声明类型和校验和后受理，再由后台校验实际内容。同键同请求在访问资格仍成立时重放原 202，不重复创建任务或扣配额。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）；query version*（integer，最小 1）；header Idempotency-Key*（string，最短 16，最长 128）。
- 成功：202 Media。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、VERSION_CONFLICT、MEDIA_STATE_CONFLICT、IDEMPOTENCY_CONFLICT、FILE_TOO_LARGE、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：仅上传人可在可写日记本确认；非上传人、失去日记本写权限或未知媒体返回 404 `NOT_FOUND`。按账号使用独立桶限流，每分钟 60 次，含重试；超限返回 429 `RATE_LIMITED` 并携带 `Retry-After`。幂等记录保留 30 天，不重复创建任务或递增版本。同键同请求先复核当前上传人和日记本写权限，仍成立时重放原 202；失去权限返回 404 `NOT_FOUND`。相同键对应不同请求返回 409 `IDEMPOTENCY_CONFLICT`；换新键提交旧 `version` 返回 409 `VERSION_CONFLICT`。

初始化已预留配额，complete 不再核额。新请求版本不一致返回 409 `VERSION_CONFLICT`。complete 只核对对象存在、大小、声明类型和 checksum：对象未到返回 409 `MEDIA_STATE_CONFLICT`；对象存在时先按实际大小核对该 kind 上限，超过返回 413 `FILE_TOO_LARGE`；未超限但大小或声明类型与初始化不符、SHA-256 不匹配时返回 409 `MEDIA_STATE_CONFLICT`，不递增版本、不改变预留截止时间，保留有效预留并允许在原期限内重新上传；对象存储等依赖不可用返回 503 `SERVICE_UNAVAILABLE`。受理时在同一事务递增 `version`、转为 `PROCESSING` 并提交唯一 `VALIDATE_MEDIA` 任务，返回 202 Media；重复确认不得创建第二个活动任务。

仍为 RESERVED 的预留自创建满 24 小时即不能 complete，返回 409 `MEDIA_STATE_CONFLICT`；已受理并处于 PROCESSING 的媒体不受此限，已成功的同键同请求在截止后仍重放原 202。complete 不执行实际内容校验，不返回 415；后台 `VALIDATE_MEDIA` 异步校验实际内容（包括视频编码），最终失败时媒体转为 FAILED，并立即且仅一次释放日常配额。处理中的暂时失败不释放配额；缩略图失败只更新 thumbStatus，不改变媒体状态或配额。截止时刻起媒体立即退出日常配额计算，后台只清理未引用对象且不重复释放。

### GET /media/{id}

上传人可查询待绑定媒体。已绑定媒体的查询沿用可读日记的权限。回收站条目返回 404。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）。
- 成功：200 Media。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：未绑定媒体仅上传人可查询，处于 `DELETING` 时仅仍有访问资格的上传人可见；已绑定媒体的查询沿用可读日记的权限，未获授权、`DELETED` 状态或回收站条目统一返回 404 `NOT_FOUND`。按账号使用独立桶限流，每分钟 120 次，含重试；超限返回 429 `RATE_LIMITED` 并携带 `Retry-After`。查询只读，不递增版本、不延长保留期，也不恢复绑定资格。

未绑定媒体自首次进入 READY 起保留 7 天，满 7 天即不能绑定或签发下载 URL，返回 404 `NOT_FOUND`；满 24 小时的 RESERVED 同样不能再绑定。处理耗时不占用这 7 天，重试和缩略图变化不续期，首次绑定后停止计时。满 7 天后媒体立即退出日常配额计算，不依赖后台清理；后台只清理未引用对象且不重复释放。清理完成后媒体进入 `DELETED`，查询返回 404 `NOT_FOUND`。

### DELETE /media/{id}

上传人按版本取消或删除可写日记本中的未引用媒体，取消范围包含 RESERVED、PROCESSING、READY 和 FAILED。已引用媒体（含墓碑引用）返回 409；回收站条目返回 404。同键同请求在访问资格仍成立时重放原 202，不重复创建清理任务或释放额度。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）；query version*（integer，最小 1）；header Idempotency-Key*（string，最短 16，最长 128）。
- 成功：202 Media。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、VERSION_CONFLICT、MEDIA_STATE_CONFLICT、MEDIA_IN_USE、IDEMPOTENCY_CONFLICT、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：仅上传人可在可写日记本取消或删除未引用媒体，且媒体不能位于回收站；非上传人、失去日记本写权限或未知媒体返回 404 `NOT_FOUND`。按账号使用独立桶限流，每分钟 60 次，含重试；超限返回 429 `RATE_LIMITED` 并携带 `Retry-After`。幂等记录保留 30 天。同键同请求先复核当前上传人和日记本写权限，仍成立时重放原 202；失去权限返回 404 `NOT_FOUND`。相同键对应不同请求返回 409 `IDEMPOTENCY_CONFLICT`；换新键提交旧 `version` 返回 409 `VERSION_CONFLICT`，提交当前 `version` 且媒体已处于 `DELETING` 或 `DELETED` 返回 409 `MEDIA_STATE_CONFLICT`，不重复创建清理任务或释放配额。

媒体被任一 `entry_media` 引用时返回 409 `MEDIA_IN_USE`，包括引用它的日记已软删除、仍在 30 天墓碑期的情况；此时不取消、不删除对象、不释放配额。受理时在同一事务递增 `version`、转为 `DELETING`，取消成功即立即且仅一次释放日常配额，并提交唯一 `DELETE_MEDIA` 任务。取消后不再签发上传链接，也不接受新的 complete 请求；`DELETE_MEDIA` 最早执行时刻为 `min(取消时刻 + 15 分钟, 预留创建时刻 + 24 小时) + 15 分钟`，式中 min 取已签发 PUT 链接的最晚失效时刻，末尾 15 分钟用于等待在途 PUT。已到该时刻的可在删除前再次复核引用后立即清理。超长 PUT 可能超过该宽限并在对象删除后完成而留下孤立对象，后续补孤立对象巡检，本阶段不实现。迟到的 `VALIDATE_MEDIA` 结果不得改变 `DELETING` 或 `DELETED` 状态。

清理任务最多执行 5 次，逐次延长重试间隔；最终失败保留媒体和任务记录并告警。重复取消或清理不重复释放配额；已过预留或未绑定保留截止的媒体不再计入日常配额。

### GET /media/{id}/download

对当前有权读取的 READY 媒体签发 300 秒下载 URL；从未绑定媒体自首次进入 READY 满 7 天后不再签发。回收站条目返回 404。

- 鉴权：Bearer token。
- 参数：path id*（string，格式 uuid）。
- 成功：200 Download。
- 错误：VALIDATION_ERROR、UNAUTHENTICATED、NOT_FOUND、MEDIA_NOT_READY、RATE_LIMITED、INTERNAL_ERROR、SERVICE_UNAVAILABLE。

实现说明：下载签名独立按账号每分钟限流 120 次，含重试；超限返回 429 `RATE_LIMITED` 并携带 `Retry-After`。仅当前有权读取且 READY 的媒体可签发；从未绑定媒体自首次进入 READY 满 7 天后立即停止新签发和绑定，返回 404 `NOT_FOUND`。下载 URL 有效 300 秒，过期后客户端重新请求，不把过期 URL 存入数据库。

## 错误码

| 错误码 | HTTP | 可重试 | 含义 | 用户动作 |
|---|---:|---|---|---|
| VALIDATION_ERROR | 400 | 否 | 请求体、查询参数、路径参数或必填请求头不合法 | 按 details 修正请求 |
| INVALID_CODE | 400 | 否 | 验证码错误、过期或已使用 | 重新获取验证码 |
| EMAIL_TAKEN | 409 | 否 | 邮箱已注册 | 直接登录或找回密码 |
| INVALID_CREDENTIALS | 401 | 否 | 邮箱或密码错误 | 检查输入；连续失败触发限流 |
| INVALID_REFRESH_TOKEN | 401 | 否 | refresh token 无效、过期或已轮换 | 重新登录 |
| UNAUTHENTICATED | 401 | 否 | access token 缺失、无效或过期 | 刷新 token；失败则重新登录 |
| NOT_FOUND | 404 | 否 | 资源不存在或当前用户未获操作授权（含回收站非本人、原日记非作者或失去访问资格）；未绑定媒体仅上传人可查询或操作，DELETING 仅仍有访问资格的上传人可见，DELETED 查询返回此码；已绑定媒体查询沿用可读日记权限，失去可写本权限返回此码；未绑定 READY 媒体自首次就绪满 7 天后不能再绑定或签发下载 URL，已满 24 小时预留截止的 RESERVED 也不能再绑定 | 返回列表刷新 |
| VERSION_CONFLICT | 409 | 是 | version 与当前资源不一致；媒体 complete 或取消使用新 Idempotency-Key 提交旧 version 时也返回此码 | 重新加载后合并再提交 |
| ORIGINAL_ENTRY_UNAVAILABLE | 409 | 否 | 回收站附件的原日记对当前用户可披露但不可写：未过 purgeAfter 的墓碑或已归档的日记本 | 恢复原日记或取消恢复 |
| ATTACHMENT_LIMIT_EXCEEDED | 409 | 否 | 恢复到原日记后混合附件数将超过 20 个 | 先在原日记移除其他附件后再恢复 |
| MEDIA_NOT_READY | 409 | 是 | 媒体尚未 READY，不能绑定或下载。已满 24 小时预留截止的 RESERVED 不能 complete（MEDIA_STATE_CONFLICT）或绑定（NOT_FOUND），已满 7 天未绑定期限的 READY 不能绑定或签发下载 URL（NOT_FOUND），均不返回本码 | 仅在保留期内轮询媒体状态，READY 后重试；已过截止时重新初始化或改选其他媒体 |
| MEDIA_IN_USE | 409 | 否 | 媒体已被日记引用，不能删除；包括引用日记已软删除、仍在 30 天墓碑期的情况 | 先解除引用（墓碑期需等待 purge） |
| MEDIA_STATE_CONFLICT | 409 | 否 | 当前上传状态不允许该操作。上传初始化同键同请求重试时，原预留已过期或媒体状态不再是 RESERVED；仍为 RESERVED 的预留自创建满 24 小时后也不能 complete；complete 时对象未到、对象大小或声明类型与初始化不符、SHA-256 不匹配也返回此码，并保留原预留和截止时间；取消时换新键提交当前版本且媒体已处于 DELETING 或 DELETED 也返回此码，不重复清理。已受理的 PROCESSING 媒体不受预留截止限制，已成功的 complete 同键同请求重放原结果 | 在原预留期限内重新上传；已过截止或状态不允许时重新初始化上传，已进入删除流程时不重复取消 |
| IDEMPOTENCY_CONFLICT | 409 | 否 | 相同 Idempotency-Key 对应不同请求（含注册、首次 413 后换请求体、编辑 replaceMedia 意图变化及媒体 complete/取消的不同请求） | 换新键或复用原请求 |
| CONFIRMATION_INVALID | 409 | 否 | 确认令牌无效、已过期、已使用，或与首次 413 的原编辑内容不一致 | 重新提交编辑获取新的 413 和确认令牌 |
| ACTIVE_COUPLE_NOTEBOOK_EXISTS | 409 | 否 | 接受邀请时至少一方已有活跃情侣日记本；有效邀请保持未消费 | 待已有活跃关系解绑后再接受有效邀请 |
| FILE_TOO_LARGE | 413 | 否 | 附件超过该类型的单文件大小上限（恰好等于上限通过）；complete 时以实际对象大小为准，超过该 kind 上限返回此码 | 压缩或更换文件 |
| QUOTA_EXCEEDED | 413 | 否 | 账号日常存储配额不足；按每个媒体原始上传字节数计一次，恰好等于 10 GiB 可用，超出才返回；上传初始化已预留配额，complete 不再核额、不返回此码；取消成功或最终处理失败立即且仅一次释放，重试中的暂时失败、缩略图失败和整篇日记 30 天墓碑期不释放。仍为 RESERVED 的预留满 24 小时、未绑定 READY 满 7 天时，自截止时刻起立即退出日常配额计算，即使后台尚未清理也不占额度；已受理 PROCESSING、已绑定、整篇墓碑及回收站不按该规则释放，后台只清理未引用对象且不重复释放 | 清理日常媒体（墓碑到期前仍占配额）后重试；已过截止的预留或未绑定媒体不再占配额 |
| RECYCLE_BIN_QUOTA_EXCEEDED | 413 | 否 | 上传人回收站剩余容量不足，附件无法从日常配额转入；回收站独立 10 GiB，自移入起保留 30 天，恰好等于上限可用 | 逐项确认永久删除放不下的附件，或取消移除 |
| UNSUPPORTED_MEDIA_TYPE | 415 | 否 | 上传初始化声明的 MIME 类型、容器或文件扩展名不在该 kind 的允许范围内；complete 受理后的实际内容异步校验或处理最终失败转 FAILED，不返回此码 | 转为支持的格式 |
| INVALID_CURSOR | 400 | 否 | 游标无效、过期或与过滤条件不匹配 | 从第一页重新加载 |
| ENTRY_NOT_DELETED | 409 | 否 | 日记不在墓碑期，无法恢复 | 刷新列表 |
| PURGE_EXPIRED | 410 | 否 | 日记墓碑或附件回收站已超过保留期，不能恢复 | 无法恢复 |
| RATE_LIMITED | 429 | 是 | 请求频率超限；GET /media/{id}、GET /media/{id}/download、POST /media/{id}/complete、DELETE /media/{id} 分别按账号独立计数，每分钟 120、120、60、60 次，重试也计入 | 按 Retry-After 退避 |
| INTERNAL_ERROR | 500 | 是 | 未预期服务端错误 | 指数退避后重试；持续失败上报 requestId |
| SERVICE_UNAVAILABLE | 503 | 是 | 数据库、Redis 或对象存储等请求关键依赖暂不可用；complete 核对对象时对象存储不可用也返回此码 | 按 Retry-After 重试 |

## DTO 字段字典

下表列出各 DTO 的顶层字段。必填表示字段须出现；允许 null 的字段另列类型。嵌套对象结构、正则和条件约束见机器契约同名 schema。

### Error

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| details | 否 | 结构化值 |
| code | 是 | string，VALIDATION_ERROR / INVALID_CODE / EMAIL_TAKEN / INVALID_CREDENTIALS / INVALID_REFRESH_TOKEN / UNAUTHENTICATED / NOT_FOUND / VERSION_CONFLICT / ORIGINAL_ENTRY_UNAVAILABLE / ATTACHMENT_LIMIT_EXCEEDED / MEDIA_NOT_READY / MEDIA_IN_USE / MEDIA_STATE_CONFLICT / IDEMPOTENCY_CONFLICT / CONFIRMATION_INVALID / ACTIVE_COUPLE_NOTEBOOK_EXISTS / FILE_TOO_LARGE / QUOTA_EXCEEDED / RECYCLE_BIN_QUOTA_EXCEEDED / UNSUPPORTED_MEDIA_TYPE / INVALID_CURSOR / ENTRY_NOT_DELETED / PURGE_EXPIRED / RATE_LIMITED / INTERNAL_ERROR / SERVICE_UNAVAILABLE |
| message | 是 | string |
| requestId | 是 | string |

### CodeRequest

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| email | 是 | string，最长 254，格式 email |
| purpose | 是 | string，REGISTER / RESET_PASSWORD |

### CodeSent

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| challengeId | 是 | string，格式 uuid |
| expiresIn | 是 | integer，固定 600 |

### Register

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| email | 是 | string，最长 254，格式 email |
| password | 是 | string，最短 10，最长 128，格式 password |
| challengeId | 是 | string，格式 uuid |
| code | 是 | string |

### Login

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| email | 是 | string，最长 254，格式 email |
| password | 是 | string，最短 1，最长 128，格式 password |

### Refresh

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| refreshToken | 是 | string，最短 32，最长 512 |

### ResetPassword

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| email | 是 | string，最长 254，格式 email |
| newPassword | 是 | string，最短 10，最长 128，格式 password |
| challengeId | 是 | string，格式 uuid |
| code | 是 | string |

### TokenPair

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| accessToken | 是 | string |
| refreshToken | 是 | string |
| tokenType | 是 | string，固定 Bearer |
| expiresIn | 是 | integer，固定 900 |

### User

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| id | 是 | string，格式 uuid |
| email | 是 | string，最长 254，格式 email |
| displayName | 是 | string，最长 80 |
| version | 是 | integer，最小 1 |
| createdAt | 是 | string，格式 date-time |

### UpdateUser

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| displayName | 是 | string，最短 1，最长 80 |
| version | 是 | integer，最小 1 |

### EntryCreate

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| notebookId | 是 | string，格式 uuid |
| recordDate | 是 | string，格式 date |
| title | 是 | string，最长 120 |
| body | 是 | string，最长 20000 |
| mediaIds | 是 | 数组〈string〉，最多项 20，元素唯一；按顺序保存位置，仅可引用当前用户上传、同一日记本、保留期内的 READY 媒体；非 READY 返回 409 `MEDIA_NOT_READY`，过期未绑定（满 24 小时的 RESERVED 或满 7 天的 READY）返回 404 `NOT_FOUND` |

### EntryUpdate

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| recordDate | 是 | string，格式 date |
| title | 是 | string，最长 120 |
| body | 是 | string，最长 20000 |
| mediaIds | 是 | 数组〈string〉，最多项 20，元素唯一；按顺序保存位置，仅可引用当前用户上传、同一日记本、保留期内的 READY 媒体；非 READY 返回 409 `MEDIA_NOT_READY`，过期未绑定（满 24 小时的 RESERVED 或满 7 天的 READY）返回 404 `NOT_FOUND` |
| replaceMedia | 否 | boolean，缺省 false；缺省或 false 时 `mediaIds` 必须为空数组并保留已有附件及顺序（非空返回 400 `VALIDATION_ERROR`）；仅 true 表示按 mediaIds 全量替换（空数组清空），移除最后引用进入回收站或按确认永久删除 |
| permanentDeleteMediaIds | 否 | 数组〈string〉，最多项 20，元素唯一 |
| confirmationToken | 否 | string，最短 32，最长 512 |
| version | 是 | integer，最小 1 |

### MediaSummary

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| id | 是 | string，格式 uuid |
| kind | 是 | string，IMAGE / AUDIO / VIDEO / FILE |
| mimeType | 是 | string；READY 图片为实际正式对象格式，见 `x-mediaPolicy.imageProcessing` |
| sizeBytes | 是 | integer，最小 1，最大 209715200；原始上传字节数，图片处理后不变 |
| displayName | 是 | string / null，最短 1，最长 255 |
| width | 是 | integer / null |
| height | 是 | integer / null |
| durationMs | 是 | integer / null |
| thumbnailUrl | 是 | string / null，格式 uri；当前响应读取时签发的短期链接，不写入数据库或幂等快照 |
| thumbStatus | 是 | string，PENDING / READY / FAILED / NOT_APPLICABLE |

### Entry

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| notebookId | 是 | string，格式 uuid |
| isAuthor | 是 | boolean |
| authorDisplayName | 是 | string / null，最长 80 |
| id | 是 | string，格式 uuid |
| recordDate | 是 | string，格式 date |
| title | 是 | string，最长 120 |
| body | 是 | string，最长 20000 |
| media | 是 | 数组〈MediaSummary〉，最多项 20 |
| version | 是 | integer，最小 1 |
| createdAt | 是 | string，格式 date-time |
| updatedAt | 是 | string，格式 date-time |

### EntrySummary

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| notebookId | 是 | string，格式 uuid |
| isAuthor | 是 | boolean |
| authorDisplayName | 是 | string / null，最长 80 |
| id | 是 | string，格式 uuid |
| recordDate | 是 | string，格式 date |
| title | 是 | string，最长 120 |
| bodyPreview | 是 | string，最长 200 |
| media | 是 | 数组〈MediaSummary〉，最多项 20 |
| version | 是 | integer，最小 1 |
| createdAt | 是 | string，格式 date-time |
| updatedAt | 是 | string，格式 date-time |

### EntryPage

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| items | 是 | 数组〈EntrySummary〉 |
| nextCursor | 是 | string / null |

### OfflineEntry

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| id | 是 | string，格式 uuid |
| notebookId | 是 | string，格式 uuid |
| recordDate | 是 | string，格式 date |
| title | 是 | string，最长 120 |
| body | 是 | string，最长 20000 |
| version | 是 | integer，最小 1 |
| createdAt | 是 | string，格式 date-time |
| updatedAt | 是 | string，格式 date-time |
| isAuthor | 是 | boolean |

### OfflineEntryPage

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| items | 是 | 数组〈OfflineEntry〉 |
| nextCursor | 是 | string / null |

### DeletedEntrySummary

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| notebookId | 是 | string，格式 uuid |
| isAuthor | 是 | boolean |
| authorDisplayName | 是 | string / null，最长 80 |
| id | 是 | string，格式 uuid |
| recordDate | 是 | string，格式 date |
| title | 是 | string，最长 120 |
| bodyPreview | 是 | string，最长 200 |
| media | 是 | 数组〈MediaSummary〉，最多项 20 |
| version | 是 | integer，最小 1 |
| createdAt | 是 | string，格式 date-time |
| updatedAt | 是 | string，格式 date-time |
| deletedAt | 是 | string，格式 date-time |
| purgeAfter | 是 | string，格式 date-time |

### DeletedEntryPage

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| items | 是 | 数组〈DeletedEntrySummary〉 |
| nextCursor | 是 | string / null |

### Calendar

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| month | 是 | string |
| days | 是 | 数组〈object〉 |

### MediaInit

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| notebookId | 是 | string，格式 uuid |
| checksumSha256 | 是 | string |
| kind | 是 | string，IMAGE / AUDIO / VIDEO / FILE |
| mimeType | 是 | string，最长 100；允许值按 kind 见机器契约 `x-mediaPolicy`；初始化按原始上传格式声明，图片正式对象可能转为 PNG 或 JPEG；不带透明通道的 HEIC/HEIF 宽或高超过 65500 像素时转 PNG |
| sizeBytes | 是 | integer，最小 1；原始上传字节数，图片处理输出不改变该值 |
| displayName | 否 | string，最短 1，最长 255 |

### MediaUpload

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| id | 是 | string，格式 uuid |
| status | 是 | string，固定 RESERVED |
| version | 是 | integer，最小 1 |
| uploadUrl | 是 | string，格式 uri |
| headers | 是 | object |
| expiresIn | 是 | integer，1–900。本次签发的 PUT URL 实际有效秒数，不超过原预留的剩余有效时间 |

### Media

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| notebookId | 是 | string，格式 uuid |
| id | 是 | string，格式 uuid |
| kind | 是 | string，IMAGE / AUDIO / VIDEO / FILE |
| mimeType | 是 | string；READY 图片为实际正式对象格式，见 `x-mediaPolicy.imageProcessing` |
| sizeBytes | 是 | integer，最小 1，最大 209715200；原始上传字节数，图片处理后的正式对象和缩略图不改变该值，处理最终失败（含 `OUTPUT_TOO_LARGE`）也保留该原始值 |
| displayName | 是 | string / null，最短 1，最长 255 |
| status | 是 | string，RESERVED / PROCESSING / READY / FAILED / DELETING / DELETED；RESERVED 满 24 小时不能 complete，PROCESSING 不受此限；READY 未绑定满 7 天不能绑定或签发下载 URL；FAILED 为最终处理失败并已立即且仅一次释放日常配额；截止即退出日常配额，处理中的暂时失败不释放，缩略图失败只改 thumbStatus |
| version | 是 | integer，最小 1 |
| failureCode | 是 | string / null；异步媒体处理失败码，不是 HTTP 错误码，不进入 Error.code 或端点错误响应。status=FAILED 时已终败并立即且仅一次释放日常配额，sizeBytes 仍为原始上传字节数。图片单边或总像素超限为 `PIXEL_LIMIT_EXCEEDED`，提示「图片宽高或总像素超过限制，请缩小图片后重新上传」；正式图片输出超限为 `OUTPUT_TOO_LARGE`，提示「图片处理后超过 128 MiB，请缩小图片后重新上传」。恰好等于上限不触发这两个码 |
| width | 是 | integer / null |
| height | 是 | integer / null |
| durationMs | 是 | integer / null |
| thumbnailUrl | 是 | string / null，格式 uri |
| thumbStatus | 是 | string，PENDING / READY / FAILED / NOT_APPLICABLE；FAILED 不影响媒体状态或日常配额 |
| thumbFailureCode | 是 | string / null |
| createdAt | 是 | string，格式 date-time |

### RecycleBinBlockedAttachment

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| mediaId | 是 | string，格式 uuid |
| kind | 是 | string，IMAGE / AUDIO / VIDEO / FILE |
| sizeBytes | 是 | integer，最小 1，最大 209715200 |
| displayName | 是 | string / null，最短 1，最长 255 |

### RecycleBinItem

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| id | 是 | string，格式 uuid |
| notebookId | 是 | string，格式 uuid |
| originalEntryId | 是 | string，格式 uuid |
| kind | 是 | string，IMAGE / AUDIO / VIDEO / FILE |
| mimeType | 是 | string；READY 图片为实际正式对象格式，见 `x-mediaPolicy.imageProcessing` |
| sizeBytes | 是 | integer，最小 1，最大 209715200；原始上传字节数，图片处理后不变 |
| displayName | 是 | string / null，最短 1，最长 255 |
| width | 是 | integer / null |
| height | 是 | integer / null |
| durationMs | 是 | integer / null |
| thumbnailUrl | 是 | string / null，格式 uri |
| thumbStatus | 是 | string，PENDING / READY / FAILED / NOT_APPLICABLE |
| removedAt | 是 | string，格式 date-time |
| expiresAt | 是 | string，格式 date-time |

### RecycleBinPage

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| items | 是 | 数组〈RecycleBinItem〉，最多项 100 |
| nextCursor | 是 | string / null |

### RecycleBinRestore

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| version | 是 | integer，最小 1 |

### RecycleBinQuotaExceeded

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| code | 是 | string，固定 RECYCLE_BIN_QUOTA_EXCEEDED |
| message | 是 | string |
| requestId | 是 | string |
| details | 是 | object |

### Download

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| downloadUrl | 是 | string，格式 uri |
| expiresIn | 是 | integer，固定 300 |

### Health

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| status | 是 | string，固定 ok |

### Notebook

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| id | 是 | string，格式 uuid |
| kind | 是 | string，PERSONAL / COUPLE |
| status | 是 | string，ACTIVE / ARCHIVED |
| version | 是 | integer，最小 1 |
| createdAt | 是 | string，格式 date-time |
| archivedAt | 是 | string / null，格式 date-time |

### NotebookPage

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| items | 是 | 数组〈Notebook〉，最多项 100 |
| nextCursor | 是 | string / null |

### CoupleInvitation

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| inviteCode | 是 | string，最短 16，最长 128 |
| expiresAt | 是 | string，格式 date-time |

### AcceptCoupleInvitation

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| inviteCode | 是 | string，最短 16，最长 128 |

### DeleteAccount

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| challengeId | 是 | string，格式 uuid |
| code | 是 | string |

### AccountExport

| 字段 | 必填 | 类型与约束 |
|---|---|---|
| id | 是 | string，格式 uuid |
| status | 是 | string，PENDING / READY / FAILED |
| createdAt | 是 | string，格式 date-time |
| expiresAt | 是 | string / null，格式 date-time |
