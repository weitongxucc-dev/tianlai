# 编辑页操作与返回 · 2026-12-13

接续[首轮主栏目走查](../tl053/README.md)。对应 [#49](https://github.com/weitongxucc-dev/tianlai/issues/49) 与 [#50](https://github.com/weitongxucc-dev/tianlai/issues/50)。电脑端 Flutter 截图使用合成资料，前后两轮日期随运行时间变化。故事缩略图是测试图片或其加载占位。

## 前后对照

| 页面 | 5a056bd | 本轮 | 验证内容 |
|---|---|---|---|
| 新建待办 | [原图](before-task.png) | [当前](task.png) | 正文底部的确认保存移到右上。空标题提示随修改消失，恢复原值直接退出，连点只新增一条 |
| 今日生活录入 | [原图](before-life.png) | [当前](life.png) | 身体指标、饮食在前，授权与来源在后。清空已有数值需再次确认 |
| 编辑故事 | [原图](before-story.png) | [当前](story.png) | 一张照片对应一组配文和移动操作。移除后在同一次编辑内重新选入可恢复配文。取消解散不影响修改，连点保存只增加一个版本 |

## 复现和复测

- 三页改动内容后返回原本会直接退出。现用共同的编辑页组件，未保存时显示[退出确认](exit.png)。模拟系统返回可先关闭确认框，继续编辑保留输入。保存中不能退回或连点。此保护不包含应用进程被终止后的草稿恢复。
- 生活录入从 5276 步删空保存，原先没有确认。现可在[清除确认](clear.png)中继续编辑并放弃修改，核对原值仍为 5276。显式确认后才清空，已保存的饮食不变。
- 将步数改成 6000，填写一条饮食，使用内存测试库的临时触发器拒绝饮食写入。确认原步数仍为 5276，页面[保留输入并提示失败](retry.png)，不暴露底层数据库报错。解除故障后连点保存，步数更新为 6000 且饮食只新增一次，返回后错误提示消失。
- [待办 340dp](task-large.png)、[生活失败 340dp](retry-large.png)、[故事 390dp](story-large.png)均使用双倍字号。录入校验、弹窗与保存操作另有组件测试。

## 复跑

Windows 端 15 个文件共 133 项通过。七个 Dart 文件格式及静态检查通过。依赖已就绪时从 `apps/tianlai` 运行以下命令。

```powershell
$env:TL027_CAPTURES = "$PWD/.dart_tool/editor-check/after"
flutter test --no-pub --concurrency=2 --dart-define="EDITORIAL_CAPTURES=$PWD/.dart_tool/editor-check/routes" test/agent_high_level_ui_test.dart test/editorial_viewport_test.dart test/life_layout_test.dart test/album_screen_test.dart test/life_screen_test.dart test/editor_scaffold_test.dart test/album_pending_workflow_test.dart test/album_store_test.dart test/life_store_test.dart test/life_diet_test.dart test/follow_ups_test.dart test/agent_workbench_screen_test.dart test/linked_issue_test.dart test/external_brief_test.dart test/life_health_ui_test.dart
```

只验证模拟路由、合成资料和本地写入。未安装真机、读取真实资料、调用模型或发起系统授权。仍需逐项核验手札草稿与附件、录音、设置弹窗、Android 键盘与手势、真实系统选择器和撤权返回。
