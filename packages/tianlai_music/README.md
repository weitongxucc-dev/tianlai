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

## 录音时暂停音乐（第二轮，2026-11-11）

共享契约以根 `docs/development.md`「第二轮执行合同」为准。新增公开接口如下，原有入口不变：

```dart
Future<MusicRecordingPause> pauseMusicForRecording();

abstract interface class MusicRecordingPause {
  SongReference? get song;
  Future<void> release({bool resumeIfUnchanged = true});
}
```

宿主取得麦克风授权并确认新建／追加目标后，先 `await pauseMusicForRecording()`，成功后才能启动录音。返回对象的 `song` 为调用当时的不可变歌曲快照，可为空；新录音草稿绑定这份快照，追加保留父卡片关联。暂停、焦点释放失败或超时会抛出错误，不能继续启动录音。进程内同一时间只接受一个请求，尚在等待暂停的请求也算占用。

```dart
final musicPause = await pauseMusicForRecording();
final capturedSong = musicPause.song;
try {
  await recorder.start();
} catch (_) {
  await musicPause.release();
  rethrow;
}
```

上例的 `recorder` 由宿主实现，`capturedSong` 交给宿主草稿保存。正常结束先等待录音器真正停止，再 `await musicPause.release()`；开始失败可直接释放。系统打断、离开录音流程或主动取消自动恢复时，结束录音输入后调用 `await musicPause.release(resumeIfUnchanged: false)`。若停止失败、仍可能在采集，宿主必须先处理输入生命周期，不能提前解除音乐抑制。录音暂停／继续阶段始终持有同一个对象；宿主不自行调用音乐播放，也不要把该对象写入草稿或跨进程恢复。

只有开始前确实播放、同一处理器仍存活、歌曲／队列／用户控制版本未变、未受新系统中断且重新获得系统焦点，默认释放才尝试恢复。暂停状态、切歌后切回、seek、队列追加／重载、循环模式变化、停止、耳机拔出以及通知／耳机／页面控制都会取消旧恢复意图。所有播放入口在录音持有期间统一抑制，并通过现有播放器消息与媒体状态显示“录音期间的播放请求已抑制”；这些请求不会延迟到录音结束后执行。释放重复调用共用首次结果，首次参数生效；旧对象不能影响下一次录音或新处理器。对象只在内存中，音乐队列重启仍不自动发声。

播放命令串行执行，但录音占用与控制版本在调用时同步更新；校验文件、请求焦点等异步步骤之后再次核对。`just_audio` 的自动激活与自动中断恢复已关闭，由音乐处理器统一监听 `audio_session` 的中断与耳机拔出事件；普通瞬时中断可在用户没有改动后恢复，永久失焦只允许新的手动播放重新申请焦点。录音获取先确认原生 pause 调用完成，再释放音乐焦点；若上次 pause 结果不确定，下次操作先 stop／释放旧播放器，不能把 Dart 侧的暂停标志当原生成功。暂停与焦点请求各设 5 秒超时并显式报告。录音器停止后恢复前重新配置 music 会话，系统拒绝则保持暂停并显示原因，不反复重试。

Android 焦点放弃后，录音器自身的系统中断应由宿主监听并以 `resumeIfUnchanged: false` 结束本次协调；不能假设音乐焦点回调能覆盖录音器的全部中断。宿主负责录音插件的焦点策略与结束顺序。本包不新增录音 UI、录音原件存储或 Android 权限。

本轮证据单独保存在 `output/development/music/ROUND-02-VALIDATION.md`，首轮 `VALIDATION.md`、日志与截图保留。新增测试运行真实 just_audio Dart 实现和受控 MethodChannel／焦点响应，不代表 Android 原生录音或小米 15 验收。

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

`audio_session` 的音乐焦点与中断恢复现由处理器统一协调，录音接入顺序见上节。原有 Android service/activity 配置不变。iOS/macOS/Web 未配置或验收。

## 实际入口与数据

- `lib/tianlai_music.dart`：导出 `initializeMusicPlayback`、`SongReference`、`MusicScreen`、`pauseMusicForRecording`、`MusicRecordingPause`。
- `lib/src/recording_pause.dart`：公开录音暂停对象契约。
- `lib/src/music_audio_focus.dart`：真实 `audio_session` 焦点适配与受控测试边界。
- `lib/src/music_library.dart`：副本、SHA-256 身份、校验、原子索引与歌词落盘。
- `lib/src/playback.dart`：真实 `just_audio`／`audio_service` 适配、系统媒体控制与探测解码器。
- `lib/src/music_session.dart`：会话、批量导入结果、队列恢复与生命周期持久化。
- `lib/src/music_screen.dart`、`player_screen.dart`、`music_widgets.dart`：真实空曲库、本地选择、播放器与三视图。
- `lib/src/lyrics.dart`：LRC 时间／偏移／同时间多行与二分定位。

存储结构：

