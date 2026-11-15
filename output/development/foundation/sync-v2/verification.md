# 本地同步队列与 Supabase REST 适配 `0.2.5+17`

日期：2026-11-15。对应 GitHub Issue [TL-007](https://github.com/weitongxucc-dev/tianlai/issues/7)。

## 本轮实现

- `sync_operations` schema 8 增加 payload、attempt_count、last_attempt_at 和 next_attempt_at。
- `LocalSyncQueue` 支持 due 查询、发送中认领、进程中断恢复、成功确认、失败记录和指数退避。
- 默认退避从 5 秒开始，按尝试次数递增，最多 1 小时；重试不会生成新的 operationId。
- `SupabaseSyncTransport` 使用 Data REST API `/rest/v1/sync_operations`，只接受运行时 project URL、publishable key、owner UUID 和可选 access token。
- 提交了带 RLS 的 Supabase migration：`supabase/migrations/202611150001_sync_outbox.sql`，覆盖同步操作、媒体状态和冲突表。
- 已在真实项目 `tianlai`（ref `bcsiymhldhgxkbskitrq`，`ap-southeast-1`）应用上述 migration，并补应用 owner 索引 migration；项目状态为 `ACTIVE_HEALTHY`。
- 记录仓库暴露 `syncQueue`，但在没有 Supabase 配置时不自动联网。
- `SupabaseSyncConfig.fromEnvironment()` 支持运行时 `--dart-define` 配置；没有完整配置时保持纯本地模式，只有带 Auth access token 才允许发送。

## 验证

- App 测试：61 项通过。
- 静态分析：通过。
- Queue fixture：成功发送、指数退避、到期重试、发送中断恢复。
- REST fixture：loopback HTTP server 校验 Data API 路径、apikey、Bearer access token 和 operation payload。
- 真实 Data API 边界：使用项目 publishable key、未认证请求尝试写入被返回 HTTP 401；没有写入测试数据。
- Supabase 表检查：三张表存在且启用 RLS；安全 advisor 与健康 advisor 无 lint；性能 advisor 目前只报告三项尚未被真实流量使用的索引 INFO，不再报告缺少 owner 覆盖索引。
- APK：`0.2.5+17`。
- APK SHA-256：`8b1188b7f4b3870cb30d1a91dc09aec41c1040b8813f9e775c143e0642a5d6dd`。

## Supabase 边界

- App 仍没有登录/Auth 流程，因此尚未取得真实 owner UUID 和用户 access token；真实队列写入被 RLS/Auth 边界阻止，不能把 HTTP 401 误报为成功同步。
- 当前只同步 `sync_operations` 结构化操作；媒体原件上传、Storage 策略、冲突合并和跨设备恢复仍未完成。
- 没有把 service_role/secret key、publishable key 或 access token 放入源码、APK、测试、备份或 Git。
