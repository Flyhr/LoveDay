# Android 客户端与交互

## 当前工程与职责

首发平台是 Android；[Flutter 入口](../../mobile/lib/main.dart) 已接入 B1 认证。[Android 工程](../../mobile/android/app/build.gradle.kts) 指定 minSdk 26、compileSdk 36、targetSdk 36 和 Java 17。release 配置目前使用 debug 签名，发布验收仍需正式签名。状态管理、网络、路由和安全存储已接入 riverpod、dio、go_router 和 flutter_secure_storage；drift 已作为 M2-4 加密草稿数据层接入，离线草稿入口、本地草稿列表/编辑器和前台单飞同步已接入；workmanager 仍未接入。有关版本下限见[决策](DECISIONS.md)。

访问令牌只放在内存，刷新令牌和注册幂等元数据写入 Android Keystore 支持的安全存储。并发受保护请求共享一次刷新，每笔请求最多重放一次。会话代号和串行安全存储写入隔离迟到响应。个人本在服务不可达时使用上一位已确认用户的本地权限，恢复联网后再校验会话。轮换结果不明时保留本地数据，避免重新使用可能已被服务器消费的刷新令牌。429 和 503 按 `Retry-After` 延后重试。

## 用户操作与界面状态

| 场景 | 实现约束 |
|---|---|
| 注册、登录、重置 | 注册由客户端生成并持久化幂等键，201 后直接使用返回的 TokenPair 自动登入；同一请求重试复用原键，服务端不可重放时按邮箱已注册转登录。202 后按 challengeId 继续注册；邮件异步到达，不假设立即收信。验证码按用途使用。`EMAIL_TAKEN` 保留邮箱并切到登录；`IDEMPOTENCY_CONFLICT` 清除旧键并要求重新获取验证码；`INVALID_CODE` 保留已输入内容。429/503 按 `Retry-After` 延后重试。错误信息告诉用户如何处理，避免暴露内部错误码。token 管理在 Widget 之外。 |
| 资料、归档与媒体操作 | PATCH /me、归档、媒体 complete 和删除使用响应中的 version，媒体也可从初始化响应取得版本。归档、媒体 complete 和删除在同一请求重试时复用幂等键。VERSION_CONFLICT 时重新加载并合并，IDEMPOTENCY_CONFLICT 时换新键；失去访问资格按 404 返回路径处理。 |
| 日记列表、日历、详情 | 列表只读 EntrySummary 的摘要字段，按需打开详情。缩略图失败显示占位，视频显示时长。按所选日记本查询月份和日期。 |
| 情侣关系与日记本切换 | 首页「日记本」或设置「情侣关系」进入在线笔记本列表，按游标分页展示个人本、活跃情侣本和已归档情侣本。个人本进入原个人时间线；情侣本进入在线时间线/详情并显示作者，活跃本可写、归档本只读。邀请码只保留在当前页面内存并可复制；接受邀请、解绑归档按版本与幂等键提交。解绑前二次确认可取消；归档后保留只读历史入口并允许重新绑定。离线点击沿用现有短提示，个人本离线路径不变。 |
| 编辑和附件 | 按服务端版本写入。上传、处理、可绑定状态应区分；媒体详情 `status=FAILED` 时按 `failureCode` 显示原因：`OUTPUT_TOO_LARGE` 显示「图片处理后超过 128 MiB，请缩小图片后重新上传」，`PIXEL_LIMIT_EXCEEDED` 显示「图片宽高或总像素超过限制，请缩小图片后重新上传」，不自动换格式、降级为 JPEG、降分辨率或丢透明。附件回收站空间不足时按返回清单逐项确认，部分确认不能触发删除。 |
| 最近删除与恢复 | 删除日记前二次确认，可取消；提示“30 天内可恢复”。最近删除展示剩余天数。由服务端判断是否过期和是否可恢复。 |
| 归档与权限变化 | 归档本只读。资源不可访问时提供返回路径；列表曾经展示过资源不能代替服务端授权。 |

页面处理加载、空、错误与重试、无权限或不存在，涉及离线操作时给出离线状态。输入框只保留动作提示，不添加营销文案、格式说明、快捷键说明或未确认的新入口。[产品](PRODUCT.md)

