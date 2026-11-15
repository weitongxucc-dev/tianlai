# 本地同步契约 `0.2.5+15`

日期：2026-11-15。对应 GitHub Issue [TL-006](https://github.com/weitongxucc-dev/tianlai/issues/6)。本轮只实现本地契约，不部署 Supabase。

## 契约

- `sync_operations`：每个新建、追加、编辑、删除和媒体上传动作有稳定 `operation_id`、实体、动作类型、payload SHA-256、基线版本、本地版本、状态和删除标记。
- 同一 `operation_id` 与同一 payload 重试返回原操作；同 ID 不同 payload 拒绝覆盖。
- 状态固定为 `pending / sending / succeeded / failed / conflict`；失败可重试，冲突不会被静默覆盖。
- `sync_media_states` 单独记录媒体 `pending / uploading / ready / failed / deleted`、字节数、SHA-256 和错误；正文操作与媒体状态分开。
- `sync_conflicts` 保存本地/远端版本号和两份 payload 指纹，供后续人工或 Agent 解决。
- 删除通过 tombstone 操作表达，旧设备同步时不能仅凭缺少正文重新创建已删除实体。
- 记录保存、操作回执和媒体 ready 状态在同一 SQLite 事务中提交；数据库升级从 schema 6 到 7 创建新表。
- 本地 ZIP 导出恢复包含三张同步表，重复导入仍按 backupId 幂等跳过。

## 验证

- App 测试：55 项通过。
- 静态分析：通过。
- 重点 fixture：`sync/supabase-offline/v1`，覆盖 operationId 幂等、payload 冲突、记录保存回执、媒体独立状态、tombstone 和冲突记录。
- Android debug APK：`0.2.5+15`。
- APK SHA-256：`d8d68f64497fb3f1c034e59e0e89476f7ee864e22ac2684692879c0c9e96ff19`。

## 未纳入本轮

- 未接 Supabase、Realtime、Storage 或远端账号。
- 尚未实现网络队列、远端合并 UI 和跨设备端到端传输；本轮只保证本地状态可审计、可重试、可恢复。
