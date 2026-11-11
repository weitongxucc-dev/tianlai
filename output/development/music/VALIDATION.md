# 音乐执行线交付证据

日期：2026-11-11（Asia/Singapore）。本线程只写入 `packages/tianlai_music/` 与 `output/development/music/`，没有修改 App、根文档、原型、PRD 或 `.gitignore`，没有创建其他线程，没有自行 commit/push、付费或下载商业歌曲。

## 绑定与完成范围

按 project-authority-harness 的执行线边界开展工作。任务依据是本线程委派与当前 `docs/development.md` 的音乐包约定，产品规则在 `PRD.md` §5、§7、§16，视觉依据为 `designs/tianlai-v2/FLOW.md`、音乐和播放器截图。交付前重新核对了共享入口约定，语义仍兼容。根规则和共享数据结构由主控／工程线维护，本包没有建立另一份产品权威。

公开 `lib/tianlai_music.dart` 导出：`Future<void> initializeMusicPlayback()`、不可变 `SongReference(id/title/artist)`、约定参数完全一致的 `MusicScreen`。无共享接口调整建议。`recordsBuilder` 的“本歌／全部”数据查询由宿主实现；本包提供当前歌曲引用与切换时重建记录子树，测试中的“全部记录”是宿主替身入口，不是实际记录库的验收结果。

已实现代码：系统单／多文件选择、应用持久副本、SHA-256 去重与修复、可见逐项失败／取消、播放控制与队列选曲、顺序／列表循环、LRC 导入与同步、三视图左右滑与按钮、捕获歌曲的新建记录入口、库和队列持久化、独立于页面生命周期的会话、原生后台插件适配与平台接入说明。真实 Android 运行与同一 APK 集成结果由工程线补充。

## 环境、命令与结果

环境为本地 macOS 主机、Flutter 3.41.6 stable（framework `db50e20168`）、Dart 3.11.4。Widget 画布 390×844 logical pixels，截图 2× 为 780×1688。字体仅在截图运行时读取主机已有 STHeiti 与 Flutter MaterialIcons，没有把系统字体或商业音乐打包进包。

在 `packages/tianlai_music/` 执行：

```sh
flutter pub get
flutter analyze
flutter test --reporter expanded --dart-define='MUSIC_EVIDENCE_DIR=/Volumes/Dujiangyan-VM/雁阵音乐播放器/output/development/music'
dart format --output=none --set-exit-if-changed lib test
```

- `pubspec.yaml` 直接依赖精确版本：just_audio 0.10.6、audio_service 0.18.19、audio_session 0.2.4、file_picker 10.3.10、crypto 3.0.7、path 1.9.1；解析产物为包内 `pubspec.lock`。没有修改 App pubspec。
- `analyze.log`：`No issues found!`，退出码 0。
- `tests.log`：29 项通过，退出码 0。
- `format-check.log`：`Formatted 16 files (0 changed)`，退出码 0。
- `source-sha256.txt`：交付包源码、配置、锁与说明的校验清单，供主控确认读取版本。

## 证据分级

| 层级 | 实际输入与执行 | 结果与局限 |
| --- | --- | --- |
| 文件／持久化，10 项 | 测试在临时目录生成 PCM WAV，中文路径导入；比较全部字节和 SHA-256；删除选择的原件后重开；并发重复与同名不同内容；截断、空文件、探测拒绝、坏索引／越界路径、落盘失败；副本缺失／损坏重导入；队列／位置／模式／LRC 重开 | 真实磁盘与真实哈希通过；测试探测解码器是替身，不能证明 Android 编码支持 |
| 歌词，3 项 | BOM／CRLF、百分秒／毫秒、多时间戳、同时间多行、正负 offset、无效时间、播放边界定位 | 确认时间解析与定位；没有逐字、内嵌或 TXT 验收 |
| 会话，5 项 | 重开恢复且暂停、批量逐项失败、导入期间可暂停、原生队列追加失败后的已保存内容重载、缺失副本失败 | 真实文件持久化＋播放端口替身；没有真正发声或系统中断 |
| 真实插件 Dart 适配，3 项 | 使用实际 MusicAudioHandler／just_audio 未发声的 idle 实现，验证恢复第 2 首与 1250 ms、首曲加入空队列、缺失校验在解码之前失败 | 能检出真实插件状态初始化问题；audio_session 方法通道受控，未调用原生解码／AudioService.init |
| Widget 交互，8 项 | 空曲库、选择取消、权限拒绝、受控选择结果到真实持久复制（混合一个无路径项）、左右滑与按钮、歌词高亮与点行定位、记录回调捕获后切歌、销毁／重建页面 | 真实 Flutter Widget 与部分真实磁盘；选择器和播放是替身；记录保存与“全部”数据查询由宿主负责 |