M2-3 已在 `mobile/lib/features/diary/` 接入个人文字日记页面（2026-12-08）：登录后默认进入 `/diary` 的当前账号 ACTIVE PERSONAL 本时间线，账号页与退出保留；时间线按记录日期分组并摘要分页；编辑器显示归属和中文日期，支持补写日期、空标题和非空正文；详情才读取全文并按版本编辑；月历按当前个人本切月、显示日期计数并可查看当天分页列表；最近删除显示服务端剩余天数与恢复按钮，删除前二次确认。页面只在当页保留未提交内容；登录态变化时清空日记状态，迟到响应不写入新账号；成功写入通过页内修订信号刷新时间线、详情、月历和最近删除。写入重试复用原幂等键，409 保留输入并提供重新加载/继续编辑，404/410 明确提示，429/503 使用短中文提示和延后重试。M2-4 第一切片已新增加密草稿数据层；第二切片已接入离线草稿入口、本地草稿列表/编辑器和前台同步。该轮 `flutter analyze` 退出 0，`No issues found! (ran in 5.2s)`；未运行构建、测试或真机，FILES、主流程与未验证边界见[交付](DELIVERY.md)。

M3-3 已在 `mobile/lib/features/notebooks/` 与 `mobile/lib/features/couple/` 接入 Android 情侣关系管理（2026-12-12）：首页「日记本」和设置「情侣关系」进入 `/notebooks`，按 `GET /notebooks` 的 `nextCursor` 每页 20 项加载个人本、活跃情侣本和已归档情侣本，支持下拉刷新、滚动或按钮加载更多、空/错/重试和 `INVALID_CURSOR` 重新加载。点个人本进入原 `/diary`，点情侣本以所选 `notebookId` 进入情侣时间线，详情显示记录日期、作者和正文；作者按 `isAuthor` 显示「我」，否则显示对方昵称，昵称为空时显示「对方」。生成邀请码后只在当前页面内存显示，可复制；接受邀请使用独立对话框，成功后刷新列表并实际进入新本。解绑前二次确认，取消不产生请求；确认时按当前 `version` 和 `Idempotency-Key` 调用归档，成功后更新本状态与版本、保留「已归档」历史入口，并允许再次生成/接受邀请。邀请、接受和归档在网络或 500 结果不明时复用原幂等键重试，4xx/冲突清键；404、409 `ACTIVE_COUPLE_NOTEBOOK_EXISTS`、409 `VERSION_CONFLICT`、429/503 分别提示并按 `Retry-After` 延后。情侣本时间线、详情和笔记本列表只走在线接口，不写入 drift、草稿或待同步队列；个人编辑器仍只查找当前账号的 ACTIVE PERSONAL 本。登录态或账号变化会清空列表/邀请码/错误并忽略迟到响应；重复打开本、邀请码提交和解绑均有进行中保护；详情与错误页提供返回路径。离线进入情侣入口沿用现有「网络不可用，请联网后重试」短提示，首页「个人本」和已有离线草稿路径不变。该轮定向格式检查、`git diff --check` 和 `flutter analyze --no-pub` 均退出 0，`No issues found!`；未运行构建、模拟器、测试或真机，文件、联调步骤与未验证边界见[交付](DELIVERY.md)。

时间线顶部显示当前日记本，编辑器顶部保留归属和记录日期。时间线按记录日期归组，卡片展示正文摘要及已有的附件缩略图；情侣本同时展示作者。月历与列表共用所选日记本。点选日期后，用同一 notebookId 和当天的 from、to 分页读取摘要。从详情返回时恢复原本、所选日期和列表位置。

M3-3 初次接入时情侣本时间线与详情为只读；M3-4 已把活跃情侣本扩展为双方可写的文字日记，归档本仍只读。作者标签先于摘要展示，归档本在顶部标注「已归档，只读」。情侣列表、时间线、月历、详情、最近删除和编辑器只使用在线 `entries`、`calendar` 与 `notebooks` 接口，不读取个人本缓存、不创建草稿，也不改变 `lastPersonalNotebookId`；个人编辑器与草稿恢复仍只针对个人本。离线触发情侣入口或页面内联网操作时显示现有短提示并保留返回路径和编辑输入；个人本离线查看、编辑和同步不受影响。

