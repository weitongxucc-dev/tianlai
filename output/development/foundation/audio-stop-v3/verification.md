# 停止确认修复候选 0.2.1+3

日期：2026-11-11。范围限 App 与本目录；未改音乐包接口、产品规则、根文档或 Agent 实验，未提交或推送。当前 HEAD `e6e701926b833a0c0f56ba4af742ea82f94b806d`；任务开始时为 `fdbe3791e6286b6557a07255c8351b87393019f1`，期间主控提交只涉及其他目录与开发状态，App／音乐源码未被该提交改变。

## 候选与绑定

- 正式入口 `apps/tianlai/lib/main.dart`，debug APK `tianlai-0.2.1+3-debug.apk`，versionCode 3、minSdk 24、targetSdk 36。
- 文件大小 `197091034` 字节；SHA256 `03d53bdf94aceb250dc052f9de0df28d86aa85640ab1d98f57a55074c9ae3351`。已安装 `base.apk` 同 hash，见 `installed-apk-sha256.txt`、`installed-package.txt`、`install-final.log`。
- 75 份 App＋实际音乐包源文件指纹为 `50258aea195bf1b6f3a50c36ccfd98833902d3303d34f34232390f7f4c2d4079`。算法及逐文件 hash、相对第二轮的 17 个变更路径见 `candidate-manifest.json`；源文件均早于最终 APK。
- 首版 APK hash 仍为 `a9b5ba7387a9589696fd19f331864bd4985f4bb33ba40fc8a252bcbefa64da4b`；`recording-v2/tianlai-0.2.0+2-debug.apk` 仍为 `624a8002a1c2cbccee1b2979c9250e2c6587f9bafd8eff461371442d4008b796`。第二轮收据未被本轮覆盖。

## 修复语义

录音启动前先取得音乐暂停对象。启动结果失败、状态不可读、停止返回非终态、停止命令失败或页面被销毁时，不能以“不自动恢复”为由解除占用。只有匹配会话的 `ready/interrupted/failed` 回执确认麦克风已停止后才整理及释放。泛用 `start` 错误不能当作拒绝启动证明；仅明确在调用原生服务之前拒绝的权限、前后台及参数校验结果可以证明未启动。

原生服务先释放麦克风，再发布终态；非终态检查点写入失败暴露为 `stopping`。AudioRecord 释放异常保留待释放对象和前台服务，显式停止命令可再次尝试释放，未确认期间不发布终态。页面显示停止未确认，隐藏暂停／继续等不合适的操作。全局错误保留恢复 owner，离开页面后仍可点击“确认停止音频”；多个错误不会互相覆盖。失败后的恢复解除占用时不自动播放音乐。

回听改用 App 自有 `OriginalAudioPlayback` / `AndroidOriginalAudioDevice`，音乐包保持原实现。每个回听实例使用独立 ID；暂停／释放检查会话、原生状态和 `playing=false`，命令失败仍保留原生对象及音乐占用。已发出 `start()` 的播放器即使即时 `isPlaying` 尚为 false，停止路径仍会调用原生 pause；错误状态必须释放后才确认。异步 prepare、页面销毁、分片切换、完成重播和旧会话 dispose 都由同一原生 owner 管理；页面销毁要等待原生释放完成，迟到的音乐租约或加载结果不能启动播放。

替换原因来自锁定版本 `just_audio 0.10.6` 的实际源码：`pause()` 在原生调用前更新 Dart playing，失败后再次 pause 会因 false 直接返回；`stop()` 捕获平台停用异常并返回。仅 await 这些 Dart 方法不足以作为本任务的原生停止证明。App 已移除直接依赖；音乐包自身的传递依赖与源码保持不变。Android 24/25 的回听焦点使用 legacy API，其余使用 AudioFocusRequest。

## 反例与验证

环境：Flutter 3.41.6 / Dart 3.11.4，JDK 为 Android Studio 内置 JBR；AVD `tianlai_foundation_api35`，`emulator-5562`，Android 15/API 35，1080×2400。启动参数含 `-no-audio -no-window -no-snapshot`，不采宿主声音。

