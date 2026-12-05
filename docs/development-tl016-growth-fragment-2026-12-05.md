# TL-016 成长片段与 Blue Hour 陪伴页验收记录

更新时间：2026-12-05（Asia/Shanghai）

## 范围

本记录覆盖成长片段保存闭环、歌曲上下文快照、陪伴首页 Blue Hour 视觉迁移，以及小米 8 Debug APK 真机验收。测试只使用本机隔离数据和生成的测试音频，不上传用户资料。

## 已实现

- 陪伴页“写下今天”进入成长片段编辑器。
- 播放器“为这首歌记一笔”进入同一编辑器，并带入当前歌曲快照。
- 草稿保存正文、标题、发生时间、歌曲快照、AI 整理建议和确认状态。
- AI 整理建议未确认时不能保存，未配置 AI 时仍可保存原文。
- 确认后的成长片段保存摘要和关键词，并可按关键词、歌曲和正文找回。
- 记录详情展示成长摘要、关键词和歌曲快照。
- 陪伴页局部迁移到 Blue Hour 蓝雾渐变，底部陪伴导航和音乐入口同步为深靛语义色。
- Android 启动窗口由旧品牌红改为深靛蓝。

## 自动化验证

- `flutter test` 全量通过，共 315 项。
- `flutter test test/companion_screen_test.dart` 通过，共 8 项。
- `dart analyze lib/companion/companion_screen.dart lib/main.dart` 无问题。
- `flutter build apk --debug` 构建通过。
- `git diff --check` 通过。

## 小米 8 真机验证

设备：小米 8，serial `54fa7441`，物理分辨率 `1080×2248`。

执行路径：

1. 安装 `app-debug.apk`，安装结果为 `Success`。
2. 冷启动应用，确认启动窗口使用深靛蓝。
3. 进入音乐入口，确认空曲库状态。
4. 从本机 `Download` 目录选择隔离生成的 `tianlai-test-tone.wav`。
5. 确认曲库显示 `tianlai-test-tone`，时长 3 秒。
6. 点击歌曲进入深靛 Blue Hour 播放器。
7. 点击播放器右上角记录入口。
8. 在成长片段编辑器输入 `She sang the song` 并保存。
9. 记录详情显示正文 `She sang the song`、歌曲 `tianlai-test-tone` 和发生时间 `2026年12月5日 00:50`。

截图证据保存在本机临时目录 `C:\Users\T14\AppData\Local\Temp\tianlai-device\`，包括 `music-imported-final.png`、`player-test-tone-2.png`、`growth-from-player-typed.png`、`growth-from-player-saved-final.png` 和最新的 `companion-statusbar-recheck-2.png`。

## 未完成与限制

- 本次使用隔离生成的测试音频，未读取或上传用户原有音乐。
- 小米 8 当前未配置真实 AI 服务，因此真实模型标题、摘要和关键词生成尚未在设备上验收。未配置 AI 时的可见提示和原文保存路径已由自动化测试覆盖。
- 小米 8 启动计时基线显示，Activity 建立约 0.16 秒，Flutter 业务初始化约 2.69 秒，其中数据库打开约 1.03 秒，Agent 和录音恢复合计约 0.16 秒。安装 Debug APK 后的首次 dex 优化和 Flutter 引擎启动会额外拉长等待，不能把安装后首次等待写成业务恢复耗时。本轮没有改变恢复顺序或同步边界。
- 小米 8 陪伴页已通过 AppBar 和页面级系统栏样式覆盖，最新截图中的时间与状态图标已改为深色。播放器等其他路由的系统栏样式仍需分页面复核。
- 当前改动尚未提交、推送或合并到 `main`。
