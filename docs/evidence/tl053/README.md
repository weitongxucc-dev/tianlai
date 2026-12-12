# 操作、返回和版式走查 · 2026-12-12

对应 [#49](https://github.com/weitongxucc-dev/tianlai/issues/49) 和 [#50](https://github.com/weitongxucc-dev/tianlai/issues/50)。Windows 上用 Flutter 组件测试和合成资料渲染。旧版取自 `91407a0`，用相同的测试入口、数据和字体重新运行。系统时间取自各次测试运行时。黑色照片是测试用单像素图。

## 一级页面对照

| 栏目 | 修改前 | 修改后 | 重点 |
|---|---|---|---|
| 陪伴 | [旧版](before-companion.png) | [当前](companion.png) | 标题左对齐，查找、记忆和更多在右上，保留简报与待办 |
| 生活 | [旧版](before-life.png) | [当前](life.png) | 日期移到标题下，指标可进入历史 |
| 记忆 | [旧版](before-memory.png) | [当前](memory.png) | 记忆条数与来源同组，空提议压缩为一行 |
| 我的 | [旧版](before-settings.png) | [当前](settings.png) | 相册、全部手札前移，模型名换行，见 [340dp 双倍字号](settings-large.png) |

## 入口与返回

| 起点与操作 | 原问题或检查目标 | 本轮复测 |
|---|---|---|
| 我的 → 本地备份与留给小桐 → 本机查找 | 路由丢失返回值，点击后退回设置 | [查找](lookup.png)自动聚焦，输入“散步”命中记忆。模拟返回到备份，点左上再回我的 |
| 陪伴 → 记忆 | 打开了第二份页面，丢失底栏 | 同一栏目内更新，停用记忆即时隐藏，模拟返回回到陪伴 |
| 陪伴输入 → 我的 → 九个入口 → 陪伴 | 检查键盘、焦点、返回位置和草稿 | 各入口左上返回可点，回到原列表位置，未发送内容保留 |
| 我的 → 相册 → 成长故事，手札 → 日历 | 检查二三级返回和新增动作 | [相册](album.png)修复扩展按钮的圆形裁剪，检查按钮轮廓覆盖图标与文字。手札列表补齐返回，两条路径均可逐层退出 |
| 陪伴 → 每日简报 → 新建待办 | 返回是否误写入 | 取消后仍只有原待办。另测来源变化、修改取消与撤销 |
| 生活 → 步数历史、指标录入、仅看手札 | 检查退出、还原筛选和跨日失效 | 模拟返回正常，可恢复显示全部。修复跨午夜持续加载，跨年后可继续录入 |
| 生活 → 中央音乐 → 失败 → 连点重新读取 | 原先触发两次初始化，加载时无显式返回 | [失败](music-error.png)可重试，连点只重试一次，[加载](music-loading.png)时可返回生活 |
| 曲库 → 来源 → 曲库 → 上级 | 独立曲库缺少左上返回 | [曲库](library.png)可退出，歌单详情检查返回控件及播放队列 |

## 证据边界

- **应用** 19 个文件 166 项通过。包含组件、数据、来源和同步测试，不能等同于 166 个按钮。最后调整音乐提示后复跑引用主入口的两个文件，44 项通过，计数不重复。音乐包三个文件 34 项通过。改动的 21 个 Dart 文件通过格式与静态检查。
- **覆盖范围** 另有 20 个页面及部分字号变体共 28 个渲染检查。主栏、备份与查找测试 390dp 常规字号和 340dp 双倍字号。部分工具页用测试上级路由验证返回按钮可触达，实际导航路径以表格为准。
- **下一轮** 按模块补齐保存连点、删除与撤销、断网重试、权限拒绝与恢复、系统选择器取消、后台恢复。物理返回手势、真机软键盘、系统授权、真实播放和其他应用交接待独立验证。未安装、读取或修改手机。

## 复跑

依赖已就绪时在 `apps/tianlai` 执行。截图输出目录按需要指定，未指定时只跑测试。

```powershell
$env:TL027_CAPTURES = "$PWD/.dart_tool/tl053/after"
flutter test --no-pub --concurrency=2 --dart-define="EDITORIAL_CAPTURES=$PWD/.dart_tool/tl053/routes" test/agent_high_level_ui_test.dart test/companion_screen_test.dart test/companion_archive_test.dart test/companion_memory_screen_test.dart test/app_theme_test.dart test/my_screen_test.dart test/life_layout_test.dart test/life_screen_test.dart test/life_health_ui_test.dart test/records_calendar_test.dart test/record_editor_test.dart test/album_screen_test.dart test/sync_account_screen_test.dart test/agent_workbench_screen_test.dart test/companion_controller_test.dart test/editorial_viewport_test.dart test/cloud_sync_test.dart test/sync_consistency_test.dart test/agent_cloud_sync_test.dart
Set-Location ../../packages/tianlai_music
flutter test --no-pub --concurrency=1 test/music_screen_test.dart test/music_accessibility_test.dart test/music_playlist_ui_test.dart
```
