# 记录与 AI 连续工作流 `0.2.5+13`

日期：2026-11-15。对应 GitHub Issue [TL-004](https://github.com/weitongxucc-dev/tianlai/issues/4)。

## 本轮改动

- 记录详情的 AI 面板接入记录的有效 AI 权限；逐条排除后直接显示阻断原因，不提供会失败的请求按钮。
- 没有原音时显示明确下一步：先录音或直接补充文字；不把空录音误显示为可转写。
- 待确认润色为空时不再渲染空面板；确认后只保留已确认润色版。
- AI 状态面板同时显示 MiniMax 主用和 DeepSeek 备用配置状态。
- AI 面板的状态色、内容表面和边框读取 Material 3 语义主题。
- `AiTextState` 将空的 pending/confirmed 值归一化为未存在，保留原文和修正原文的空文本语义。

## 验证

- `flutter test --no-pub --no-version-check`：52 项通过。
- `flutter analyze --no-pub --no-version-check`：通过。
- 新 APK 版本：`0.2.5+13`。
- APK SHA-256：`0fcf1958ae0dd3ac8c2fb85823840d98a8123469b01aa7ad8d1236c9ab2dd3fc`。
- 未调用真实模型；测试继续使用合成音频、Fake provider 和受控 HTTP fixture。

## 边界

- MiniMax/DeepSeek 的真实请求和小米 15 上的 UI 仍需设备重新上线后验收。
- 原音、转写原文、用户修正和已确认润色仍分别保留；确认前不会写入正式润色版。
