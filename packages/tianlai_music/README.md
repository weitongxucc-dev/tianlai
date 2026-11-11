# 天籁本地音乐内部包

Flutter Android 第一条本地音乐闭环。产品依据为根 `PRD.md` §5、§7、§16，接口依据为 `docs/development.md`「音乐包第一版接入约定」。本包不修改根需求、App 工程或平台配置。在线曲库、网盘与 NAS 仍在完整产品目标中，本轮未实现。

## 接入

App 的 `pubspec.yaml`（由工程线程维护）添加：

```yaml
dependencies:
  tianlai_music:
    path: ../../packages/tianlai_music
```

App 必须先 `WidgetsFlutterBinding.ensureInitialized()`，再 `await initializeMusicPlayback()`，最后 `runApp`。初始化失败应显示可诊断失败，不能当作初始化成功。

App 的 `flutter.uses-material-design` 保持 `true`，以包含 Material 控制图标。

```dart
import 'dart:io';
import 'package:tianlai_music/tianlai_music.dart';

await initializeMusicPlayback();

MusicScreen(
  storageDirectory: persistentApplicationDirectory,
  onCreateRecord: (SongReference capturedSong) {
    // 将这份不可变引用交给新建记录，保存 id/title/artist 快照。
  },
  recordsBuilder: (context, SongReference song) {
    return YourSongRecordsView(songId: song.id);
  },
);
```

`storageDirectory` 使用应用文档或应用支持目录，不能使用临时目录。包只在其 `tianlai_music/` 子目录写入。回调中的 `SongReference` 在点击时捕获；进入编辑后切歌不会改变已传出的引用。`recordsBuilder` 属于宿主记录库，必须展示当前歌曲记录，并提供“全部记录”切换。本包不会读取或存储私人正文，也不实现第二份记录库。公开入口与参数保持原约定，无共享接口变更。

播放器由进程内唯一会话持有，普通音乐页面卸载与返回不会释放音频；宿主仍应使用 `IndexedStack` 或等效页面保留机制。当前不支持在同一进程把音乐会话重新绑定到另一存储目录／账户。需要账户切换时先协调显式会话关闭契约，禁止直接复用到另一账户。

## Android 平台配置（工程线程负责）

已核对本机依赖源码与官方 README：

- `audio_service 0.18.19`，MIT：`https://pub.dev/packages/audio_service/versions/0.18.19`。
- `just_audio 0.10.6`，MIT：`https://pub.dev/packages/just_audio/versions/0.10.6`。
- `audio_session 0.2.4`，MIT：`https://pub.dev/packages/audio_session/versions/0.2.4`。
- `file_picker 10.3.10`，MIT：`https://pub.dev/packages/file_picker/versions/10.3.10`。使用已发布固定版本与 `pickFiles` API，本包不依赖最新主版本行为。
- `crypto 3.0.7`、`path 1.9.1`，BSD-3-Clause。

直接依赖精确锁定；完整传递解析记录在 `pubspec.lock`。本机 Flutter 3.41.6 / Dart 3.11.4。选取文件依赖的 Android 最低 SDK 为 21；宿主 SDK 同时遵守 Flutter 与其他依赖要求。

在 App AndroidManifest 中配置：

```xml
<uses-permission android:name="android.permission.WAKE_LOCK" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />
```

在既有 `application` 内加入：

```xml
<service android:name="com.ryanheise.audioservice.AudioService"
    android:foregroundServiceType="mediaPlayback"
    android:exported="true">
  <intent-filter>
    <action android:name="android.media.browse.MediaBrowserService" />
  </intent-filter>
</service>
<receiver android:name="com.ryanheise.audioservice.MediaButtonReceiver"
    android:exported="true">
  <intent-filter>
    <action android:name="android.intent.action.MEDIA_BUTTON" />
  </intent-filter>
</receiver>
```

自定义 Kotlin `MainActivity` 需继承 `com.ryanheise.audioservice.AudioServiceActivity`，并保留 manifest `.MainActivity`；或将既有 activity 的 `android:name` 改为插件 Activity。不要声明两个 launcher Activity。

音乐使用系统文件选择器，只复制本人明确选择的文件，不做全盘扫描；本轮无需为了导入增加管理全部文件权限。通知采用插件默认图标，不需要自定义 drawable。`androidStopForegroundOnPause: true` 遵循插件默认行为；Android 12+ 背景恢复前台服务、HyperOS 电池策略需真机验证，尚未承诺后台恢复必定成功。不要为了掩盖系统限制悄悄申请忽略电池优化。媒体通知与 Android 通知策略由宿主在实际 target SDK 下核验。

