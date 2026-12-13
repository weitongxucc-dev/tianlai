# V4.0 第二批 Flutter 改版走查

2026-12-13，基线 `75e767f`。Windows、Flutter 3.41.6、Dart 3.11.4，加载本机 MiSans VF。以下为应用组件测试的实际截图，使用合成内容、隔离 SQLite 和模拟设备能力。各场景独立运行，图中日期和时间取自测试环境。设计规则见 [DESIGN.md](../../../DESIGN.md)。

| 陪伴 · 日间展开待办 | 手札 · 写一页 | 待办 · 选明天 16 点 |
| --- | --- | --- |
| ![日间时间线](moments.png) | ![信纸和邮戳](paper-1.0.png) | ![周带和时间弧线](schedule-1.0.png) |

| 陪伴 · 晨报 | 陪伴 · 晚间回顾 | 待办 · 精确到分钟 |
| --- | --- | --- |
| ![清晨湖面](home-1.0.png) | ![晚间湖面](evening.png) | ![时分滚轮](time-1.0.png) |

## 操作和结果

- 陪伴首页依次展开两条安排，屏幕上只有一个「调整待办」。点开后标题与第二条一致。系统日历只读。清晨、日间、晚间的背景按本机时间选择，切换点为 05:00、11:00、18:00，无需位置或天气数据。三幅场景沿用项目内 V4 山水画稿，留出光球区域。
- 手札点日期区域打开日历，写入标题和正文后切换到草稿箱，再回到新记录。正文保留，返回后能读到草稿，正式记录列表仍为空。保留原音、附件和两项独立授权的原有写入逻辑。
- 待办点选明天，打开时分滚轮后取消，日期保留。再次打开并将分钟拖到 01 分，确认后能看到新时间。点弧线上 16 点，再切回「仅日期」保存，回读有日期、无时刻。另测闰日、改期、清空和非法值。未指定日期时，弧线快捷入口取下一次该整点，选定日期后保持该日期。

## 窄屏与双倍字号

| 陪伴 | 手札 | 待办 |
| --- | --- | --- |
| ![双倍字号晨报](home-2.0.png) | ![双倍字号手札](paper-2.0.png) | ![双倍字号待办](schedule-2.0.png) |

常规截图宽 390dp，窄屏宽 340dp。双倍字号下收起首页背景和手札邮票，正文行距随字号调整。日期带和时刻弧线可横滑，边缘可见部分相邻选项。测试未报告布局溢出。部分截图只渲染单页，不含外层导航。

## 验证与复现

本轮 10 个测试文件共 116 项通过。对改动的 11 个 Dart 文件执行静态分析，无诊断。按应用开发说明准备字体和依赖后，在 `apps/tianlai` 运行以下 PowerShell 命令可重建截图和测试结果。

```powershell
$env:TL027_CAPTURES = Join-Path $PWD '.dart_tool/v4stories'
flutter test --no-pub --no-version-check -r expanded -j 2 test/agent_high_level_ui_test.dart test/record_editor_test.dart test/follow_ups_test.dart test/companion_screen_test.dart test/companion_controller_test.dart test/external_brief_test.dart test/records_calendar_test.dart test/record_repository_test.dart test/record_transcription_timeline_test.dart test/editor_scaffold_test.dart
flutter build apk --debug --flavor uitest --no-version-check --no-pub
```

仅重建截图可在设置上面的环境变量后执行 `flutter test --no-pub test/agent_high_level_ui_test.dart`。

本机构建的独立 Android 测试包 `app.yanzhen.tianlai.uitest`，版本 `0.2.25+37`，SHA-256 为 `283bd763dd790176cb82488f436ad0f32e82b4fdb694e30723c28501f63b36ed`。逐字节比对包内 MiSans 字体、许可 PDF 与文本、六幅场景资源，均与本机源文件一致。

本轮未连接真实账号，未在手机安装或运行。Android 集成测试已更新待办标题定位，仅完成静态分析。真机触控、系统返回、软键盘遮挡、振动和读屏仍待验证。
