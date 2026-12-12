# Supabase 上线与验活

从仓库根目录执行。使用 PowerShell 5.1 或 7、curl 和 Supabase CLI 2.122.1（已核对下列参数）。在 Dashboard 核对目标项目的 Project Reference、Auth 邮箱登录、Data API 和 Storage 已启用。准备一个隔离的非匿名测试账号，其 access token 和客户端 publishable key 必须来自同一项目。CLI 使用已登录的部署账号或进程环境中的 `SUPABASE_ACCESS_TOKEN`。需要数据库密码时通过 `SUPABASE_DB_PASSWORD` 提供。

## 一键执行

2026-12-12 已将本仓库迁移文件的版本前缀与目标项目的六条迁移历史对齐。已有数据库先运行 `supabase migration list --linked` 按名字和内容核对，使用过旧前缀的其他部署需先核对历史，避免重放。托管 Storage 由平台管理表所有权，迁移会检查 `storage.objects` 已启用 RLS，未启用时会中止。

从密钥管理器向当前进程注入 `SUPABASE_PUBLISHABLE_KEY`、`SUPABASE_USER_JWT`。JWT 使用短期测试会话，发布到手机的配置仅包含 `SUPABASE_URL` 和 `SUPABASE_PUBLISHABLE_KEY`。网关用平台内置的 `SUPABASE_URL`、`SUPABASE_ANON_KEY` 验证身份。代理需要自己的 HTTPS 上游和服务凭据，在仓库外准备 dotenv 文件，变量为 `AGENT_CHAT_PROXY_URL`、`AGENT_CHAT_PROXY_TOKEN`、`AGENT_CONNECTOR_PROXY_URL`、`AGENT_CONNECTOR_PROXY_TOKEN`。仅使用健康检查和同步时可省略此文件。详见[网关动作与配置](functions/agent-gateway/README.md)。

```powershell
$ref = Read-Host '已确认的 Project Reference'
# 部署迁移与网关，随后自动验证
./supabase/deploy_supabase.ps1 -ProjectRef $ref -Deploy
# 如需配置代理，同时传入仓库外的 dotenv 路径
# ./supabase/deploy_supabase.ps1 -ProjectRef $ref -Deploy -SecretsFile $env:AGENT_SECRETS_FILE

# 已部署项目仅执行只读预检
./supabase/deploy_supabase.ps1 -ProjectRef $ref
```

脚本先向该项目的 Auth 验证测试账号，再预览并应用待执行迁移。它按 Project Reference 显式指定每个部署目标。重复执行会依据远端迁移历史跳过已应用 SQL，更新同名函数和指定的代理 secrets。如果某一步失败，脚本在该步退出，修正配置后可重新执行。

## 分步执行

```powershell
$ref = Read-Host '已确认的 Project Reference'
supabase db push --project-ref $ref --dry-run
supabase db push --project-ref $ref
# 使用代理时执行
supabase secrets set --project-ref $ref --env-file "$env:AGENT_SECRETS_FILE"
supabase functions deploy agent-gateway --project-ref $ref --use-api --no-verify-jwt
```

迁移创建带账号 RLS 的操作日志、提交游标、领域投影与私有 `user-media` 桶。函数自行用 Auth 的 `/auth/v1/user` 验证每个请求，拒绝匿名用户。`--no-verify-jwt` 将用户 JWT 校验交给这一处理器，兼容项目的非对称签名密钥。详见 [Supabase 函数认证](https://supabase.com/docs/guides/functions/auth)和 [CLI 参考](https://supabase.com/docs/reference/cli/supabase-db-push)。

## curl 验活

```powershell
$base = "https://$ref.supabase.co"
$url = "$base/functions/v1/agent-gateway/health"
$keyHeader = "apikey: $env:SUPABASE_PUBLISHABLE_KEY"
$authHeader = "Authorization: Bearer $env:SUPABASE_USER_JWT"
curl.exe -sS -w ' HTTP %{http_code}\n' -H $keyHeader $url
curl.exe -sS -w ' HTTP %{http_code}\n' -H $keyHeader -H $authHeader $url
curl.exe -sS -w ' HTTP %{http_code}\n' -H $keyHeader -H $authHeader "$base/rest/v1/sync_operations?select=server_cursor&limit=0"
```

三次预期结果依次为 `401`、含 `{"status":"ok"}` 的 `200`、含 `[]` 的 `200`。启用了匿名登录的项目也可用匿名用户 JWT 重跑第二条，预期 `401`。遇到 `503` 先检查网关的 Auth 环境变量；代理未配置只影响对应代理动作。若 Data API 返回权限错误，核对 `public` 是否暴露、`sync_operations` 是否启用 RLS，以及 `authenticated` 是否具有该表的 SELECT、INSERT、UPDATE 权限（客户端通过 upsert 追加操作）。按目标项目的授权策略核准最小权限后复验。[Data API 权限说明](https://supabase.com/docs/guides/api/securing-your-api)

正式接入前，用两个隔离账号核验操作日志与 Storage 互不可见，用同一账号的两台设备核验生活字段往返和分叉冲突。只用合成媒体验证勾选前没有原件上传、勾选后云端副本摘要一致且本机原件保留。健康检查验证网关认证和只读 Data API 连通性，写权限、跨账号 RLS 与真机文件传输需这组集成验收。
