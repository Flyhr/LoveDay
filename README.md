# LoveDay

LoveDay 是一个私人多媒体日记应用，支持个人日记和情侣日记。用户通过邮箱验证码注册、用密码登录，按日期回顾文字、图片、视频、录音和常见文件。编辑器支持语音转正文。首版优先交付 Android。

## 当前状态

- R0.1 计划与契约基线已完成；服务端已实现独立于外部依赖的存活接口 `GET /api/v1/health`，以及检查 PostgreSQL、Redis 和私有桶的就绪接口 `GET /api/v1/health/ready`，并完成了验证码请求、限流和开发邮件投递的隔离验收。注册、登录、会话刷新与登出、密码重置接口已实现。
- M0 本地依赖和 Android 最小构建已验证，服务端存活与就绪检查分别通过本地验收；最小 Android 工程位于 `mobile/`，已纳入仓库。M0 已完成契约、初始 DDL 与工作区集成的静态核对和独立审核。M1–M2 的注册到文字日记及日历垂直切片已实现。
- 开发文档位于 `docs/devpack_R0.1/`（7 份阅读文档与归档）和 `docs/plan/`（计划与评审），已纳入仓库；其余本地材料（`docs/local/`、`docs/test/`）不提交。

## 技术栈

- 服务端：Node.js 24 LTS、NestJS 11、PostgreSQL 16、Redis 7、S3 兼容存储
- 客户端：Flutter、riverpod、drift、dio、go_router
- 基础设施：Docker Compose、Caddy
- 契约：OpenAPI 3.1

具体版本、兼容性基线与变更规则见 [docs/devpack_R0.1/DECISIONS.md](docs/devpack_R0.1/DECISIONS.md)。

## 契约文件

- [openapi.yaml](openapi.yaml)：HTTP 接口机器契约
- [schema.sql](schema.sql)：数据库初始 DDL
- [contracts/error-codes.yaml](contracts/error-codes.yaml)：错误码单一来源

## 范围

首版支持本人访问个人日记和经双方确认后访问情侣日记。公开分享、社交、后台管理、支付、会员和 AI 分析不在首版范围。首轮采用 Android APK 侧载，账号删除、导出和隐私说明通过验收后开放注册。

## 目录

见 [STRUCTURE.md](STRUCTURE.md)。
