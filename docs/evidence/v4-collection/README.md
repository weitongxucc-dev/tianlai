# V4.0 第四批 · 小桐相册、音乐播放和个人中心

2026-12-13，基线 `4bcb334`。Windows、Flutter 3.41.6、Dart 3.11.4，加载本机 MiSans VF。以下截图来自实际 Flutter 组件。使用隔离 SQLite、合成手札和模拟播放设备。项目内的山水画用作导入相册的测试图片，不会填入用户的相册。未读取家庭照片或真实云端账号。设计约定见 [DESIGN.md](../../../DESIGN.md)。

| 年龄带与其他年份 | 黑胶与进度刻度 | 我的 |
| --- | --- | --- |
| ![成长相册](growth-1.0.png) | ![黑胶播放](disc-1.0.png) | ![个人中心](personal-1.0.png) |

| 打开相邻书签 | 双倍字号打开相邻书签 | 带主导航的个人中心 |
| --- | --- | --- |
| ![书签预览](bookmarks-1.0.png) | ![双倍字号预览](bookmarks-2.0.png) | ![主栏中的我的](settings-1.0.png) |

## 操作验证

- **小桐相册**。从「我的」进入相册。点下一组从 6 岁到 5 岁，打开照片后用系统返回，仍显示原组。横滑到 4 岁，再进入待整理，点缩略图回到 6 岁。另测改拍摄日期后重新归组、无生日按拍摄年显示、重复与缺日期导入、成长故事和照片图注。相册使用拍摄日，缺失时不回退到导入日。
- **音乐播放**。用两首合成音频和模拟时长走查。第一首报告总长 03:44，初始位置 01:22。写入四个时间点，01:31 与 01:35 合并成一个双书签。打开预览位置不变，点「回到这里」才跳到 01:31。等到播放进度保存，再打开预览并切歌，旧跳转禁用，关闭后无旧书签，新歌进度为零。测量的是界面和状态变化，未测真机解码延迟。无独立封面的音乐才显示山水盘芯。
- **个人中心**。四张照片、一篇独立手札和一条照片留言显示为 4 张、1 篇，计数不重复。通过已有主导航走查逐一打开账号、相册、全部手札、模型、声音、手机资料、健康、连接器和备份，二、三级页面可返回原入口。账号行读取本地会话、待同步数和最近结果，不发起云端同步。现有接口没有提供整库加密状态，页面不标记「已加密」。
- **层级与操作**。页面标题 26sp，分区 20sp，列表 17sp，阅读正文 15sp，时间与数量 12sp。播放器歌名和当前歌词 22sp，其他歌词 15sp。音乐页面保留左上收起、右上歌曲记录、底部可点选的三视图。应用内减少动态效果开关与系统设置取并集。

## 窄屏与双倍字号

| 成长相册 | 播放器 | 个人中心 |
| --- | --- | --- |
| ![大字相册](growth-2.0.png) | ![大字播放](disc-2.0.png) | ![大字个人中心](personal-2.0.png) |

常规视口宽 390dp，窄屏宽 340dp。放大时相册收起装饰人物并将添加照片移入独立底栏，个人中心收藏入口纵排。播放器预览允许滚动查看后续随感。不同截图独立运行，数量随测试数据集变化。

## 测试结果与复现

应用 11 个文件共 109 项、音乐模块 7 个文件共 58 项通过。12 个改动的 Dart 文件通过静态分析和格式检查。修正个人中心返回时刷新异常，双倍字号下的相册新增按钮移到独立底栏，重新走查三页。

独立 Android 测试包 `app.yanzhen.tianlai.uitest`，版本 `0.2.25+37`，SHA-256 为 `dc15da634c255d1b95863da3391d8e2b4c89d780b88399d4cb3222a181670643`。已逐字节核对包内的 MiSans 字体与许可、小桐插画、相册和声音手札图标、六幅场景插画。

按应用开发说明准备本机字体与依赖，从仓库根目录运行以下 PowerShell 命令。

```powershell
Push-Location apps/tianlai
$env:TL027_CAPTURES = Join-Path $PWD '.dart_tool/v4collection'
flutter test --no-pub --no-version-check -r expanded -j 2 test/agent_high_level_ui_test.dart test/album_screen_test.dart test/my_screen_test.dart test/editorial_viewport_test.dart test/app_theme_test.dart test/album_store_test.dart test/record_repository_test.dart test/album_pending_workflow_test.dart test/album_importer_test.dart test/sync_account_screen_test.dart test/records_calendar_test.dart
flutter build apk --debug --flavor uitest --no-version-check --no-pub
Pop-Location
Push-Location packages/tianlai_music
flutter test --no-pub --no-version-check -r expanded -j 2 test/music_accessibility_test.dart test/music_screen_test.dart test/player_progress_test.dart test/lyrics_test.dart test/music_session_test.dart test/music_playlist_ui_test.dart test/playback_adapter_test.dart
Pop-Location
```

只重建应用截图可在设置上述环境变量后从应用目录运行 `flutter test --no-pub test/agent_high_level_ui_test.dart`。未在手机安装。真实媒体库授权、硬件音频、后台播放、系统手势与读屏仍待真机核对。
