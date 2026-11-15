# TL-007 验证收据：Auth 会话与真实队列写入（sync-v3）

日期：2026-11-15　｜　执行环境：Windows 10 开发机（T14），Flutter 3.41.6 / Dart 3.11.4　｜　App 版本：`0.2.6+18`

## 本轮交付

- 邮箱 + 密码登录（`lib/sync/supabase_auth.dart`）：注册（`/auth/v1/signup`）与登录（`/auth/v1/token?grant_type=password`）直接返回会话，不发送任何邮件。
- 会话持久化：`SupabaseSessionBridge.kt` 通过 Android Keystore AES-GCM 加密存储；共享加密逻辑抽取为 `KeystoreCrypto.kt`，`AiConfigBridge` 改为复用，密文与别名不变。
- `CloudSync` 编排（`lib/sync/cloud_sync.dart`）：登录/注册 → owner 绑定检查 → access token 过期前 60 秒自动刷新并持久化 → 队列单轮发送。
- 账号隔离（PRD §12）：本地库首次发送即绑定 owner（`sync_settings` 表，数据库 v9）；换账号登录或直接 `syncOnce` 到不同 owner 均抛 `SyncOwnerMismatch`，待同步操作不上传。
- 「账号与同步」页面（记录页菜单进入）：未配置/未登录/已登录/登录失败状态，登录后自动同步一次；App 启动时尽力同步，失败不阻塞打开。
- 版本 `0.2.5+17` → `0.2.6+18`。

## 本地验证

- `flutter analyze`：No issues found。
- `flutter test`：73 项中 72 通过；1 项失败为 `recording_store_test.dart` 的真实首版库升级用例，依赖 gitignore 的开发机本地 fixture `output/development/foundation/production-records.sqlite`，本机不存在（环境缺口，与本次改动无关）；该用例的版本断言已同步更新为 9，在拥有 fixture 的开发机应通过。
- 新增测试：`supabase_auth_test.dart`（注册/登录/刷新/错误映射/JSON 往返）、`cloud_sync_test.dart`（首绑 owner、第二账号拒绝、过期刷新、登出保留本地、直接 syncOnce 跨 owner 拒绝、v8 升级、无原生桥读取为空）。

## 真实 Supabase 验证（2026-11-15 下午，本人参与）

项目 `tianlai`（`bcsiymhldhgxkbskitrq`，ap-southeast-1），凭据仅使用 project URL 与 publishable key，未使用 service role 或管理密钥。

1. **账号创建**：`POST /auth/v1/signup`（weitongxucc@gmail.com，密码登录方案）→ HTTP 200，返回会话；owner UUID `7cd6a9e4-6f17-40d7-8b84-1a89383187ea`。前提：项目已关闭 “Confirm email”（邮箱确认），删除了此前 OTP 流程遗留的同名未确认用户。
2. **真实队列写入**：以该会话 Bearer 令牌 `POST /rest/v1/sync_operations`（与 `SupabaseSyncTransport` 相同的端点、头与字段）→ HTTP 201；测试行 `verify-auth-20261115-001`（kind=create，status=succeeded）。
3. **读回核对**：`GET /rest/v1/sync_operations?operation_id=eq.verify-auth-20261115-001` → 返回该行，owner_id 一致。
4. **反向对照**：同一令牌但 `owner_id` 指向其他 UUID → HTTP 403（`42501` new row violates row-level security policy），RLS 隔离生效。
5. 测试行保留在 `sync_operations` 中（可在 Table Editor 删除）；验证后本地含令牌的临时文件已删除。

初始密码已当面交付本人；密码与令牌不出现在仓库、Issue 或本文件。

## 方案变更记录（相对 sync-v2 计划）

- 原计划的邮箱 OTP 验证码登录改为密码登录。原因：单人个人 App 无需邮件环节；Gmail 在大陆日常网络不可达，与 PRD 境内外可靠使用冲突；免费档邮件限流（2 封/小时）与 Gmail 链接预取消费一次性令牌使 OTP 不可靠。实测 OTP 两封邮件的链接均被扫描消耗（`otp_expired`），确认放弃。
- 不需要修改任何邮件模板（密码登录不发邮件）。
- Auth provider 状态实测：email=true、disable_signup=false、mailer_autoconfirm 已按上述操作关闭（即注册即确认）。

## 未验证项（保持 pending）

- 未构建 APK（本机无 Android SDK/JDK；需在开发机执行 debug/release 构建并更新指纹）。
- Keystore 会话桥、App 内登录页面、启动同步在模拟器/小米 15 上的实机行为未验证。
- 从 App 发起的真实队列写入（本轮为等价 HTTP 请求人工验证）、跨设备恢复、媒体上传策略仍按 TL-007 剩余范围推进。
