# TL-017 记录页与日常导航 Blue Hour 验收记录

更新时间：2026-12-05（Asia/Shanghai）

## 范围

本记录覆盖记录页第一轮 Blue Hour 页面级迁移，以及四项日常导航共享底栏的颜色统一。记录查询、日期筛选、搜索、草稿、导入导出、录音和详情跳转沿用原有实现。本轮没有读取或上传用户资料。

## 已实现

- 记录页使用 `#DAE2FC → #F1F3FF → #D7C3D3` 垂直渐变作为日常背景。
- 页面级文本和控件切换到 Noto Sans SC 与 Blue Hour 语义色。
- “声文节律”改为浅色轻透容器，保留月份记录点和日历入口。
- 搜索保持无底色输入和下细线，焦点线切换为深靛蓝。
- 记录列表保留按日期、正文、歌曲和权限信息的现有排版语义，分隔线切换为蓝灰细线。
- 底部“写一笔”动作保持原入口，使用轻透底部表面。
- 四项日常导航和中间音乐入口统一使用浅透蓝底、深靛选中态和深靛音乐按钮。记录、相册、生活不再回退到旧暖纸色或印泥红选中线。
- 记录页与共享导航的状态栏图标保持深色，适配浅色 Blue Hour 背景。

## 自动化验证

- `flutter analyze --no-pub --no-version-check lib/main.dart lib/records/records_screen.dart` 通过，无问题。
- `flutter test --no-pub --reporter compact test/records_calendar_test.dart` 通过，共 6 项。
- `flutter test --no-pub --reporter compact test/editorial_viewport_test.dart` 通过，共 1 项，覆盖 20 个编辑页路由入口。
- `git diff --check` 通过。

## 小米 8 真机验证

设备：小米 8，serial `54fa7441`，Android 10，物理分辨率 `1080×2248`。

执行路径：

1. 构建 `app-debug.apk` 并安装，安装结果为 `Success`。
2. 冷启动 `app.yanzhen.tianlai`。
3. 从陪伴页点击“记录”进入记录页。
4. 确认记录页显示既有记录 `She sang the song`、`Tonight he ang together` 和歌曲 `tianlai-test-tone`。
5. 确认蓝雾渐变、深靛标题、搜索下划线、声文节律容器和日期列表实际渲染。
6. 确认底部四项导航切换到记录后仍使用浅透蓝底，记录选中线为深靛蓝。

截图证据保存在本机临时目录 `C:\Users\T14\AppData\Local\Temp\tianlai-device\records-blue-hour-final.png`。截图只包含本机隔离测试记录和此前生成的测试音频上下文。

## 未完成与限制

- 本轮只完成记录页和共享底部导航的第一轮视觉迁移，相册与生活主入口已在后续 TL-018／TL-019 完成第一轮迁移，播放器及各主入口多数二级页仍需按 DESIGN.md 复核。
- 记录页的真实 AI 标题、摘要和关键词仍未在小米 8 上验证，设备没有 AI 配置。
- 本轮真机只验证页面进入、既有内容显示和视觉状态，没有重复执行成长片段保存闭环。该闭环证据见 [TL-016](development-tl016-growth-fragment-2026-12-05.md)。
- 真机截图不等于小米 15 或其他 Android 版本验收。
