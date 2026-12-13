# V4.0 第三批 · 记忆、原音和对话

2026-12-13，基线 `810a4cd`。Windows、Flutter 3.41.6、Dart 3.11.4、MiSans VF。图像直接截取自 Flutter 组件树，使用隔离 SQLite、合成记录、合成 PCM 音频及模拟模型回复。对话中的 fake-agent 是测试提供方标识。未使用真实账号或家庭资料。参见 [DESIGN.md](../../../DESIGN.md)。

| 记忆来源 | 原始录音 | 对话 |
| --- | --- | --- |
| ![展开一条记忆](origins-1.0.png) | ![原音定位](wave-1.0.png) | ![两轮问答](dialogue-1.0.png) |

| 开场建议 | 引用一段 | 陪伴首页的字号层级 |
| --- | --- | --- |
| ![空对话](opening.png) | ![摘一段](pick-quote-1.0.png) | ![首页](home-1.0.png) |

## 走查动作

- **字号**。在三套主题核对 26sp 页面标题、20sp 分区标题、17sp 列表标题、15sp 阅读正文、14sp 说明和 12sp 时间来源。细标题字重 200，正文 250。记录详情里，记录名、播放分区名、正文和授权信息同屏可比。
- **记忆**。同屏展示三条记忆。日期为原记录发生日，顺序沿用最近更新。点按一条打开摘要，从原文回到原记录，返回后仍保持选中。展开第二条时第一条收拢。停止使用或撤回来源授权后，隐藏对应摘录。校验纠正、忽略、恢复、确认和撤回。
- **原音**。保存两段各 12 秒、16kHz 单声道 PCM16 的合成 WAV。核对静音与非静音的峰值变化，在 40% 处点按定位，显示 00:09 / 00:24。波形为 96 个时间窗的局部采样，蓝色为已选进度，短刻度表示片段分界。无法采样时仅显示时间线。另用模拟设备测跨段定位、五秒跳转、停止未确认和音乐恢复。暂停预选不启动播放，收到错误片段回执时拒绝启动。
- **对话**。开场建议写入草稿。两轮问答后，输入一段未发送的文字，点第二条回复的「引用」，选取第二段。已有文字保留，消息总数不变。来源有效性在追加前重查。消息支持原有朗读、停止、重试、查看运行详情和返回来源。

## 340dp 窄屏与双倍字号

| 记忆展开 | 原音控件 | 对话回复 | 摘一段 |
| --- | --- | --- | --- |
| ![放大的记忆](origins-2.0.png) | ![放大的播放控件](wave-2.0.png) | ![放大的对话](dialogue-2.0.png) | ![放大的摘录](pick-quote-2.0.png) |

常规截图宽 390dp。窄屏和双倍字号下，记忆日期移到正文上方，回复操作可分行，日期分隔文字按可用宽度换行。各图在对应操作后截取，部分已滚动到交互位置。

## 验证与复现

15 个测试文件共 146 项通过。双倍字号的对话日期曾横向溢出，空会话动画曾让界面无法静止，现均已修正。最后调整分隔日期的居中位置后，单独重跑常规与双倍字号的对话引用用例，两项通过。11 个 Dart 文件静态分析无诊断，格式检查通过。

独立 Android 测试包 `app.yanzhen.tianlai.uitest`，版本 `0.2.25+37`，构建成功。SHA-256 为 `217644aac3bd9d0ccf168fbc296aa07242848e7fa72bc71585628228676db707`。包内 MiSans 字体、许可 PDF 与文本、六幅场景插画逐字节比对一致。

准备应用字体和依赖后，从 `apps/tianlai` 运行以下 PowerShell 命令。

```powershell
$env:TL027_CAPTURES = Join-Path $PWD '.dart_tool/v4echo'
flutter test --no-pub --no-version-check -r expanded -j 2 test/app_theme_test.dart test/agent_workbench_screen_test.dart test/agent_high_level_ui_test.dart test/companion_memory_screen_test.dart test/companion_memory_test.dart test/original_audio_player_test.dart test/original_audio_device_test.dart test/editorial_viewport_test.dart test/record_editor_test.dart test/recording_draft_review_test.dart test/companion_screen_test.dart test/life_screen_test.dart test/record_transcription_timeline_test.dart test/recording_store_test.dart test/agent_memory_governance_test.dart
flutter build apk --debug --flavor uitest --no-version-check --no-pub
```

仅复现截图可设置同一环境变量后运行 `flutter test --no-pub test/agent_high_level_ui_test.dart`。日期及时间取自测试时钟。

本轮只在电脑上验证。波形来自实际读取的合成 WAV，音频状态和原生通道交互用替身验证。未在手机安装或实际播放，仍需真机核对音频焦点、跨段时延、精确落点、软键盘、系统返回与读屏。无可靠逐句时间戳时不推断文本与声音的对应关系。记忆回源打开对应记录，尚未在原文内定位句子或展现偏好变更历史。
