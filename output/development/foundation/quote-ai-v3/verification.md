# 天籁之声 `0.2.5+8` AI 配置与真实请求验证

日期：2026-11-14。范围仅为 AI 配置读取、MiniMax/DeepSeek HTTP 适配和 Android 真机安装验证；不包含模型质量、相册、云同步或 Agent 验收。

## 代码改动

- `AiConfigDevice` 增加进程内配置缓存；保存和清除后同步缓存，避免配置页与记录详情读取到不同状态。
- MiniMax 更新到官方当前接口：ASR 使用 `https://api.minimax.io/v1/speech_to_text`、模型 `asr-1.0`；文本使用 OpenAI 兼容的 `/v1/chat/completions`、模型 `MiniMax-M3.1-Flash`。
- ASR 按录音片段逐段上传，携带中文提示和 `response_format=json`，再按原顺序合并文本。
- 主用服务失败且未配置备用服务时保留真实 HTTP 错误，不再错误显示为“尚未配置”。
- API key 继续只通过 Android Keystore AES/GCM 保存，不进入 SQLite、备份包、源码、日志或本证据。

## 验证结果

- `flutter analyze --no-pub --no-version-check`：通过。
- `flutter test --no-pub --no-version-check`：49 项通过。
- 临时真实请求测试使用 App 自身 `DeepSeekPolishService`：HTTP 200，返回非空中文润色；测试文件执行后删除。
- 小米 15（ADB `a6d2f9b9`，Android 16 / HyperOS V816）安装 `0.2.5+8` 成功；本地 APK 与设备 `base.apk` SHA256 均为 `55ef3047d420538274bf0f5cfcb020215fffd97136ef6ecb3fb6424d1ed8d90c`。
- 真机记录详情显示 MiniMax、DeepSeek 均为“已配置”；点击“转写原音”已发出真实请求，服务器返回 `401 invalid api key`。这证明配置读取、Keystore 解密、网络和错误展示均已打通；当前 MiniMax key 本身不可用，不能把 ASR 写成成功。

## 官方接口依据

- [MiniMax Speech-to-Text](https://platform.minimax.io/docs/guides/speech-to-text)：`/v1/speech_to_text`、`asr-1.0`、单文件上限 500 秒/50 MB。
- [MiniMax OpenAI-compatible Chat Completions](https://platform.minimax.io/docs/api-reference/text-chat-openai)：`/v1/chat/completions`。
- [DeepSeek Chat Completions](https://api-docs.deepseek.com/api/create-chat-completion)。

## 边界

真实 MiniMax ASR 仍待用户提供有效的 MiniMax Open Platform/M Plan API key 后重试；DeepSeek 仅作为文本润色备用，不承担本地音频转写。真实照片、模型输出质量、后台任务、云端和正式发布仍未验收。
