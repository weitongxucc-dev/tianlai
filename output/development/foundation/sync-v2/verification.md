# 本地同步队列与 Supabase REST 适配 `0.2.5+16`

日期：2026-11-15。对应 GitHub Issue [TL-007](https://github.com/weitongxucc-dev/tianlai/issues/7)。

## 本轮实现

- `sync_operations` schema 8 增加 payload、attempt_count、last_attempt_at 和 next_attempt_at。
- `LocalSyncQueue` 支持 due 查询、发送中认领、进程中断恢复、成功确认、失败记录和指数退避。
- 默认退避从 5 秒开始，按尝试次数递增，最多 1 小时；重试不会生成新的 operationId。
- `SupabaseSyncTransport` 使用 Data REST API `/rest/v1/sync_operations`，只接受运行时 project URL、publishable key、owner UUID 和可选 access token。
- 提交了带 RLS 的 Supabase migration：`supabase/migrations/202611150001_sync_outbox.sql`，覆盖同步操作、媒体状态和冲突表。
- 记录仓库暴露 `syncQueue`，但在没有 Supabase 配置时不自动联网。

## 验证

- App 测试：59 项通过。
- 静态分析：通过。
- Queue fixture：成功发送、指数退避、到期重试、发送中断恢复。
- REST fixture：loopback HTTP server 校验 Data API 路径、apikey、Bearer access token 和 operation payload。
- APK：`0.2.5+16`。
- APK SHA-256：`89d5e7563116535e8dc0baab9ebd62e8b2194315ec8174d8541650d213a4c703`。

## Supabase 边界

- 当前没有项目 URL、owner UUID 或 publishable key，因此没有执行远端迁移、真实 REST 请求、RLS advisor 或 Data API 权限验证。
- 本地没有 Supabase CLI；迁移文件按官方 SQL/RLS 规则提交，待配置真实项目后执行并补充远端收据。
- 没有把 service_role/secret key 放入源码、APK、测试或 Git。
