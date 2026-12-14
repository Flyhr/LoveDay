# 项目结构

## 目录树

```text
.
├── AGENTS.md                  # 仓库级 Agent 约束
├── README.md                  # 项目介绍
├── STRUCTURE.md               # 本文件：项目结构介绍
├── .gitattributes             # 文本换行符策略与二进制声明
├── .gitignore
├── .github/
│   └── workflows/
│       └── ci.yml             # GitHub Actions：服务端测试与 Android 静态检查
├── openapi.yaml               # HTTP 接口机器契约
├── schema.sql                 # 数据库初始 DDL
├── contracts/
│   └── error-codes.yaml       # 错误码单一来源
├── script/                    # 可复用脚本；按需创建，当前不存在
├── test/                      # 可重复执行的测试和合成夹具；local/ 不入库
│   └── server/                # 服务端单元、集成测试与支持代码
│       ├── entries/
│       ├── media/
│       ├── integration/
│       └── support/
├── docs/                      # 开发文档与计划；devpack_R0.1 与 plan 入库
│   ├── devpack_R0.1/          # 7 份阅读文档与 archive（已入库）
│   ├── plan/                  # 计划与评审记录（已入库）
│   ├── local/                 # 本地材料；不提交
│   └── test/                  # 一次性验证材料；不提交
├── .tmp/                      # 临时文件；本地保留，不提交
├── server/                    # NestJS API、邮件/媒体 worker 与迁移
├── mobile/                    # Flutter 客户端（M0 创建）
└── infra/                     # Compose、环境模板；Caddy 与部署配置待接入
    ├── compose.dev.yaml       # 本地开发依赖：PostgreSQL、Redis、MailHog、SeaweedFS
    └── .env.example           # 开发变量占位模板；真实 .env 不入库
```

`infra/` 已提供本地依赖 Compose，`mobile/` 已包含 Flutter Android 最小工程。`server/` 已包含存活、就绪、验证码、认证、日记、情侣本与媒体接口，以及邮件 worker、媒体 worker 和增量迁移。自动化测试位于 `test/server/`，CI 工作流位于 `.github/workflows/ci.yml`。M0 验证本地开发环境，M1–M2 交付业务垂直切片。

## 职责

| 路径 | 职责 |
|---|---|
| `openapi.yaml` | 接口路径、方法、请求/响应、状态码与 schema 的机器契约 |
| `schema.sql` | 数据库基线 DDL；后续变更走迁移，不回头改历史 |
| `contracts/error-codes.yaml` | 错误码、HTTP 状态、可重试性与用户动作 |
| `.gitattributes` | 文本文件统一 LF；二进制文件禁用换行转换 |
| `.github/` | GitHub Actions；server 作业执行 typecheck/build/test，android 作业执行 pub get/analyze |
| `server/` | 模块化单体 API、邮件/媒体 worker 与增量迁移 |
| `mobile/` | Flutter Android 客户端；iOS 在 Android 验收后启动 |
| `infra/` | Compose、环境模板；Caddy 与部署配置待接入 |
| `script/` | 可复用的开发、检查、seed 脚本；按需创建，当前不存在 |
| `test/` | 服务端 Vitest 单元与集成测试、合成夹具；集成用例缺 `TEST_*` 时明确跳过；本地材料放 `test/local/` |
| `docs/` | 开发文档与计划：`devpack_R0.1/`（7 份阅读文档与归档）与 `plan/`（计划）入库；`local/`、`test/` 为本地材料，不提交 |

## 提交边界

- 仓库文档包括 `README.md`（项目介绍）、`STRUCTURE.md`（项目结构介绍）、`docs/devpack_R0.1/`（阅读文档）与 `docs/plan/`（计划）。
- `docs/local/`、`docs/test/`、`test/local/`、`.tmp/`、`.env`、构建产物不提交。测试代码和合成夹具可逐文件检查后提交。
- 契约文件、`script/` 和后续应用代码按需提交。
- `AGENTS.md` 随仓库分发，供各工作树的执行模型读取。
- CI 定义在 `.github/workflows/ci.yml`，在 push 与 pull_request 时运行 server 与 android 两个作业；仅使用合成测试凭据。
