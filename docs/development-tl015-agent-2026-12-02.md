# TL-015 Agent 基础闭环收据

更新时间：2026-12-03（Asia/Shanghai）

## 范围

本收据覆盖本地 Agent runtime、DeepSeek Provider、受控工具 loop、陪伴工作台和本地备份恢复。暂不接外部连接器、通知、飞书、后台 worker 或外部写入。

## 已验证

- runtime、Provider、陪伴、备份和记忆回归已通过。
- `test/agent_workbench_screen_test.dart` 覆盖来源回溯、离线本地回答、任务和待确认记忆从 runtime 进入工作台、暂停／恢复任务、处理中消息和工具确认卡。
- `test/agent_provider_test.dart` 验证 OpenAI-compatible 请求、thinking disabled、tool_calls 解析。
- `test/agent_deepseek_smoke_test.dart` 已使用本地 `apps/tianlai/.env.deepseek.local` 完成一次真实 DeepSeek smoke。
- Agent 工具首批包含 `search_records`、`get_record`、`propose_memory`、`create_task`。读取工具自动执行，写工具先落 pending confirmation，确认后创建记忆提议或任务。
- 工具确认已支持原子领取、幂等创建和同一轮 Provider 续跑，应用内确认后可以继续生成回复。
- 新增 `AgentTaskRunner`，当前只执行已确认的本地只读 `search_records`／`get_record` 步骤，结果、失败和重试状态均持久化。
- 语音输入会以 `AgentInputType.voice` 保存，并记录平台转写来源。图片和文件入口保持明确的未接入状态。
- Provider 增加取消令牌、输入和输出上限、工具结果截断、有限重试和本地回退。无 Flutter binding 的纯 Dart 调用安全进入离线路径。
- 第二阶段补齐工具确认后的原子领取、工具结果写回、同一轮 Provider 续跑和重复确认防重。
- 新增 `AgentTaskRunner`，只执行本地只读 `search_records`／`get_record` 任务，步骤结果和失败状态可恢复。
- 输入边界记录 `AgentInputType.voice` 与平台听写来源，图片和文件输入显示未接入状态。
- Provider 增加取消 token、输入上限、输出 token 上限、工具结果截断、有限重试和本地 fallback。
- 任务 runner 失败会保留失败步骤和下一步重试入口，Provider 取消、超时和长度限制都回到本地可用路径。
- 第三阶段已把 DeepSeek SSE Provider 接入 AgentRuntime 和工作台，使用处理中 assistant 占位行逐段落库，最终复用同一行完成，并在完成时写回 `reply_to` 以保持会话历史和重试幂等。取消会把用户消息和处理中 assistant 标为 cancelled，断线仍走本地回退。
- 第三阶段新增只读 connector interface 和应用内任务恢复入口。
- 工作台在存在任务或记忆提议时使用受控原生渲染，避免 A2UI 非空动态树在当前依赖版本中的挂起；空动态区域仍保留 A2UI 路径。
- schema 15 已兼容迁移到 schema 16，新增 `agent_run_audits`。每次本地或在线请求记录输入／输出字符预算、工具结果预算、耗时、重试次数、失败、fallback 和取消原因。工具调用也有独立审计行，审计只保存计数和状态，不保存密钥或完整敏感请求。
- Agent 审计随本地备份导出和隔离恢复，迁移、普通成功、工具调用、在线失败回退和备份恢复均有测试覆盖。
- 当前数据库继续升级到 schema 17，保留 Agent 审计迁移并兼容成长片段表。
- P1.1 已把审计摘要接入工作台，显示处理中、成功、失败、回退本地、取消、重试次数、耗时和预算使用计数，不显示敏感请求内容。取消后的重试复用原 assistant、tool call 和 audit operation。
- Agent 相关定向静态分析无 error，保留 9 条既有 info 级风格提示。

实际命令如下。

```text
flutter test --no-pub --reporter compact test/agent_runtime_test.dart test/companion_memory_test.dart test/companion_screen_test.dart test/local_backup_test.dart
flutter test --no-pub --reporter compact test/agent_workbench_screen_test.dart test/agent_runtime_test.dart
flutter analyze --no-pub --no-version-check lib/agent lib/companion/companion_memory.dart test/agent_runtime_test.dart test/local_backup_test.dart test/agent_workbench_screen_test.dart
flutter test --no-pub --reporter compact test/agent_provider_test.dart test/agent_runtime_test.dart test/agent_workbench_screen_test.dart test/local_backup_test.dart
flutter test --no-pub --reporter compact test/agent_runtime_test.dart test/agent_workbench_screen_test.dart test/agent_provider_test.dart test/local_backup_test.dart
flutter test --no-pub --reporter compact test/agent_runtime_test.dart test/agent_provider_test.dart test/local_backup_test.dart
flutter analyze --no-pub --no-version-check lib/agent lib/records/record_repository.dart lib/export/local_backup.dart test/agent_runtime_test.dart test/agent_provider_test.dart test/local_backup_test.dart
flutter test --no-pub --dart-define-from-file=apps/tianlai/.env.deepseek.local --reporter compact test/agent_deepseek_smoke_test.dart
flutter test --no-pub --reporter compact test/agent_runtime_test.dart test/agent_workbench_screen_test.dart test/agent_provider_test.dart test/local_backup_test.dart
```

静态分析没有 error。工作区仍有既有 info 级风格提示。

## 不稳定边界

A2UI 非空动态组件在当前依赖版本中曾导致 widget 测试挂起。现已把任务和记忆提议切换到受控原生渲染，并用工作台测试覆盖可见状态和任务控制。数据库级恢复仍由 `agent_runtime_test.dart` 和 `local_backup_test.dart` 验证。

真实 DeepSeek smoke 已通过，当前 Agent 定向组合回归 30 项通过，包含 stream chunk、取消、工具续跑、工作台增量与审计摘要、流式 assistant `reply_to` 幂等、取消后工具与审计幂等、schema 17 迁移、预算字段、fallback 和备份恢复测试。预算／审计字段已落库并接入 runtime 与工作台，完整取消后断线续跑、原音绑定的语音输入、真实连接器、Android 后台 Agent、跨设备 Agent 恢复和跨安装隔离验收仍未完成。密钥只通过本地 dart-define 或 Android secure store 读取，不进入源码、日志和提交。TL-015 保持 OPEN。
