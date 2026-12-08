# 三线程执行基线（2026-12-02 历史归档）

> **状态：历史归档。** 现行分工、基线与验收入口请直接查阅 [development.md](development.md) 与 [development-backlog.md](development-backlog.md)。

更新时间：2026-12-03（Asia/Shanghai）

## 工作树基线

- 基线提交：`3edaabd chore: checkpoint implementation and handoff`
- 当前工作树包含 29 个已修改路径和 11 个未跟踪路径，包含设备收据、Agent runtime／工作台测试、三线程收据和 Blue Hour 文档更新。基线后续仍以 `git status --short` 为准。
- 本轮不使用 reset、restore 或覆盖写入清理现有改动。后续提交前按线程归属拆分变更。
- 设备证据仍需区分。小米 8 是目标设备，小米 15 的 Android 17 证据不能替代小米 8，Android 15 模拟器只能作为前置回归。

## Issue 归属

本轮已拆出三个执行跟踪 Issue：[TL-013 UI 收口](https://github.com/weitongxucc-dev/tianlai/issues/13)、[TL-014 设备可靠性](https://github.com/weitongxucc-dev/tianlai/issues/14)、[TL-015 Agent 基础闭环](https://github.com/weitongxucc-dev/tianlai/issues/15)。原始 Issue 保持开放，子任务按验收证据推进。

| 线程 | 主 Issue | 共享验收项 | 当前状态 |
| --- | --- | --- | --- |
| UI 设计收口 | TL-001、TL-002 | TL-003、TL-005、TL-009、TL-010、TL-012 的页面和状态验收 | P0 底座与基线仍为 Partial |
| 设备可靠性 | TL-004 | TL-003、TL-005、TL-009、TL-010、TL-011、TL-012 的 Android 系统边界 | 小米 8 短录音、62 秒分片、音频焦点中断和锁屏窗口已通过；Android 15 模拟器的 PNG 系统保存已通过，小米 8 系统选择器、Health Connect、系统保存和第二安装恢复保持未覆盖 |
| Agent 基础闭环 | TL-008 | TL-004、TL-006 的本地契约衔接 | 本地 runtime 和陪伴工作台基础闭环已有通过收据；真实模型、外部连接器、后台和跨设备恢复保持未覆盖 |

TL-006 保持本地操作、版本、冲突和媒体状态契约稳定。TL-007、真实模型、语音、飞书、主动通知和外部写入不进入本轮执行范围。

## 当前证据

- GitHub TL-001 至 TL-012 全部保持 OPEN。
- Android 15 模拟器原生音频回归已通过，日志含 `NATIVE_AUDIO_CONFIRMED`，不能替代小米 8 设备收据。
- 小米 8 `MI 8 / 54fa7441` Android 10 已通过非阻塞 `AudioRecord.read()` 的真实短录音收据，APK SHA-256 为 `3100994a1c5ae1a08b3f974821a607930b70bd3a29df2a1fdd4f85ca9f92cd42`。
- TL-014 已在小米 8 形成长录音分片、焦点中断和锁屏窗口收据，测试 APK SHA-256 为 `6543f653e0c7483203a3b75c8db9b29f81f2ade851c68de167ee9f03e30c565c`。Health Connect 探查确认设备没有 provider，选择器和真机系统保存保持未覆盖；主控已停止重复操作。
- Android 15 `emulator-5554` 已通过 `ACTION_CREATE_DOCUMENT` PNG 保存，APK SHA-256 为 `52fa5ac82805e7756f1b73e9daea8eae06bd627a0cdd6fe32fd9ba6dcfff2c348`。该证据不替代小米 8 真机保存位置。
- Agent runtime、Provider、工具 loop、陪伴、备份和记忆回归通过，工作台覆盖离线回答、来源回溯、工具确认、任务控制和消息恢复；DeepSeek controlled smoke 已通过。详细收据见 [TL-015 Agent 基础闭环收据](development-tl015-agent-2026-12-02.md)。`main.dart` 已调用消息和任务恢复，陪伴页已连接 Agent 工作台。
- UI 定向测试 38 项通过，收据见 `docs/development-tl013-ui-2026-12-02.md`。真实设备截图、TalkBack、IME、安全区和全站返回路径仍待验。
- Android 15 `emulator-5554` 的 `ui_device_test.dart` 已通过，截图管道写入浅色、深色、播放器、歌词、队列、130% 字号、空曲库和导入错误状态。该模拟器收据不替代小米 8 真机截图。
- Issue 完成前必须回填实际命令、设备、APK 指纹、日志和未验证项。

## 本轮顺序

1. 设备线程维护已有录音收据，并在有新设备条件时再评估照片／视频系统选择器、Health Connect provider、真机系统保存和第二安装恢复。
2. Blue Hour 设计线程维护唯一视觉契约，后续 Flutter 实现再补小米 8／小米 15 截图、全站返回矩阵、TalkBack、IME 和安全区证据。
3. Agent 线程保持本地闭环稳定，工作台任务、记忆和离线状态已有收据，真实模型与外部连接器另立范围。
4. 三线程证据归档后再更新 Issue 状态，不提前关闭。