| 检查 | 输入和可观察结果 | 证据 |
| --- | --- | --- |
| 首次反例 | 启动报错但 native 仍采集＋interrupt 失败；Dart 乐观暂停但 native 仍播放；dispose 未完成仍播放。旧实现 3 例失败，不能释放音乐 | `counterexamples-before-fix.log` |
| App 宿主测试 | 35 项通过，包括上述反例、原生 `start` 错误、非终态、状态不可读、销毁后恢复、延迟释放、迟到加载、错误 owner／回执、恢复 owner 不覆盖 | `app-tests-final.log` |
| 原生 Android 集成 | 真实 MediaPlayer 播放两个合成 WAV，暂停位置约 574 ms，保持位置继续，跨到第二片并完成，重播成功；旧 owner 释放返回 absent，不停止新 owner。真实 AudioRecord 启动后停止返回 ready | `native-integration-final.log` |
| 静态与构建 | `flutter analyze --no-pub` 无问题，`flutter build apk --debug --no-pub` 成功；diff 空白检查通过 | `analyze-final.log`、`build-final.log` |
| 中间构建录音／音乐 | 合成测试歌 PLAYING → 录音期间 PAUSED → 正常停止后恢复；原音播放期间音乐 PAUSED；确认离开录音页后服务结束且音乐不自动恢复 | `music-during-recording.txt`、`music-after-confirmed-stop.txt`、`music-during-original.txt`、`service-final-recording-left.txt` |
| 中间构建回听／重启 | 新录音 15.9 秒实际播放进度从 1 秒到 13 秒；旧 100 秒、4 片原音可播放；重启后旧记录及关联仍可见，不自动开始录音或音乐 | `06-native-original-playing.png`、`07-original-progress.xml`、`14-final-old-original-playing.png`、`15-final-original-progress.png`、`16-final-original-paused.png`、`23-final-restart.png` |
| 最终同 hash APK 回听 | 旧 100 秒、4 片补充原音加载、播放、暂停、继续、离开；截图中的播放／暂停按钮与原生 started→paused→started→release 记录对应。退出后音乐未播放 | `25-exact-apk-old-record.xml`、`26-exact-apk-original-playing.png`、`27-exact-apk-original-paused.png`、`28-exact-apk-original-resumed.xml`、`29-exact-apk-original-exit.xml`、`audio-exact-apk-original-exit.txt`、`music-exact-apk-original-exit.txt` |
| 最终同 hash APK 正式入口 | 安装包 hash 与候选一致，正式 main 入口及记录页可见，无录音服务及自动播放 | `installed-apk-sha256.txt`、`24-final-main.png`、`service-final-main.txt`、`music-final-main.txt` |
| 数据与文件 | 原 5 条 entries、6 条 revisions、6 条 operations、11 条 media、6 条录音草稿、11 条片段、3 条引用逐行一致；原 11 WAV 字节数／SHA256 全匹配。新增两条隔离录音草稿，2 WAV 全量解码且匹配数据库，15.9 秒及 19.5 秒、PCM16/16kHz/mono | `database-and-media-validation.json`、`new-media-validation.json`、`records-before.sqlite`、`records-after.sqlite`、`recordings-final.tar` |

截图 01–23 来自本轮中间构建，只复用相关行为未改动的证据；截图／页面快照 24–29 对应最终同 hash APK，不能将前者全部写成最终包重测。最终播放与暂停截图已目视检查，当前画面未见溢出。

最终回听退出后再次读回数据库，与已验证的 `records-after.sqlite` 逐字节相同，SHA256 `318c31266c8f040f18124b6cc2128d8c795ff7be9265cabe361db2a5211a6f15`。交接前重算 75 份源文件及三版 APK hash，均与候选清单相符。仅关闭本任务 `emulator-5562`，未清除 AVD；退出回执见 `emulator-shutdown.log`。

命令入口（在 `apps/tianlai`）：

```sh
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter drive --keep-app-running --driver=test_driver/integration_test.dart \
  --target=integration_test/audio_confirmation_android_test.dart \
  --device-id=emulator-5562 --no-pub
flutter build apk --debug --no-pub
```

没有重复运行音乐包 68 项测试；逐文件比对证明其与上一候选一致。此前 100 秒长录音、175.8 秒强停恢复、锁屏、来电、旧 WAV 全量解码的有效证据仍位于 `recording-v2`，本轮不重复声称重新完成这些实测。

## 首错与模拟器资料恢复

1. `native-integration-first-failure.log`：测试在 pause Future 返回后立即读取异步广播订阅中的旧 playing 值，期望 false、实际 true。改为等待原生暂停事件，再检查暂停期间位置稳定；没有改为相信乐观 Dart playing，也没有删掉底层暂停断言。
2. `native-integration-second.log`：回听流程已通过，后续录音权限为 false。测试安装／默认结束清理会卸载同包应用，之前的 grant 和隔离测试资料随卸载消失。先前未核实该工具行为是本次操作失误；不能将这次运行描述为无间断升级。
3. 已核对 Flutter 工具 `integration_test_device.kill()`、`FlutterDriverService.stop()` 的卸载逻辑及 `drive --keep-app-running` 参数。第三次通过原生权限弹窗授予前台录音权限后通过；最终集成运行显式保留应用并通过，不再卸载。
4. 旧库在首次集成运行前已备份为 `records-before.sqlite`，原 11 WAV 与检查点来自上一轮 `recordings-emulator.tar`。重新安装保存的 `0.2.0+2`，恢复原库与原音，再覆盖安装版本 3。`records-restored.sqlite` 与备份逐字节相同，SHA256 `4341c69e6305950d772406f459f70a0dd29bc39413d549eca4abdd8dc4f312d4`；恢复后和新增录音后的原始行／原件校验均通过。过程中一次 ADB stdin 传输停滞，已结束本任务对应进程并改用 push＋run-as cp/tar，最终以读回 hash 为准。
5. 音乐测试副本使用首版保留的合成 WAV 与 `production-library.json` 恢复，歌曲及记录关联正常；未证明卸载前最后播放位置被原样恢复。没有接触真实用户设备、资料或录音。

## 限制与交接

故障注入使用独立 nativePlaying／native recording 状态和受控平台回执，证明协调逻辑不会乐观释放；不是在 Android 驱动上制造出真实 stop/release 失败。原生正常路径已运行，API 24/25 分支仅编译。小米 15、真实麦克风及听音、耳机／蓝牙、真实来电、厂商后台策略、实际写满磁盘仍未验。

这是待主控复核的技术候选，不代表视觉还原或完整产品验收。没有新增附件、导出、云同步、模型、转写或 Agent 功能。初版及第二轮产物保持原样；本轮模拟器结束时关闭并保留 AVD 数据。源代码和新证据留待主控集成，没有自行 commit/push 或对其他聊天发消息。