M3-4 已在 `mobile/lib/features/couple/` 接入 Android 活跃情侣本文字日记（2026-12-12）：双方可在线新建、作者本人可编辑、软删除和从最近删除恢复；时间线、详情、月历、最近删除与编辑器均按同一 `notebookId` 调用服务端，作者显示「我」、对方昵称或「对方」。月历按服务端篇数切月，选日后以同一本和当天 `from`/`to` 分页；录入沿用空标题、非空正文和补写日期。删除前二次确认可取消，提示 30 天内可恢复；最近删除只列本人在当前活跃情侣本中的可恢复项并显示剩余天数。月历始终只读，活跃本仅从时间线进入写入；归档本保留时间线、详情和月历只读，不提供写入、删除或恢复。页面状态不只依赖路由 `extra`：每个页面重新按 `GET /notebooks` 校验本子类型、归档状态和成员可见性，详情和编辑器再校验日记所属 `notebookId` 及作者；通用个人详情入口和草稿恢复路径也会拒绝非本人当前个人本的日记。编辑中解绑或失权导致写入 404 时，保留当页未提交文字、停止向该本写入；409 保留输入并提供重新加载或保留修改，404/410、429/503 `Retry-After` 与网络结果不明分别提示。所有页面按登录态代次丢弃迟到响应，退出或切号清除列表、详情、编辑内容与进行中状态。该轮定向格式检查、`git diff --check` 和 `flutter analyze --no-pub` 均退出 0，`No issues found!`；未运行构建、模拟器、测试或真机，文件与未验证边界见[交付](DELIVERY.md)。

归档本显示只读状态，仍有访问资格的成员可以打开历史日记及其附件。编辑过程中发生解绑时，再次提交以服务端权限检查结果为准；保留用户尚未提交的文字，结束向原本的写入。

### M3-5 交互与重试

接受邀请提交期间，返回键和点击遮罩不能关闭对话框。请求成功后返回日记本列表并打开新本，失败后可取消。键盘提交和按钮遵守相同的重试间隔。解绑卡片与重试按钮也检查解绑请求的等待时间。

日记本列表和情侣日记列表收到带 `Retry-After` 的 429 或 503 后，手动下拉、重试及加载更多会保留已有内容、错误和分页位置。情侣时间线和月历选日列表等待期间收到日记变更通知时，合并为一次到期刷新。单纯下拉不会安排自动重试。切换账号、日记本、日期或销毁页面时取消旧回调。个人本离线缓存和草稿同步规则不变。

恢复日记遇到幂等冲突时提示「恢复请求已变化，请重新尝试」。直接打开草稿时，若本地已知个人本 ID 与草稿所属本不符，显示「草稿不存在」并保留原数据。未记录个人本 ID 的旧草稿仍可在原账号下离线打开。

## 草稿与同步

草稿保存其所属 notebookId、记录日期、正文和附件顺序。恢复草稿时按已保存的归属打开。本地草稿已保存、附件正在处理、日记已成功提交是不同状态。单个附件上传失败时，在该附件位置提供重试；其余编辑内容和附件顺序保留。

Widget 只渲染和处理交互，repository/service 负责网络及持久化。离线创建和编辑时持久化草稿与客户端生成的幂等键；恢复联网后按顺序提交。同一请求重试复用原键，冲突保留草稿并提示重新加载后合并。遇到 429/503 遵循 Retry-After。下载链接到期后重新签发。语音转正文、录音和其他权限在使用时说明用途，拒绝权限应保留可操作的降级路径。

M2-4 按 API origin 和服务器确认的账号 ID 分库，使用 Drift NativeDatabase 与 SQLite3MultipleCiphers（`chacha20`）加密，密钥存于独立于会话令牌的安全存储命名空间。Android 实际原生资产用 `PRAGMA cipher` 检查加密支持，配置密钥后再核对活动 cipher 和文件头。登录页在本地访问未锁定且 origin 匹配时开放「本地草稿」，个人本菜单和现有编辑器也能打开草稿。恢复时使用已保存的归属、日期、标题和正文。

