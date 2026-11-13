# 天籁之声 `0.2.5+7` 金句卡比例与 AI 配置候选

日期：2026-11-13。工作范围仅为 `apps/tianlai/` 与本目录证据；未修改 `packages/tianlai_music/`、根文档或 Agent 实验，未 commit/push。

## 本轮改动

- 金句卡新增 `1:1`、`3:4`、`9:16` 比例，长边固定至少 2048 像素；比例从 Flutter 对话框传到 Android Canvas。绘制前检查金句可用高度，过长返回错误，不静默截断；原照片仍只读并做前后 SHA256 校验。
- AI adapter 为 MiniMax 原音转写、MiniMax 文本润色和 DeepSeek 文本润色显式保留 endpoint/model 字段；转写 multipart 请求携带配置的模型名，DeepSeek 不作为本地原音转写服务。
- 新增 Android Keystore AES/GCM 桥 `AiConfigBridge.kt` 与 Dart `AiConfigDevice`。普通 SharedPreferences 只保存密文；key 不进入 SQLite、备份包、日志或源码。记录页提供“AI 配置”入口，记录详情按安全配置创建服务并显示当前配置状态。

## 宿主验证

- `flutter test --no-pub`：**48 项通过**，日志：[app-tests-final.log](app-tests-final.log)。包含 1:1/3:4/9:16 参数传递、原图不变、空金句拒绝、AI 权限、无凭据状态、幂等润色、模型字段请求体及既有录音/原音停止确认测试。
- `dart analyze --format=machine`：通过，空日志：[analyze-final.log](analyze-final.log)。
- `flutter build apk --debug --no-pub`：通过，日志：[build-final.log](build-final.log)。
- Android Kotlin 编译 `./gradlew :app:compileDebugKotlin --no-daemon`：通过；同一构建链随后生成最终 APK。

## Android 15/API 35 隔离验证

设备：`tianlai_foundation_api35`，`emulator-5562`，1080×2400，`-no-audio`，无宿主声音采集。

- [album-native-integration.log](album-native-integration.log)：`flutter drive --keep-app-running` 通过。真实 Android Canvas 生成三张 PNG，并解码核对尺寸：`2048×2048`、`1536×2048`、`1152×2048`；200 字超长金句收到 `PlatformException`，未生成静默截断结果。
- [ai-config-native-integration.log](ai-config-native-integration.log)：使用隔离测试字符串验证 Android Keystore 桥保存、读取、清除；清除后 `read` 返回空，随后读取 `shared_prefs/ai_config.xml` 无残留条目。未使用真实 API key，日志未输出测试 key。
- [install-final.log](install-final.log)：最终 APK `adb install -r` 成功，安装包版本为 `0.2.5`、versionCode `7`。

Flutter 第一次运行相册集成命令时未传项目 Android SDK 环境变量，工具报告无设备；保留了失败结果后固定到本项目 SDK 重跑，失败原因是工具环境选择，不是测试断言失败。

## APK 与源码绑定

- APK：[tianlai-0.2.5+7-debug.apk](tianlai-0.2.5+7-debug.apk)
- APK 大小：`197795614` 字节；SHA256：[apk-sha256.txt](apk-sha256.txt)：`3c771d4d7b57a5224756f343dcfbd9f0098f427dec3eac59d3adb67d9d304568`
- 最终 APK 安装后的 `base.apk` SHA256 与构建包一致，见 [installed-apk-sha256.txt](installed-apk-sha256.txt)。
- 源码/配置文件 67 个，指纹 `4b80dae0d7f311a1d234c12e31536690a3598417c2cb5ddbb3b576436aefa8cf`，清单见 [candidate-manifest.json](candidate-manifest.json)。清单生成后没有继续修改 App 源码。
- 前序 APK 与证据保留在 `output/development/foundation/` 的既有 `tianlai-debug.apk`、`recording-v2/`、`audio-stop-v3/` 和 `ui-v1/` 目录；音乐包源码未改动。

## 数据与验证边界

此前停止确认验证中，首次使用会清理同包 App 的 integration 工具流程时没有预先确认其卸载行为，隔离模拟器数据被移除；原库、WAV 和检查点已从事前备份恢复，并完成 SQLite 行级、WAV 字节/哈希和恢复后安装核对。该过程不涉及私人设备或用户媒体；不能把它描述成无间断升级。

本轮使用隔离合成图片、合成 WAV 和测试字符串，没有真实模型 HTTP、真实 API key、真实私人照片、真实人声或宿主音频。未验证小米 15、Android 7/7.1、真实耳机/听音、真实来电/锁屏策略、真实网络失败、模型质量、正式签名发布和生产接受。此前已有录音/原音停止确认的 focused tests、Android 15 隔离日志与 APK 仍作为独立证据，不被本轮比例/AI 验证替代。
