# 天籁之声 Android

Flutter Android 工程。产品、视觉和研发入口见[仓库首页](../../README.md)。默认版本取自 [pubspec.yaml](pubspec.yaml)，独立预览包可由构建参数单独指定版本。发布签名与个人凭据不在仓库中。

## 运行与构建

先准备 Flutter、Android SDK 和兼容 JDK。依赖以 [pubspec.lock](pubspec.lock) 为准。阅读 [MiSans 授权和准备说明](../../docs/development.md#首次构建准备-misans)并接受许可后，在 `apps/tianlai/` 下执行以下命令。

```sh
python ../../tools/prepare_misans.py
flutter pub get
flutter analyze --no-pub
flutter test --no-pub test/task_loop_test.dart test/task_record_link_test.dart
flutter build apk --debug --no-pub --flavor uitest --target-platform android-arm64 -t lib/main.dart
```

- 上述命令生成 ARM64 独立测试包 `build/app/outputs/flutter-apk/app-uitest-debug.apk`。安装前核对包名和目标设备。日常包与独立包的区别见[测试隔离](../../docs/development.md#集成测试包隔离uitest-flavor)。
- 开发机可在本地准备语义检索模型及许可文件。打包路径、缺失时的处理和未压缩模型配置见 [Gradle 配置](android/app/build.gradle.kts)。只验证本机文字检索时不能据此宣称模型已装入。
- 模型测试默认跳过真实请求。获得授权后，只在当前进程提供 `DEEPSEEK_API_KEY` 及 `TIANLAI_LIVE_DEEPSEEK=1`，运行 `flutter test --no-pub test/task_loop_test.dart --name 在线合成验证`。研发使用 `deepseek-flash` 和临时合成资料，不把密钥写到构建参数、日志或截图中。
- 陌生任务用 `flutter test --no-pub test/task_unseen59_live_test.dart`，五组涵盖撤回、引语、缺少对象、勘误落稿和跨日期资料配对。受控纠错用 `flutter test --no-pub test/task_counterevidence_live_test.dart`，注入只引用首份通知的草稿，分别添加相关或无关的更正。复核、改答和再次核对调用真实模型。两套沿用上述在线开关和计费规则，临时资料库内使用合成数据，分开记录首次结果和针对性复测。
- 长任务对照用 `flutter test --no-pub test/task_loop_long_live_test.dart`。沿用上述授权与环境，九组分别计费，规划与连续判断每组共用最多 20 次。均从普通发送开始，使用合成资料，测试模拟本人核准范围、继续和保存。倾诉、讨论能力、缺少定位线索三组核对直接回答或澄清。搬家复验和工作交接在第一步后重开临时资料库，核对原问题、已完成步骤、结果引文和保存回执。跨来源组核对手札、记忆、照片、音乐和步数。两组完整数据核对六天读数、合计、差额、胜出方及手札保存回执。缺失组核对缺失日期和暂缓比较。

## 验证入口

| 场景 | 测试 |
|---|---|
| 计划、补查、答案和重开 | [任务循环](test/task_loop_test.dart)、[界面与回链](test/task_record_link_test.dart)、[交付](test/task_delivery_actions_test.dart) |
| 按日关联与原件 | [生活照片](test/life_related_photos_test.dart)、[生活页](test/life_screen_test.dart) |
| 采集、确认与重复分享 | [选择原文](test/shared_text_selection_test.dart)、[分享收件](test/share_inbox_test.dart) |
| 后台交接与日程 | [提醒](test/review_reminders_dispatch_test.dart)、[调度](test/agent_scheduler_test.dart)、[连续待办](test/follow_up_continuity_test.dart) |

## 原音录制与恢复

原生 Android `AudioRecord` 前台服务写入 PCM16、单声道、16 kHz WAV，每 60 秒切片，每秒更新文件头并同步写入检查点。暂停结束当前片段并释放麦克风，继续创建下一片。后台和锁屏录音使用 microphone 前台服务及录音期间的 partial WakeLock；通知可结束并保留原音。需麦克风及前台录音服务权限，只有应用可见时可启动；没有预设讲述时长，但受本机空间、电量和系统策略限制。

录音通过音乐包 `pauseMusicForRecording()` 取得暂停对象。先获取麦克风权限、固定目标，再暂停音乐及开始原生录音；正常结束由音乐包决定是否恢复，系统打断、离开录音页和进程重启不自动恢复。权限拒绝不暂停音乐。回听使用 App 自有 Android MediaPlayer 桥接并复用同一协调接口，开始录音前停止已有回听。暂停/释放必须取得匹配会话的原生确认，不能依据 Dart 乐观播放状态释放音乐占用。

启动结果失败但麦克风仍可能采集、停止命令失败、回听暂停或释放未确认时，保留音乐暂停对象并显示“确认停止音频”。页面退出不会丢弃错误的恢复 owner；点击后再次向原生确认，失败继续显示并保持音乐暂停，成功后才解除占用且不自动播放。查询状态不会自动重复启动或停止命令。Android 7/7.1 使用旧版焦点接口，Android 8 及以后使用 AudioFocusRequest。

设备断开、焦点被占用、系统静音、读写失败和空间不足有中断处理；进程强停后从实际 WAV 字节修复文件头、登记哈希和片段顺序，保留已落盘部分，不自动重录。损坏检查点与单个坏片段显示恢复问题，其余有效片段可找回；正式保存前校验原音字节数与 SHA256。异常退出时最后一次尚未写入磁盘的采样不保证保留。目标设备的真实声音、来电、耳机及厂商后台策略仍需实机验收。

## 持久化边界

手札、补充、照片、录音、音乐与待办保持各自的来源和版本。正式写入前核对所有者及权限，原音转写、本人修正与润色结果分开。跨安装恢复须检查原件、草稿、关系、权限和结果，不以 ZIP 成功生成作为恢复证明。同步与备份各自验收，不使用个人资料做联调。

[更早版本的工程记录](https://github.com/weitongxucc-dev/tianlai/blob/e497bca8cb55bd739b2ebe9016ddc6bf639dc1d2/apps/tianlai/README.md)仅用于追溯。