保存先写本地。已确认在线会话在前台按队列顺序单飞同步，重复请求复用原键。退到后台后不开始下一笔发送，已发出的请求仍可确认结果。成功只清理匹配的本地修订。429/503 遵循 `Retry-After`。409 时保留草稿，核对结果限于发起核对的账号和草稿。超过 30 天的未确认写入转人工核对。未同步的本地草稿无自动保留期限。显式登出、服务器确认会话失效或安全存储失效时锁定本地入口。刷新令牌轮换结果不明时保留本地入口，服务重新可达后提示手动登录。手动删除需要二次确认，有任一发送中或结果未确认的同步项时，提示检查服务器是否已有日记。

### 个人本离线缓存与会话恢复

联网并确认账号后，App 会把个人本的有效文字日记逐页保存到本机加密库。缓存按账号和服务地址隔离。下载中断时保留已有内容，完整扫描后才清理由服务器移除的缓存。升级本地数据库保留旧草稿、队列和密钥。

在线与离线启动共用首页，底部导航提供「首页」「设置」。从首页打开个人本后，时间线、月历和详情显示已缓存日记及其本地修改。编辑先保存到本地。离线点击最近删除、删除、恢复、加载账号资料或退出时，当前页面显示短时提示。回网校验期间保留所在页面和未保存输入，刷新令牌并通过 `/me` 确认同一账号后，前台按原队列顺序同步，沿用版本校验和幂等键。遇到冲突或原文已删除时，保留本地修改供核对。

30 天会话期限以服务端时间和最近的成功签发或轮换为准。离线期间继续阅读、编辑和保存本机数据。服务器明确判定会话失效时，锁定本地入口并要求重新登录。轮换结果未知时保留安全存储的轮换标记，回网后要求手动登录。登录页仍可打开原账号、原服务地址下已授权的本地草稿。同一账号重新登录后恢复访问，App 彻底关闭时将待同步修改保留到下次打开。

## Windows 下通过 USB 部署到 Android 手机

这套流程用于本机调试和真机验收。使用项目工作树、Node.js 24、Docker Desktop、Flutter 和 Android SDK。下列 PowerShell 命令沿用本机已验证的 Flutter 3.50.1、JDK 21 和 Android SDK 36 路径，换电脑时修改前三个路径。每个新终端从仓库根目录开始。

### 1. 确认手机与工具

```powershell
$env:FLUTTER_ROOT = 'D:\softWare\flutter-3.50.1'
$env:JAVA_HOME = 'D:\softWare\jdk21'
$env:ANDROID_HOME = 'D:\softWare\android-sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:Path = "$env:FLUTTER_ROOT\bin;$env:JAVA_HOME\bin;$env:ANDROID_HOME\platform-tools;$env:Path"
flutter doctor -v
adb devices -l
flutter devices
```

手机打开 USB 调试，用支持传输数据的线连接。`adb devices -l` 应显示 `device`。显示 `unauthorized` 时，在手机解锁后确认这台电脑的 USB 调试授权。下文 `adb -d` 面向唯一的 USB 手机。接了多台手机时用 `adb -s <设备序列号>`。把下方 `$device` 设为要调试的手机在 `flutter devices` 中显示的 ID。

```powershell
$device = '替换为 flutter devices 显示的手机 ID'
```

### 2. 启动隔离的本机 API

已有本机测试 API 时，确认下文 `health` 返回 200，直接执行 USB 转发。首次搭环境时，启动 Docker Desktop，并从仓库根目录运行以下命令。使用未加载其他项目数据库环境变量的 PowerShell，避免 `DATABASE_URL` 或 `POSTGRES_*` 覆盖本节配置。命令创建单独的 Compose 项目 `loveday-usb` 和 Git 忽略的 `infra/.env.usb`。环境文件只生成一次，保留它即可复用同一数据库和测试账号。