29 项没有跳过项，没有删断言或弱化失败。所有音频为测试现场生成的合成音，临时目录在测试后清理；正式曲库默认为空。

## 实际检出的失败与修复

1. 初次依赖解析发现 `file_picker 10.3.11` 并不存在，按公开版本表与本机实际解析改为 10.3.10，并写入锁文件。未用宽松版本绕过。
2. 初轮文件测试对“索引写入失败”的异常类型预期不符：真实结果已转换为可读 `MusicFailure`，修正断言类型，仍严格保留“曲库不登记、原件不被删”检查。首次日志为 `tests-first.log`。
3. 真正的 just_audio 适配回归发现 `setAudioSources(preload:false)` 会让恢复的当前索引落到 0；第 2 首恢复断言实测失败，日志为 `adapter-first.log`。修复后显式同步惰性加载的 seek 与索引，`adapter-corrected.log` 三项通过，且纳入最终 29 项。
4. 对原生追加队列失败增加实际已保存歌曲的重载路径，避免保存成功后内存播放队列少项。混合系统选择结果逐项处理，无法取得路径的条目不会阻止同批有效本地文件保存。

## 截图

- `library-empty-widget.png`：默认真实空曲库，没有原型歌曲。
- `library-imported-widget.png`：测试合成曲、当前暂停控制与本地副本标记；是 Widget 的可见滚动位置。
- `player-widget.png`：三视图标签、中性无封面唱片、真实控制与文字记录入口。
- `lyrics-widget.png`：测试 LRC 同时间多行、高亮位置。

截图经过视觉检查：图标字体正常，无 Flutter overflow／异常。它们是本机 Widget 渲染，不是小米 15 截图，也不证明音频已经发声。

## 工程接入与未验证项

工程线程按包 README 添加 path dependency，在初始化 Flutter binding 后 await 初始化播放，再创建 MusicScreen；提供稳定持久目录、创建记录回调与能切全部的歌曲记录视图。Android 需要 AudioServiceActivity、mediaPlayback service、MediaButtonReceiver 及 WAKE_LOCK／FOREGROUND_SERVICE／FOREGROUND_SERVICE_MEDIA_PLAYBACK 权限。README 已给出配置片段与 Android 12+ 背景恢复限制；本线程未越权修改共享工程。

以下不得标为通过：

- 同一 APK 的成功构建、安装与冷启动、实际系统文件选择／权限撤回、目标机逐编码解码与完整歌曲发声。
- A-M02 的实际多编码和中断验收、A-M03 的宿主真实记录过滤／返回闭环、A-M04 的真正进程重启与队列／歌单编辑、A-M05 除本地逐行 LRC 之外的格式。
- A-M08 的连续 2 小时、锁屏、通知、蓝牙、耳机拔出、来电、音频焦点、后台恢复、电池策略、无缝和均衡；首声 p95、规模容量与耗电指标。
- A-J01 的宿主记录实际保存／追加／重开、A-R01 的录音开始暂停与条件恢复，本包只完成歌曲快照接口。
- 在线完整曲目来源／原唱版本、网盘／NAS、ZIP／目录、标签封面、收藏歌单、队列增删排序、随机／单曲循环／睡眠、云同步、备份与另一安装恢复。
- MP3／FLAC 等的逐帧完整性。本版校验副本一致并探测可解码／时长，不能把这当作每个编码的全程解码检查。

本版额外边界：索引 16 MB，单份 LRC 2 MB；存储目录必须稳定，尚无账户切换／显式切换播放会话 API；异常退出可能遗留未登记的本包副本，不自动删除未知资料。`output/` 当前被主控维护的 `.gitignore` 排除；本线程保留了本地证据，没有修改忽略规则或强行提交证据。
