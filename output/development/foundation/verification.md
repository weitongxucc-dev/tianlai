# 底座验证 · 2026-11-11

## 候选与范围

工作区 `/Volumes/Dujiangyan-VM/雁阵音乐播放器`，本轮仓库刚初始化，无提交，未创建分支或 commit/push。独占改动在 `apps/tianlai/` 与本目录；未改音乐包、根权威文档、原型、旧小桐信箱或个人数据。未修改或连接 Supabase。

实现：独立 Android 应用 `app.yanzhen.tianlai`；SQLite 记录/补充/修订/幂等回执/草稿；两个独立权限字段；歌曲快照与内部音乐包接入；文字记录与修订界面。正文保持输入内容，未通过 AI 改写。

## 环境

- macOS arm64，Flutter 3.41.6 / Dart 3.11.4。
- JDK：`/Applications/Android Studio.app/Contents/jbr/Contents/Home`，OpenJDK 21.0.10。
- SDK：`/Volumes/Dujiangyan-VM/dujiangyan-dev-runtime/yaohe-android-sdk`，API 35/36 与 build-tools 35.0.0/36.0.0 已存在。
- 初始 `adb devices -l` 无设备。隔离模拟器 `tianlai_foundation_api35`，`emulator-5562`，Android 15/API 35 arm64，1080×2400，420 dpi，软件 GPU，无音频输出。AVD 在本目录 `avd/`，不复用旧 AVD 或用户安装数据。
- 合成音频 `foundation-tone.wav`：90 秒、16 kHz、单声道 PCM16，2,880,044 字节，SHA256 `acfe6d8ffd57ec3cbad496807fc4effd359575ee44dce695142ac24150495f3e`。只推送到隔离模拟器 Download，用于手选导入验证。

## 已执行

| 命令/检查 | 结果与证据边界 |
| --- | --- |
| `flutter create --platforms=android --org app.yanzhen --project-name tianlai apps/tianlai` | 成功生成独立工程 |
| `flutter pub get`，随后 `flutter pub get --offline` | 已解析内部音乐包与锁定依赖；联网下载有长等待，已缓存依赖可离线解析 |
| `flutter test --no-pub --reporter expanded` | 最终 11 项全部通过：8 项真实 SQLite FFI 数据测试＋3 项 Flutter 列表/详情/编辑器交互测试；原始日志 `host-tests.log`，不是 Android 设备验收 |
| `dart analyze lib test integration_test test_driver` | No issues found |
| `flutter build apk --debug --no-pub` 首次有效构建 | 在音乐包 `player_screen.dart:250` 首次失败：`num` 不能传给 Slider 的 `double`；音乐线随后已修正源码，本线未跨目录修改 |
| 新建 AVD | avdmanager 输出镜像 `devices.xml` 缺失警告，但已生成完整 config；隔离模拟器成功启动，`sys.boot_completed=1` |

宿主界面测试首次遇到 FFI 实际 I/O 与 Flutter fake async 的调度问题；调整测试为 setup 中开库、runAsync 排空 I/O 后通过，没有删除业务断言。懒列表测试也调整为指定外层 Scrollable 后定位，保留原有交互检查。

## Android 原生记录验证

Android 原生记录集成测试最终通过，日志 `android-integration.log`，截图 `screens/android-record-detail.png`。真实 sqflite 插件验证了中文新建、主卡片私密、追加、主文编辑、排除 AI、修订原文保留、歌曲快照重发幂等、关库重开及父对象有效范围。截图已人工查看，无溢出，正文/补充与权限可见。日志中的 `+2` 包含 tearDownAll，不解释为两个业务场景。

第一次实际运行发现列表刷新与详情刷新将 Future 作为 setState 回调返回值，已修正同根因入口并增加宿主回归用例；首次失败完整日志 `android-integration-first-failure.log`。

随后定位到真实交互缺陷：保存成功的 SnackBar 遮住底部继续补充按钮，快速进入编辑时又可能残留并遮住权限开关。修正为浮动提示避开底部动作，并在打开编辑器时移除上一条提示。此前名为 `android-integration-timing-failure.log` 的日志不应单纯解释为异步打开时序；遮挡证据还见 `android-integration-obscured-action.log`、`android-integration-policy-obscured.log`。

测试本身也修正了真实 Android 调度差异：等待编辑页关闭，避免把编辑框内文字误判为详情保存完成；输入后 pump 再点击刚启用的保存按钮；明确滚动列表定位。保留全部业务断言，并将 hit-test 警告设为失败，禁止点击被遮挡的控件后继续。原生测试使用隔离数据库 `foundation-acceptance-*.sqlite`，成功结束只清理该次测试数据库。

`dart format lib integration_test test_driver test`：11 文件、0 改动；`flutter analyze --no-pub`：No issues found；`flutter test --no-pub --reporter expanded`：11 项全部通过。分别见 `format.log`、`analyze.log`、`host-tests.log`。

## 正式入口模拟器闭环