```powershell
if (-not (Test-Path -LiteralPath 'infra/.env.usb')) {
    $usbEnvKeys = @(
        'EMAIL_ENCRYPTION_KEY_BASE64', 'VERIFICATION_CODE_HMAC_KEY_BASE64',
        'RATE_LIMIT_HMAC_KEY_BASE64', 'ACCESS_TOKEN_KEY_BASE64',
        'REGISTRATION_REPLAY_KEY_BASE64'
    )
    $usbEnvLines = @(
        'POSTGRES_DB=loveday_usb', 'POSTGRES_USER=loveday', 'POSTGRES_PORT=55432',
        'REDIS_PORT=56379', 'MAILHOG_SMTP_PORT=51025', 'MAILHOG_HTTP_PORT=58025',
        'MAIL_FROM=loveday@loveday.invalid', 'S3_ACCESS_KEY=unused-usb-access',
        'S3_SECRET_KEY=unused-usb-secret'
    )
    foreach ($usbEnvKey in $usbEnvKeys + @('POSTGRES_PASSWORD', 'REDIS_PASSWORD')) {
        $usbSecret = node -p "require('node:crypto').randomBytes(32).toString('base64')"
        if ($LASTEXITCODE -ne 0 -or $usbSecret.Length -ne 44) { throw '生成测试环境密钥失败' }
        $usbEnvLines += "$usbEnvKey=$usbSecret"
    }
    $usbEnvLines | Set-Content -LiteralPath 'infra/.env.usb' -Encoding ascii
}

$usbCompose = @('--project-name', 'loveday-usb', '--env-file', 'infra/.env.usb', '-f', 'infra/compose.dev.yaml')
docker compose @usbCompose up -d --wait postgres redis mailhog
if ($LASTEXITCODE -ne 0) { throw '隔离后端启动失败' }

$usbSchema = docker compose @usbCompose exec -T postgres psql -X -U loveday -d loveday_usb -tAc "SELECT to_regclass('public.users') IS NOT NULL"
if ($LASTEXITCODE -ne 0) { throw '无法检查隔离数据库' }
if (($usbSchema | Out-String).Trim() -eq 'f') {
    docker compose @usbCompose cp schema.sql postgres:/tmp/loveday-schema.sql
    if ($LASTEXITCODE -ne 0) { throw '复制初始 DDL 失败' }
    docker compose @usbCompose exec -T postgres psql -X -v ON_ERROR_STOP=1 -U loveday -d loveday_usb -f /tmp/loveday-schema.sql
    if ($LASTEXITCODE -ne 0) { throw '初始化隔离数据库失败' }
}

Set-Location server
npm ci --ignore-scripts
if ($LASTEXITCODE -ne 0) { throw '安装服务端依赖失败' }
npm run build
if ($LASTEXITCODE -ne 0) { throw '服务端构建失败' }
node --env-file=../infra/.env.usb dist/migrations/run.js up
if ($LASTEXITCODE -ne 0) { throw '隔离数据库迁移失败' }
```

在刚才的 `server` 终端启动 API。项目默认入口监听 3000，下列本机调试启动方式复用同一 Nest 模块、日志和路由前缀，并将接口绑定到 Windows 本机的 `127.0.0.1:53043`。如需手测前后台切换和发送中的删除提示，先在同一终端执行 `$env:LOVEDAY_USB_WRITE_DELAY_MS = '8000'`，再启动下方命令。它会让本机日记新建与编辑的响应延后 8 秒，给手机操作留出时间。其他场景可按 `Ctrl+C` 停 API，执行 `Remove-Item Env:LOVEDAY_USB_WRITE_DELAY_MS -ErrorAction SilentlyContinue`，再重新启动。

```powershell
@'
require('reflect-metadata');
const { NestFactory } = require('@nestjs/core');
const { Logger } = require('nestjs-pino');
const { AppModule } = require('./dist/app.module');

async function start() {
  const app = await NestFactory.create(AppModule, { bufferLogs: true });
  app.useLogger(app.get(Logger));
  const delay = Number(process.env.LOVEDAY_USB_WRITE_DELAY_MS ?? 0);
  if (Number.isInteger(delay) && delay > 0 && delay <= 15000) {
    app.use((req, res, next) => {
      const writingEntry =
        (req.method === 'POST' && req.path === '/api/v1/entries') ||
        (req.method === 'PUT' && /^\/api\/v1\/entries\/[^/]+$/.test(req.path));
      if (writingEntry) {
        const send = res.send.bind(res);
        res.send = (body) => {
          setTimeout(() => {
            if (!res.destroyed) send(body);
          }, delay);
          return res;
        };
      }
      next();
    });
  }
  app.setGlobalPrefix('api/v1');
  app.enableShutdownHooks();
  await app.listen(53043, '127.0.0.1');
}
start().catch((error) => {
  process.stderr.write(`Local API failed: ${error.code ?? error.name}\n`);
  process.exitCode = 1;
});
'@ | node --env-file=../infra/.env.usb -
```

