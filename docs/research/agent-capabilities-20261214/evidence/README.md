# 本地验证记录

2026-12-14 · Windows / Flutter / 分支 feature/tl047-inbox，HEAD c160f8c 加当时工作区未提交的连接页、日程与其他改动。结论针对该工作区，非已发布安装包。全程使用现有测试夹具、临时 SQLite 库与替身模型，没有把私人资料交给在线模型。未做真机后台、系统授权、云端或真实租户验收。

## 原有回归测试

在 apps/tianlai 下，已有依赖就绪时运行。首次并行结果 107 项通过。为消除交错输出对逐文件归属的影响，改用串行确认加载清单。

~~~powershell
$files = 'agent_runtime','agent_provider','agent_memory_governance','agent_scheduler','follow_ups','external_brief','companion_memory','companion_controller','local_backup','agent_cloud_sync','sync_queue','sync_consistency' | ForEach-Object { "test/" + $_ + "_test.dart" }
flutter test --no-pub --concurrency=1 -r expanded @files
flutter test --no-pub -r expanded ../../docs/research/agent-capabilities-20261214/evidence/probe_test.dart
~~~

串行日志摘录，去除机器绝对路径。

~~~text
00:00 +0: loading test/agent_runtime_test.dart
00:08 +28: loading test/agent_provider_test.dart
00:11 +44: loading test/agent_memory_governance_test.dart
00:14 +49: loading test/agent_scheduler_test.dart
00:17 +55: loading test/follow_ups_test.dart
00:20 +59: loading test/external_brief_test.dart
00:22 +62: loading test/companion_memory_test.dart
00:26 +67: loading test/companion_controller_test.dart
00:30 +79: loading test/local_backup_test.dart
00:36 +85: loading test/agent_cloud_sync_test.dart
00:42 +91: loading test/sync_queue_test.dart
00:45 +97: loading test/sync_consistency_test.dart
00:52 +107: All tests passed!
~~~

## 六个额外诊断

[可复跑探针](probe_test.dart) 每项新建临时库并清理。断言只保障观察所需前提，**探针运行完毕不代表行为正确**。修复时将下表的正确预期写成正式回归，禁止把当前错误输出固化为通过条件。

~~~text
D1 succeeded list_active_memories,list_active_memories
D2 failed -> succeeded step=failed result=false
D3 first=true second=false task=succeeded step=running
D4 slot=triggered task=pending result=false
D5 initial=false unrelated=true search=1
D6 failed,pending -> failed,failed
~~~

| 项目 | 输入与观察 | 判断与修复验收 |
|---|---|---|
| D1 | “列出记忆、读取生活指标”两个标题，任务只给 list_active_memories。两步都执行列记忆并报成功 | 证明当前按任务传参不能保证异构步骤。新计划必须传每步工具及参数，缺失时阻止执行 |
| D2 | 读取不存在的记录，失败后重跑。父成功、子失败、无结果 | P0。未修复输入时不能成功。换有效输入后显式重试，凭回读结果转成功 |
| D3 | 第一次领取尚未完结时第二次领取。第二次返回空，父成功、子仍运行 | P0。顺序调用模拟交叠，未声称复现真实多设备并发。无可领取项不能提前结束父任务 |
| D4 | 固定 UTC 时间触发每日计划，槽位已触发，任务仍待执行且无结果 | 这是调度边界。另测后台何时真正执行、何时产生结果及投递回执 |
| D5 | 先确认“海边听风”，后确认五条无关事实。问海边时，首轮系统上下文不含相关事实、含书架，显式查询命中 1 条 | 证明按最近五条注入偏离问题。替身模型不会主动再查，不能据此断言真实模型最终答错 |
| D6 | 两步读取同一缺失记录，第一次失败后再次运行。第二步从待执行变成失败 | P0。当前缺少显式前置依赖，序列计划失败后不能直接越过前一步。明确独立的步骤才允许另行执行 |

## 定位到代码

以下行号为审计时快照，后续请按方法名查找。

- [agent_runtime.dart](../../../../apps/tianlai/lib/agent/agent_runtime.dart#L2252) 的 claimNextStep 只找 pending，没有待领取行时直接写父成功。失败父状态未被拦截。结合 [运行循环](../../../../apps/tianlai/lib/agent/agent_task_runner.dart#L15) 和 [工作台重试](../../../../apps/tianlai/lib/agent/agent_workbench_screen.dart#L1028)，解释 D2、D3、D6。优先修同一个根因。
- [创建步骤](../../../../apps/tianlai/lib/agent/agent_runtime.dart#L2170) 与 [读取任务级输入](../../../../apps/tianlai/lib/agent/agent_task_runner.dart#L36) 解释 D1。当前 [工具注册表](../../../../apps/tianlai/lib/agent/agent_tools.dart#L42) 有六个可用于本地无人值守的读取工具、两个连接器读取接口、四个确认类动作。三类权限不可互换。
- [定时触发](../../../../apps/tianlai/lib/agent/agent_scheduler.dart#L301)、[应用生命周期](../../../../apps/tianlai/lib/main.dart#L281) 和 [Android 提醒](../../../../apps/tianlai/android/app/src/main/kotlin/app/yanzhen/tianlai/ReviewReminder.kt#L136) 分别定位计划、应用内处理与提醒，D4 没有测到系统通知实际送达。
- [组装消息](../../../../apps/tianlai/lib/agent/agent_runtime.dart#L739) 取同线程近期已完成消息及最多五条已确认事实。[记忆排序](../../../../apps/tianlai/lib/companion/companion_memory.dart#L83) 和 [显式检索](../../../../apps/tianlai/lib/agent/agent_runtime.dart#L1514) 解释 D5。
- [确认动作](../../../../apps/tianlai/lib/agent/agent_runtime.dart#L1683) 有领取保护，[中断恢复](../../../../apps/tianlai/lib/agent/agent_runtime.dart#L2420) 需随未来写操作增加回执核对。本次没有实测外部写入丢失或重复。