使用 `flutter build apk --debug --no-pub` 构建 `lib/main.dart`，`adb install -r` 安装至隔离模拟器，`am start -n app.yanzhen.tianlai/.MainActivity` 启动。首次正式构建成功，耗时 65.1 秒；日志 `apk-build.log` 由最终构建覆盖保留。没有用测试目标 APK 交付。

1. 真实系统文件选择器进入 Downloads，手选 `foundation-tone.wav`，界面显示已保存 1 首、1:30、本地副本。`run-as` 对应用私有 audio 副本执行 SHA256，等于原件 `acfe6d8ffd57ec3cbad496807fc4effd359575ee44dce695142ac24150495f3e`，完整性通过；不是只根据扩展名或导入成功文案判断。
2. 点击播放；Android MediaSession 报告 PLAYING，无 error，metadata 为 foundation-tone。点击“为当前歌曲新建记录”，输入 `Foundation-song-record` / `Synthetic-song-record-v1`，单独关闭未来可见，AI 保持打开后保存。
3. 通过详情“继续补充”输入 `Synthetic-addition`；再编辑主文为 `Synthetic-song-record-v1-edited`，独立关闭 AI 参考。界面显示第二版、1 条补充、歌曲关联、私密与已排除 AI。
4. 从音乐底部切到记录页，前后 MediaSession 身份均为 `/media-session/15` 且 PLAYING；原始证据 `media-before-switch.txt`、`media-after-switch.txt`。这证明切页没有销毁会话，不等于目标手机锁屏/后台通过。
5. `am force-stop` 后 `am start`，PID 从 3678 变为 4370，见 `restart-process.json`。新进程曲库恢复 1 首；记录列表与详情恢复主文第二版、补充、权限与歌曲关联；展开第 1 版可看到完整旧正文。播放器恢复暂停位置约 0:14，重新播放后的截图进度为 0:22，系统会话日志也记录 16,023 → 30,029 ms。无声模拟器只验证解码/进度/系统状态，不声称听音。
6. 从播放器的“记录”页实际打开同一首歌曲的筛选结果，显示此记录与“全部记录”入口；截图 `screens/production-song-records.png`。发现其继承音乐包默认浅色主题后，在 App 的 `recordsBuilder` 内应用 `buildTheme()`，统一白底蓝色；这是 App 入口适配，未改音乐包。

`production-records.sqlite` 是 force-stop 后导出的**隔离测试数据**快照，宿主只读核验 `PRAGMA integrity_check=ok`：2 条 entry、3 条不可覆盖修订、3 个操作回执、0 草稿。主文未来可见/AI 均 false，补充保存的 AI 仍 true，但有效 AI 范围受主文限制。主文 song_id 等于音频 SHA256，并存在于音乐索引/队列。明细为 `production-persistence-evidence.json`，库索引为 `production-library.json`。这些是模拟器真实应用文件，不是预填到 App 的样例。

界面截图与 UI 树保存于 `screens/`；持续播放时 Android uiautomator 可能返回上次树快照，因此播放器记录页的最终可见状态以实际截图和系统播放状态共同核对，不把缓存树当作未发生交互。原生集成截图验证中文，正式入口测试文字使用隔离英文输入。

## 最终交付候选

- 文件：`output/development/foundation/tianlai-debug.apk`，**正式 `lib/main.dart` 入口**，多架构 debug 包，181,173,980 字节。
- SHA256：`a9b5ba7387a9589696fd19f331864bd4985f4bb33ba40fc8a252bcbefa64da4b`。
- 应用 ID `app.yanzhen.tianlai`；版本 `0.1.0+1`；最低 API 24，target/compile API 36。
- 最后仅在 App 回调补充记录主题，数据层与音乐源码未变；静态分析再次通过，最终构建成功（12.4 秒），见 `analyze.log`、`apk-build.log`、`format-final.log`。已有业务验证继续适用。
- 最终包 `adb install -r` 成功并重新启动，确认原歌曲、第二版正文、1 条补充、私密/AI 排除与筛选均保留。最终截图 `screens/final-music.png`、`screens/final-song-records.png` 已人工查看，白底蓝色记录嵌入播放器且无溢出。
- App 与导入音乐包源码/依赖锁/Android 入口的 SHA256 及最终 APK 身份在 `candidate-manifest.json`。未发现源文件晚于最终 APK 的修改；仓库无提交，因此不虚构 commit SHA。

本次模拟器仅供隔离验证，结束后关闭其进程，保留 AVD 与测试数据供恢复。测试歌曲仅存在于该模拟器及本目录，不打包为默认曲库。未执行 commit、push、远端写入或发布。

## 未验证与本轮未实现

没有连接小米 15；模拟器关闭宿主声音，因此不声称听音、音质、目标机后台/锁屏、电话打断、音频焦点或目标设备电源策略通过。未验证跨安装恢复、旧数据迁移、云同步、远端 RLS、录音/ASR/模型、照片/视频、Agent 或实际未来交付。

没有正式签名、商店发布或远端部署。应用尚无产品级数据导出；卸载会丢失此独立安装中的本地数据，测试过程不卸载旧 App。