如需注册合成账号，在另一个终端从仓库根目录执行 `Set-Location server` 和 `node --env-file=../infra/.env.usb dist/email/email-worker.js`。在电脑浏览器访问 `http://127.0.0.1:58025` 查看发到 `loveday.invalid` 测试地址的验证码。文字草稿验收只需 PostgreSQL、Redis 和已注册的测试账号。本节只检查 `/health`，完整 `/health/ready` 还检查对象存储。

### 3. 建立 USB 转发

回到配置了 Flutter 和 ADB 的终端，先检查电脑能访问 API，再建立转发。

```powershell
Invoke-RestMethod 'http://127.0.0.1:53043/api/v1/health'
adb -d reverse --list
adb -d reverse --no-rebind tcp:53000 tcp:53043
adb -d reverse --list
Set-Location mobile
```

手机上的 API 地址是 `http://127.0.0.1:53000`，Windows 后端是 `127.0.0.1:53043`。这里刻意使用不同端口，因为 Windows 曾将 53000 划入 TCP 排除范围。若映射已存在且正确，直接复用。USB 重新连接后先检查映射，再补建。保持手机侧 API origin 不变，草稿按 origin 和账号分库。

### 4. 选择运行方式

**日常改 Dart 界面**。首次启动或锁文件有变化时执行 `flutter pub get`，然后启动一个调试会话。`flutter run` 会按需构建、安装并运行，无需先单独打 APK。

```powershell
flutter pub get
flutter run --debug --no-pub -d $device --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000
```

