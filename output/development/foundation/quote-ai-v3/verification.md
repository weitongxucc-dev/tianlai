# 天籁之声 `0.2.5+9` AI 配置与真实请求验证

日期：2026-11-14。范围仅为 AI 配置读取、MiniMax/DeepSeek HTTP 适配和 Android 真机安装验证；不包含模型质量、相册、云同步或 Agent 验收。

## 代码改动

- `AiConfigDevice` 增加进程内配置缓存；保存和清除后同步缓存，避免配置页与记录详情读取到不同状态。
- MiniMax 中国区更新到官方当前接口：ASR 使用 `https://api.minimaxi.com/v1/speech_to_text`、模型 `asr-1.0`；文本使用中国区 OpenAI 兼容的 `/v1/chat/completions`、模型 `MiniMax-M3.1-Flash`。
- ASR 按录音片段逐段上传，携带中文提示和 `response_format=json`，再按原顺序合并文本。
- 主用服务失败且未配置备用服务时保留真实 HTTP 错误，不再错误显示为“尚未配置”。
- API key 继续只通过 Android Keystore AES/GCM 保存，不进入 SQLite、备份包、源码、日志或本证据。

## 验证结果

- `flutter analyze --no-pub --no-version-check`：通过。
- `flutter test --no-pub --no-version-check`：49 项通过。
- 临时真实请求测试使用 App 自身 `DeepSeekPolishService`：HTTP 200，返回非空中文润色；测试文件执行后删除。
- 小米 15（ADB `a6d2f9b9`，Android 16 / HyperOS V816）安装 `0.2.5+9` 成功；本地 APK 与设备 `base.apk` SHA256 均为 `0bbc01360eef5b14bf480b11b3b66ccb0f85520cbffd9d8a0ce6966a9202bf6f`。
- 中国区 MiniMax Key 在 `api.minimaxi.com/v1/models` 验证有效；`/v1/chat/completions` + `MiniMax-M3.1-Flash` 返回 HTTP 200，`/v1/speech_to_text` + `asr-1.0` 返回 HTTP 200。小米 15 的 `0.2.5+9` 记录详情已显示“转写：已完成”；本次使用静音合成 WAV，服务返回空文本但完成状态正确。此前对海外 `api.minimax.io` 的 401 不代表该 Key 无效。

## 官方接口依据

- [MiniMax 中国区 ChatCompletion](https://platform.minimaxi.com/document/ChatCompletion)：中国区 API 域名、当前文本模型和接口说明。
- [MiniMax 中国区 T2A/API 文档](https://platform.minimaxi.com/document/T2A%20V2)：中国区 API 域名与语音能力说明。
- [DeepSeek Chat Completions](https://api-docs.deepseek.com/api/create-chat-completion)。

## 边界

中国区 MiniMax HTTP 已通过官方接口验证，小米 15 已完成真机转写状态闭环；下一步用真实中文录音核对识别文本质量和落盘内容。DeepSeek 作为文本润色备用，不承担本地音频转写。真实照片、模型输出质量、后台任务、云端和正式发布仍未验收。
