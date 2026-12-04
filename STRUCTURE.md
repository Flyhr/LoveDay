# 项目结构

## 目录树

```text
.
├── AGENTS.md                  # 仓库级 Agent 约束
├── README.md                  # 项目介绍
├── STRUCTURE.md               # 本文件：项目结构介绍
├── .gitignore
├── openapi.yaml               # HTTP 接口机器契约
├── schema.sql                 # 数据库初始 DDL
├── contracts/
│   └── error-codes.yaml       # 错误码单一来源
├── script/                    # 可复用脚本；按需创建，当前不存在
├── test/                      # 可重复执行的测试和合成夹具；按需创建，当前不存在；local/ 不入库
├── docs/                      # 计划、评审、归档；本地保留，不提交
├── .tmp/                      # 临时文件；本地保留，不提交
├── server/                    # NestJS API 最小工程（存活与就绪检查）
├── mobile/                    # Flutter 客户端（M0 创建）
└── infra/                     # Compose、环境模板；Caddy 与部署配置待接入
    ├── compose.dev.yaml       # 本地开发依赖：PostgreSQL、Redis、MailHog、SeaweedFS
    └── .env.example           # 开发变量占位模板；真实 .env 不入库
```

`infra/` 已提供本地依赖 Compose，`mobile/` 已包含 Flutter Android 最小工程。`server/` 已包含存活与就绪检查，worker、迁移及业务接口尚未实现。M0 验证本地开发环境，M1–M2 交付业务垂直切片。

## 职责

| 路径 | 职责 |
|---|---|
| `openapi.yaml` | 接口路径、方法、请求/响应、状态码与 schema 的机器契约 |
| `schema.sql` | 数据库基线 DDL；后续变更走迁移，不回头改历史 |
| `contracts/error-codes.yaml` | 错误码、HTTP 状态、可重试性与用户动作 |
| `server/` | 模块化单体 API（当前仅存活与就绪检查）；后台任务 worker、数据库迁移待实现 |
| `mobile/` | Flutter Android 客户端；iOS 在 Android 验收后启动 |
| `infra/` | Compose、环境模板；Caddy 与部署配置待接入 |
| `script/` | 可复用的开发、检查、seed 脚本；按需创建，当前不存在 |
| `test/` | 可重复执行的单元、集成、契约测试和合成夹具；按需创建，当前不存在；本地材料放 `test/local/` |
| `docs/` | 开发计划、评审、归档；本地保留，不入库 |

## 提交边界

- 文档只提交 `README.md`（项目介绍）和 `STRUCTURE.md`（项目结构介绍）。
- `docs/`、`test/local/`、`.tmp/`、`.env`、构建产物不提交。测试代码和合成夹具可逐文件检查后提交。
- 契约文件、`script/` 和后续应用代码按需提交。
- `AGENTS.md` 随仓库分发，供各工作树的执行模型读取。
- 当前没有 CI；后续如需接入 CI，先向用户申请权限。