`audio_session` 配置为 music，由 `just_audio` 默认中断处理承担音频焦点与耳机拔出。录音模块未来接入时应统一协调音频会话，记录开始前的实际播放状态、暂停并在合适条件下恢复；本轮仅提供文字新建入口，不宣称录音协调已完成。iOS/macOS/Web 未配置或验收。

## 实际入口与数据

- `lib/tianlai_music.dart`：仅导出 `initializeMusicPlayback`、`SongReference`、`MusicScreen`。
- `lib/src/music_library.dart`：副本、SHA-256 身份、校验、原子索引与歌词落盘。
- `lib/src/playback.dart`：真实 `just_audio`／`audio_service` 适配、系统媒体控制与探测解码器。
- `lib/src/music_session.dart`：会话、批量导入结果、队列恢复与生命周期持久化。
- `lib/src/music_screen.dart`、`player_screen.dart`、`music_widgets.dart`：真实空曲库、本地选择、播放器与三视图。
- `lib/src/lyrics.dart`：LRC 时间／偏移／同时间多行与二分定位。

存储结构：

```text
<storageDirectory>/tianlai_music/
  library.json             # schema v1；歌曲、LRC 文本、队列、选中位置、模式、播放位置
  audio/<sha256>.<ext>     # 应用持久副本
```

导入先计算原件哈希，复制到本包临时文件，flush 后对比字节数与 SHA-256，经解码器读取有效时长才登记。WAV 另外检查 RIFF 与音频块边界以拒绝截断。相同字节的不同文件名仍为同一歌曲；同名不同内容保留两个版本。缺失／损坏副本可通过重导入相同内容修复，沿用身份、歌词和关联。文件选择取消不产生歌曲；失败逐项显示，成功项保留。复制或索引写入失败不会修改选择的原件。异常退出可能留下未登记的本包副本，不自动清理未知文件；之后相同内容导入可复用身份。

完整性校验证明复制内容相同，解码探测只证明平台可打开并取得时长；MP3/FLAC 等格式没有逐帧完整解码验收，不能据此声称每首歌曲无任何末尾损坏。扩展名仅用于选择候选，格式／编码最终由真实平台解码器判定。元数据首版以文件名作为标题、艺人标为“未知艺人”，没有猜原唱或版本，暂未提取标签与封面。没有默认歌曲、网络下载或私人资料复制。

本版索引读取与写入均限制为 16 MB；单个 LRC 限制为 2 MB。超限显示错误并保留已有索引，不生成下次无法打开的曲库。大曲库容量与性能尚未验收。

播放器支持播放／暂停、拖动进度、上一首／下一首、队列选曲，顺序与列表循环。已有播放期间，新增文件通过插件队列追加，导入探测器不会申请音频焦点；导入期间仍可暂停／播放。队列保存在本地，恢复不自动发声。进度在手动操作、状态变化和 App 生命周期变化时保存，活动期间每 5 秒检查一次；进程被直接杀死最多丢最近一个检查周期的进度，操作系统中止时也不能保证最后一次 flush。

圆盘、歌词与记录的 PageView 顺序是“记录｜播放｜歌词”；圆盘左滑歌词、右滑记录，边界不循环，同时提供按钮。进度条在横滑区域之外。歌词支持 UTF-8（含 BOM）LRC、多时间戳、同时间多行、毫秒／百分秒、全局 offset、高亮跟随与点行定位；导入失败保留原歌词。普通 TXT、内嵌歌词、逐字格式、手动偏移 UI 尚未实现。

## 验证与边界

验证结果与证据统一见 `output/development/music/VALIDATION.md`。所有音频由 `test/support/synthetic_audio.dart` 在测试临时目录生成，测试后清理，不打包为正式歌曲。Widget 截图中的合成曲仅为测试 UI 证据。

2026-11-11 实际执行：`flutter analyze` 无问题；`flutter test --reporter expanded` 配合证据目录参数，29 项通过；`dart format --output=none --set-exit-if-changed lib test` 16 个 Dart 文件无需修改。测试包含真正的文件复制与索引重开、受控选择器、播放端口替身以及真实 just_audio 的未发声状态适配测试，不能算 Android 原生解码与后台播放验收。具体命令、首次失败及修复、截图见上述验证记录。

本轮没有小米 15 连接与实机验收：实际系统选择器、目标机多编码解码与发声、2 小时后台、锁屏／通知／蓝牙、来电与耳机拔出、音频焦点、耗电和正式离线重启仍待验证。APK 集成与构建由工程线程负责，本包测试不能代替同一 APK 的结果。

第一条闭环之外尚未完成：目录／ZIP 导入、标签编辑、收藏／歌单、队列增删排序、随机／单曲循环／睡眠定时、ReplayGain／均衡器、无缝播放的真实样本、原唱／版本核验、线上来源与完整下载、云同步和备份恢复。本轮并未改变这些产品目标。
