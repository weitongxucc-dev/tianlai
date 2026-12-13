# 天籁 V4 · 第六批体验走查

2026-12-13，基线 `aa8b568`。应用使用独立 Android 包 `app.yanzhen.tianlai.uitest`，版本 0.2.25 (37)。设备为小米 24129PN74C，Android 17。没有对日常版进行安装、卸载或清空。

## 证据怎么读

- [真机首轮脚本记录](device/)来自安装在手机上的 Flutter 集成测试。使用独立临时 SQLite 和合成记录，运行后关闭并删除测试数据库。框架命中检查通过后点按，返回调用 `handlePopRoute`，输入经测试框架注入。10 组共 121 次点按、30 次返回、5 次输入，重复动作计入次数。截图由 Flutter 在手机上直接导出，未截取通知栏。首轮之后调整了「健康数据」等字样，图中保留验收时的样子。
- [电脑走查记录](host-walk/)使用同一脚本，390 × 844 逻辑像素，内存数据库，模拟分享与手机授权状态。17 组共 200 次点按、52 次返回、11 次输入，包含首轮后修复的流程。两端有重合，次数不等于独立按钮数。
- 记录以 START 开头，只有回到主栏并通过断言才写入 PASS。`@` 表示按提示文字定位，`#` 表示按组件键定位，`=` 表示输入，`␣` 表示空格，`?` 是断言，`~` 表示部分匹配，`!` 是截图点，`<` 表示返回。其余步骤按显示文字点按。
- [正常入口](../../../apps/tianlai/lib/main.dart)另外通过 Android 输入事件点按并发送系统返回键。检查前台包名，未在其他应用中输入。未模拟真人边缘返回手势。

## 正常入口的 Android 操作

1. [陪伴首页](normal.png) → 中央音乐 → 空曲库 → 系统返回 → 我的 → 备份与找回记录 → 本机查找。系统键先收键盘，检查记录、照片、进行中、全部和时间范围，再返回备份页。未选择本机文件。
2. 从查找空结果「写下一条」进入成长片段。空白保存曾没有反应。修复后从首页「写下今天」复测，收起键盘点保存后[正文出现提示](fragment.png)，再从左上角退出。
3. 生活 → 指标录入。Android 滑动[体重刻度](wheel.png)从 65.0 到 65.3，切到步数滑至 300，再分别滑动[血压双列](pressure.png)至 121 和 79。系统返回选择「继续编辑」后三项保留，随后放弃修改。确认生活页仍为空，以上均为临时测试值。
4. 记忆 → 来源记录空状态和下滑关闭 → 定时回顾计划 → 新建 → 每周 → 星期菜单 → 回顾时间从 18 点改为 19 点 → 静默时段两组下拉框和确认 → 取消创建 → 系统返回 → 陪伴。未启用提醒。

正常入口图片裁去系统栏并缩小，和下方首轮合成记录截图分开保存。最终正常入口 APK SHA-256 为 `90C212AB74607A494A66FF81688A7F710C9065FAE8EB89E9579AEF58C25BD47B`。

## 首轮手机记录

| 路径 | 走查内容 | 应用内截图 |
| --- | --- | --- |
| [陪伴](device/companion.txt) | 设置、声音管理、陪伴记忆、查找和备份、切栏 | [陪伴](device/home.png) |
| [对话](device/conversation.txt) | 连续朗读取消、手机资料、通知、短信、简报和刷新 | |
| [待办](device/todo.txt) | 空标题、选时、取消、确认、清除时间、保存和回读 | [时间](device/todo.png) |
| [生活](device/metrics.txt) | 步数、精确输入取消、血压与饮食保存，检查数据库中的 119 和蔬菜面 | [生活](device/life.png) · [录入](device/metrics.png) |
| [日历](device/calendar.txt) | 筛选、月份、健康说明、当天详情、相册与成长故事 | |
| [记忆](device/memory.txt) | 查看原文、取消纠正、新建回顾计划并取消 | [来源](device/memory.png) |
| [手札](device/journal.txt) | 标题和正文、日期、草稿箱、保留退出、副本取消 | [书写](device/paper.png) |
| [我的](device/service.txt) | 本机账号状态、服务展开和收起、高级选项、清除取消、音色 | [个人中心](device/personal.png) |
| [资料](device/access.txt) | 授权说明取消、飞书空值、字体许可、减动开关和跨栏 | [短信说明](device/permission.png) |
| [备份](device/archive.txt) | 三类附件选择后取消、小桐预览退出、两条查找入口逐级返回 | [范围](device/copy.png) |

## 补测和修复

- [声音](host-walk/extra-voices.txt)覆盖默认音色、试听样例、重置和发音习惯增删。保存发音习惯曾在弹窗退出期间提前释放输入控制器，现等待路由完成再释放。播放中点击停止单独处理，异步加载退出后不再继续播放。未发起计费试听。
- [记忆](host-walk/extra-memories.txt)覆盖添加取消、查看来源、修正、停止、恢复、删除取消与确认。保留管理区展开状态，禁止确认空白，删除前说明影响。
- [场景](host-walk/extra-scenes.txt)、[健康来源](host-walk/extra-sources.txt)、[手札](host-walk/extra-records.txt)、[草稿](host-walk/extra-draft.txt)覆盖天气取消、生日入口、指标历史、查找与修订、编辑保存、日期回溯、链接取消、隐私开关和丢弃确认。
- [成长片段](host-walk/extra-fragment.txt)覆盖空白和纯空格、发生时间取消、草稿返回和重开、保存回读并检查仅有一条记录。空正文保存时提示并聚焦正文，输入有效文字后清除提示。
- [转场与字号回归](../../../apps/tianlai/test/agent_high_level_ui_test.dart)覆盖快速换向、输入保留、连点只开一层、系统与应用减动。两倍字号下等待滚动布局再命中目标，保留对加载中返回和滚轮未停即保存的检查。

## 复跑

在 `apps/tianlai` 下运行 `flutter test --no-pub test/everyday_walk_test.dart test/agent_high_level_ui_test.dart`。脚本输出在 `.dart_tool/v4-host-walk`。完整脚本见 [共享步骤](../../../apps/tianlai/test/support/everyday_walk.dart)。

手机集成测试只在隔离的 uitest 包运行。用 `flutter build apk --debug --flavor uitest --no-pub -t integration_test/everyday_walk_test.dart` 构建。核实包名，指定测试设备安装并启动，按进程核对结果，从应用缓存的 `v4-walk` 取回对应的步骤和图片。复跑会包含后来新增的补测。测试结束后用 `flutter build apk --debug --flavor uitest --no-pub -t lib/main.dart` 重新构建并覆盖独立测试包，确认能启动陪伴首页。

## 回归结果

- 应用目录运行 `flutter test --no-pub --no-version-check -r expanded -j 2`，537 项通过。两项需显式注入在线凭据的测试跳过。
- `packages/tianlai_music` 测试 141 项通过。本轮改动的 14 个 Dart 文件用 `dart analyze` 检查无问题。

## 边界

共享脚本跳过实际播放初始化。音乐组件在音乐包单测和界面测试中另验。未登录外部账号、调用线上模型、发出真实授权请求、读取私人资料、产生费用、录制或导入用户媒体、写入或恢复用户备份。已授权、付费、联网和真实媒体等条件分支仍需相应测试环境。没有将页面可见、静态回调计数或重复点按折算为全站覆盖率。