```text
<storageDirectory>/tianlai_music/
  library.json             # schema v2；歌曲标签、歌曲关联 LRC、歌单、队列、选中位置、模式、播放位置
  audio/<sha256>.<ext>     # 应用持久副本
  covers/<sha256>.<ext>    # 标签内嵌的封面副本；不写回原文件
```

导入先计算原件哈希，复制到本包临时文件，flush 后对比字节数与 SHA-256，经解码器读取有效时长才登记。WAV 另外检查 RIFF 与音频块边界以拒绝截断。相同字节的不同文件名仍为同一歌曲；同名不同内容保留两个版本。缺失／损坏副本可通过重导入相同内容修复，沿用身份、歌词和关联。文件选择取消不产生歌曲；失败逐项显示，成功项保留。复制或索引写入失败不会修改选择的原件。异常退出可能留下未登记的本包副本，不自动清理未知文件；之后相同内容导入可复用身份。

导入时读取副本中的常见标签：MP3 的 ID3v2.3/2.4（标题、艺人、专辑、轨号／碟号、首张封面）、FLAC 的 Vorbis Comments／METADATA_BLOCK_PICTURE、Ogg Vorbis／Opus 的基础 Vorbis Comments，以及 M4A／ALAC 的常见 `ilst` 原子。标签缺失或无法读取时，标题回退文件名、艺人保留空字符串（界面跳过这一行，不编造艺人名，用户可在 App 内补充）；不会根据文件名猜原唱、现场或翻唱版本。
ID3 文本帧的编码处理（2026-11-16 修订）：encoding 0（ID3v2.3 规定 ISO-8859-1）只接受纯 ASCII；实际文件里常见把 GBK 写进 encoding 0，Dart 没有内置 GBK 解码器，本包不为此引入依赖，因此含 ≥ 0x80 字节时视为「编码不可识别」，该字段按缺失处理并回退（标题→文件名、艺人→空），不会展示乱码。encoding 1/2（UTF-16 带/不带 BOM）按 2 字节对齐扫描 `00 00` 终止符：逐字节找 `0x00` 会把低字节为 0 的汉字（如 U+4E00「一」、U+5F00「开」）截断成半个字符。encoding 3（UTF-8）容忍非法序列并去掉 BOM。
封面限制为 4 MB，写入本包 `covers/`，不修改原件；WAV、裸 AAC 没有本版可读取的统一标签路径。`SongReference` 仍只携带 id/title/artist，宿主记录接口无需改变。

导入前会做有限容器检查（WAV chunk、FLAC 元数据边界与 STREAMINFO、MP3 ID3／音频帧、M4A `ftyp`、AAC ADTS、Ogg 页面和 Opus/Vorbis 头），随后仍必须通过平台实际时长探测。容器检查和 SHA-256 只证明副本与基本结构，不能证明 MP3／AAC／FLAC／Ogg 每个音频帧都可解码；最终格式兼容仍以目标 Android 解码器为准。

歌词按歌曲内容哈希 ID 关联并与曲库索引原子保存；现有 LRC 选择入口仍支持 BOM、CRLF、多时间戳、同时间多行和 offset。无效或非 UTF-8 LRC 不覆盖已有歌词。曲库 v1 打开时自动迁移为“全部歌曲”歌单；v2 持久化命名歌单、歌单歌曲 ID、活动歌单和当前播放队列。导入新歌自动加入“全部歌曲”，活动自定义歌单的队列不会被导入改写；当前队列、位置、循环模式与歌曲身份继续单独保存。歌单创建、重命名、删除、加歌、移出和排序在包内实现，并接入「我的音乐」歌单区块与独立歌单详情页；删除歌单只删关系，不删歌曲副本，打开曲库或歌单时清理已丢失或字节数不符的条目。

本版索引读取与写入均限制为 16 MB；单个 LRC 限制为 2 MB。超限显示错误并保留已有索引，不生成下次无法打开的曲库。大曲库容量与性能尚未验收。

播放器支持播放／暂停、拖动进度、上一首／下一首、队列选曲，顺序与列表循环。已有播放期间，新增文件通过插件队列追加，导入探测器不会申请音频焦点；导入期间仍可暂停／播放。队列保存在本地，恢复不自动发声。进度在手动操作、状态变化和 App 生命周期变化时保存，活动期间每 5 秒检查一次；进程被直接杀死最多丢最近一个检查周期的进度，操作系统中止时也不能保证最后一次 flush。

圆盘、歌词与记录的 PageView 顺序是“记录｜播放｜歌词”；圆盘左滑歌词、右滑记录，边界不循环，同时提供按钮。进度条在横滑区域之外。歌词支持 UTF-8（含 BOM）LRC、多时间戳、同时间多行、毫秒／百分秒、全局 offset、高亮跟随与点行定位；纯文本 TXT 歌词支持导入和展示，但不参与时间轴高亮；内嵌歌词支持 ID3 USLT、Vorbis Comments 与 M4A 常见歌词原子；同步歌词可在播放器中按 500ms 调整偏移，范围为 ±30 秒并持久化。逐字格式仍未实现。