- 保存 Dart 页面后，在这个终端按 `r`。Flutter 重绘界面并保留当前状态。
- 要重新执行 `main()`、页面初始化或重建 Provider 状态时按 `R`。这会重启 Dart 应用，已持久化的数据仍可读取。
- 手机已安装并打开同一工作树的 debug 包时，可用 `flutter attach --app-id com.loveday.loveday -d $device --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000` 接入同一进程，再按 `r` 或 `R`。按 `d` 断开调试器并保持 App 运行。
- 热重载和热重启只更新正在运行的调试代码。需要让修复留在 APK 里、验收真实冷启动，或改了原生代码、Android 配置、原生依赖或 `--dart-define` 时，重新启动 `flutter run` 让它构建安装一次，或使用下方的显式覆盖安装。[Flutter 热重载](https://docs.flutter.dev/tools/hot-reload)

**保留手机上的应用和数据，安装一个可冷启动的修正版**。先退出之前的 Flutter 调试会话，再从 `mobile/` 运行以下命令。首次使用此工作树或依赖有变化时，先在 `mobile/` 运行 `flutter pub get`。`--target-platform android-arm64` 适用于当前的 arm64 真机，换设备先用 `adb -d shell getprop ro.product.cpu.abi` 核对。

```powershell
flutter build apk --debug --no-pub --target-platform android-arm64 --dart-define=LOVEDAY_API_BASE_URL=http://127.0.0.1:53000
if ($LASTEXITCODE -ne 0) { throw '调试 APK 构建失败' }
$usbApk = 'build/app/outputs/flutter-apk/app-debug.apk'
Get-FileHash -Algorithm SHA256 -LiteralPath $usbApk
adb -d install --no-streaming -r -t $usbApk
```

首次构建可能下载 SQLite3MC 原生资产并校验哈希。等待 `Success` 后点手机桌面上的 LoveDay 图标。Android 16/ColorOS 若显示未验证应用提示，在手机上确认安装并输入手机锁屏密码。覆盖安装依赖相同的包名和签名，`INSTALL_FAILED_UPDATE_INCOMPATIBLE` 时先核对签名，保留手机上的现有应用和数据。[Android ADB](https://developer.android.com/tools/adb)

联调结束后，可在配置好 ADB 的终端用 `adb -d reverse --remove tcp:53000` 移除本次映射。需要暂停后端时，在 API 和邮件 worker 终端按 `Ctrl+C`，再从仓库根目录用本节的 `$usbCompose` 执行 `docker compose @usbCompose stop`。这保留隔离数据库，下次继续使用原账号。手机上的 LoveDay 和应用数据保留。

### M2-4 手动验收

使用步骤 4 的覆盖安装方式更新一次，再用两个合成账号 A、B 测试。真实冷启动用 Android 强行停止再点图标，测试期间保持 USB 连接。

| 场景 | 操作与预期 |
| --- | --- |
| 离线冷启动与单篇同步 | 账号 A 登录并进入个人本。执行 `adb -d reverse --remove tcp:53000`，写入唯一的测试正文，选昨天并保留空标题，保存为本地草稿。执行 `adb -d shell am force-stop com.loveday.loveday`，保持断网映射状态，点图标打开 App，进入「本地草稿」核对正文、日期和标题。执行 `adb -d reverse --no-rebind tcp:53000 tcp:53043`，必要时重新用 A 登录。确认时间线只有一篇匹配日记、草稿列表清空，重开 App 后仍只有一篇。 |
| 前台同步切后台 | 启用步骤 2 的 8 秒响应延迟。断开映射，保存两条独立草稿，恢复映射并触发同步。点同步后立刻按 Home，等至少 10 秒。第一条可以完成，第二条应留在队列。回到 App 后才开始第二条。对照 API 终端，在 App 后台时最多出现一条日记创建的 201，回到前台后才出现第二条。若进后台前两条都还没发出，后台期间应无 201。 |
| 核对响应与账号隔离 | 用 A 的两个客户端编辑同一篇合成日记，在旧版本上保存以触发冲突，再点「核对最新版本」。在详情响应延迟返回期间，或在核对对话框仍打开时，让 A 会话失效并进入 B。B 不能看到 A 的标题、正文或核对对话框。可先做普通退出后切到 B 的草稿隔离检查。只有切换与响应或弹窗重叠时，才覆盖这项竞态。 |
| 删除提示 | 启用步骤 2 的 8 秒响应延迟。断开映射，对合成日记保存一份编辑草稿，返回「本地草稿」。恢复映射，从草稿列表开始同步。发送中打开删除确认，应提示「保存结果尚未确认，服务器可能已有这篇日记。」点取消。旧结果未确认和新快照并存时，列表和编辑器应优先显示旧记录的核对状态。 |

另可检查弹窗打开后的状态变化。断开映射并保存一份全新的草稿，打开普通删除确认，暂时不要点「删除」。恢复映射，再按 Home 并打开 LoveDay 以触发前台同步。如果旧弹窗仍在，等请求开始且响应尚未回来时点「删除」。应先弹出「保存结果尚未确认」二次确认。点取消后删除终止，已在途的同步仍可正常结束。若同步在点按前已完成，这次未覆盖风险升级。

只有一台手机时也能在隔离库制造版本冲突。先在 App 写一篇标题为 `usb-m24-conflict-01` 的合成日记，打开编辑页并停留。在仓库根目录使用步骤 2 的 `$usbCompose` 执行下方命令，应返回一条更新。回到手机，修改正文并保存，即可看到冲突和「核对最新版本」入口。

```powershell
docker compose @usbCompose exec -T postgres psql -X -v ON_ERROR_STOP=1 -U loveday -d loveday_usb -c "UPDATE entries SET version = version + 1, body = body || ' [server edit]', updated_at = now() WHERE id = (SELECT id FROM entries WHERE title = 'usb-m24-conflict-01' AND deleted_at IS NULL) RETURNING version"
```

同一草稿有多笔待同步记录时，列表和编辑器优先显示最早需要核对的记录。处理后按同一规则刷新，无待核对项时显示最新记录。确认旧写入已落到服务器后，可在编辑器选择「标记已写入」。这一操作只处理旧记录，较新的标题、正文和排队内容仍保留，可回到列表点「同步草稿」。继续同步时遵循原版本校验。队列修复已用本地内存数据库做定向回归，真机操作仅作可选核对。

## 视觉、可访问性与平台

主色 #7566D8 用于装饰及大字号；白字正文使用 #6A5BC8，目标对比度至少 5:1。其他正文至少 4.5:1，触控目标至少 48dp。大面积背景用暖白或墨色；精确 token 和字体清单待确认。支持字体缩放、读屏、焦点顺序和减少动态效果，避免滚动时实时模糊。release 需关闭 allowBackup 或排除敏感数据，敏感页面按用途评估 FLAG_SECURE。Android 验收后再确定 iOS 迁移细节。[仓库约束 §9、§14](../../AGENTS.md)