## 验证与边界

验证结果与证据统一见 `output/development/music/VALIDATION.md`。所有音频由 `test/support/synthetic_audio.dart` 在测试临时目录生成，测试后清理，不打包为正式歌曲。Widget 截图中的合成曲仅为测试 UI 证据。

2026-11-11 实际执行：`flutter analyze` 无问题；`flutter test --reporter expanded` 配合证据目录参数，29 项通过；`dart format --output=none --set-exit-if-changed lib test` 16 个 Dart 文件无需修改。测试包含真正的文件复制与索引重开、受控选择器、播放端口替身以及真实 just_audio 的未发声状态适配测试，不能算 Android 原生解码与后台播放验收。具体命令、首次失败及修复、截图见上述验证记录。

本轮没有小米 15 连接与实机验收：实际系统选择器、目标机多编码解码与发声、2 小时后台、锁屏／通知／蓝牙、来电与耳机拔出、音频焦点、耗电和正式离线重启仍待验证。APK 集成与构建由工程线程负责，本包测试不能代替同一 APK 的结果。

2026-11-13 本地曲库增强验证见 `output/development/music/ROUND-03-VALIDATION.md`：本包完整测试 **73 项通过**，包括 ID3／FLAC 合成标签、封面副本、有限容器检查、v1 歌曲索引迁移、命名歌单和活动队列重开。测试只使用测试现场生成的合成 WAV／MP3／FLAC 与 LRC；音乐获取调研中没有已确认可下载的目标歌曲普通文件，因此没有把赵雷、李志、许巍或其他用户资料作为测试输入，也没有声称免费曲库或真实来源格式已验证。实机解码、各编码逐帧完整性、网络来源文件、歌词匹配服务仍待真实样本。

2026-11-16 本地歌单验证：在 `packages/tianlai_music` 执行 `flutter analyze` 无问题，`flutter test` **120 项通过**。新增测试覆盖歌单创建／重命名／删除与重名拒绝、加歌／移出／排序、删除歌单不删歌曲与副本、v2 索引失效引用自愈、歌单内容按顺序进入播放队列，以及首页歌单区块、歌曲菜单加歌、详情页播放／移出／拖动排序／重命名／删除确认和 2 倍字体空状态。测试仍使用现场合成的 WAV 与 `FakePlayback`；真实 Android 设备上的拖动手感、系统返回、删除确认交互和实机音频播放未验收，也未构建 APK。

第一条闭环之外尚未完成：目录／ZIP 导入、标签编辑与写回、收藏规则、随机／单曲循环／睡眠定时、ReplayGain／均衡器、无缝播放的真实样本、原唱／版本核验、线上来源与完整下载、云同步和备份恢复。本轮补充本地歌单的创建、重命名、删除、加歌、移出、排序与歌单队列播放，没有声称完成目标歌手曲库或免费获取闭环。

## 状态自查与性能基线（2026-11-16）

状态自查是可重复的 widget 测试：

```bash
flutter test test/music_accessibility_test.dart --reporter expanded
```

覆盖：空库首页在 1.0／1.3／2.0 倍字体下无溢出且「导入本地音乐」可点；加载中与打开失败各有可见反馈；有歌首页在 2 倍字体下滚动后操作菜单可点；播放器在 1.0／1.3／2.0 倍字体下歌名、进度条与「为这首歌记一笔」可达；无当前歌曲时给出「请先导入音乐」；导入结果面板在 2 倍字体下可读；宿主暗色角色组合（正文、辅助文字、红色动作、错误色）对比度达标；减少动效时播放器转场为 0 ms、背景不构建模糊层且内容直接可见。测试使用与 DESIGN.md 暗色 tokens 对齐的 `ColorScheme` 副本（本包不依赖 app_theme），颜色值变化时需同步。

大库性能基线：

```bash
flutter test test/music_large_library_perf_test.dart --reporter expanded
```

方法：`library.json` 直接写入 500 条索引（不复制 500 个音频），390×844 视口；导入测量使用 20 个约 1 MB 合成 WAV（8000 Hz/16 bit、65 秒）。2026-11-16 本机实测（Windows、Flutter debug widget test）：500 首首页首帧 1250 ms、连续 10 次 300 dp 拖动合计 810 ms；导入 20 个文件合计 2287 ms（约 114 ms/个，每个 1,040,044 字节）。这是 widget 测试环境数值，不是真机帧率或真实解码耗时，只用于同一台机器前后对比；测试不做阈值断言。必须单独运行该文件；与其它测试并行时本机实测会升到约 2200 ms／3700 ms，不能与上面的数值混用。

真机仍未验证：系统文件选择器与权限、目标机解码与发声、字体放大下的实际观感、低端机模糊背景开销、500 首真实曲库的滚动帧率。
