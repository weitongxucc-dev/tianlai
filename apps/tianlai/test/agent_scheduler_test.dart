import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_scheduler.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repo;
  late AgentScheduler scheduler;
  late DateTime clock;

  DateTime day(int date, int hour, [int minute = 0]) =>
      DateTime.utc(2026, 12, date, hour, minute);

  Future<void> open() async {
    repo = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    scheduler = AgentScheduler(repo.agent, now: () => clock);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tianlai-scheduler-');
    clock = day(7, 10); // Monday.
    await open();
    await AgentScheduler.createSchema(repo.database);
  });

  tearDown(() async {
    await repo.close();
    await directory.delete(recursive: true);
  });

  Future<String> daily(int hour, {int quietStart = 22, int quietEnd = 9}) =>
      scheduler.createSchedule(
        title: '整理记忆',
        cadence: AgentScheduleCadence.daily,
        hour: hour,
        minute: 0,
        toolName: 'list_active_memories',
        quietStartHour: quietStart,
        quietEndHour: quietEnd,
      );

  test('单条记录对话不能创建全库计划，旧计划和已排队任务执行前复查', () async {
    final record = await repo.agent.createThread(
      kind: AgentThreadKind.object,
      contextId: 'sample',
    );
    await expectLater(
      scheduler.createSchedule(
        threadId: record.id,
        title: '范围核对',
        cadence: AgentScheduleCadence.daily,
        hour: 11,
        minute: 0,
        toolName: 'list_active_memories',
      ),
      throwsA(isA<RecordConflict>()),
    );
    expect(await scheduler.listSchedules(), isEmpty);
    final schedule = await daily(11);
    await repo.database.update(
      'agent_schedules',
      {'thread_id': record.id},
      where: 'id = ?',
      whereArgs: [schedule],
    );
    final run = (await scheduler.runDueSchedules(at: day(7, 11))).single;
    expect(run.status, AgentScheduleRunStatus.failed);
    expect(await repo.agent.tasks(), isEmpty);
    final original = await repo.agent.generalThread();
    final id = await repo.agent.createTask(
      title: '历史任务',
      threadId: original.id,
      steps: ['读取手札'],
      input: {'tool': 'search_records', 'query': '私人'},
    );
    await repo.database.update(
      'agent_tasks',
      {'thread_id': record.id},
      where: 'id = ?',
      whereArgs: [id],
    );
    final blocked = await AgentTaskRunner(repo.agent).run(id);
    expect(blocked.status, AgentTaskStatus.failed);
    expect(blocked.error, contains('重新核对'));
    expect(blocked.resultJson, isNull);
  });

  test('跨午夜静默保留原计划窗口，重启后在 09:00 只触发一次', () async {
    await AgentScheduler.createSchema(repo.database);
    final id = await daily(23);
    final deferred = (await scheduler.runDueSchedules(at: day(7, 23))).single;
    expect(deferred.status, AgentScheduleRunStatus.deferredQuiet);
    expect(deferred.windowKey, '${day(7, 23).millisecondsSinceEpoch}');
    expect((await scheduler.listSchedules()).single.nextRunAt, day(8, 9));
    expect(await repo.agent.tasks(), isEmpty);
    expect(await scheduler.runDueSchedules(at: day(8, 8, 59)), isEmpty);

    await repo.close();
    await open();
    final res = await Future.wait([
      scheduler.runDueSchedules(at: day(8, 9)),
      AgentScheduler(repo.agent).runDueSchedules(at: day(8, 9)),
    ]);
    final run = res.expand((r) => r).single;
    expect(run.status, AgentScheduleRunStatus.triggered);
    expect(run.operationId, 'schedule:$id:${deferred.windowKey}');
    expect((await repo.agent.tasks()).single.id, run.taskId);
    expect((await scheduler.listSchedules()).single.nextRunAt, day(8, 23));
    expect((await scheduler.listSchedules()).single.lastRunAt, day(8, 9));
    expect(await repo.database.query('agent_schedule_runs'), hasLength(2));
    expect(await scheduler.runDueSchedules(at: day(8, 9)), isEmpty);
  });

  test('静默同日顺延；早晨的跨夜静默截止也是当天', () async {
    final morning = await daily(7);
    final afternoon = await daily(12, quietStart: 12, quietEnd: 14);
    final dayRuns = await scheduler.runDueSchedules(at: day(7, 12));
    expect(dayRuns.single.status, AgentScheduleRunStatus.deferredQuiet);
    expect(dayRuns.single.scheduleId, afternoon);
    final afternoonRun = (await scheduler.runDueSchedules(
      at: day(7, 14),
    )).single;
    expect(afternoonRun.status, AgentScheduleRunStatus.triggered);
    final morningRun = (await scheduler.runDueSchedules(at: day(8, 7))).single;
    expect(morningRun.scheduleId, morning);
    expect(morningRun.status, AgentScheduleRunStatus.deferredQuiet);
    final schedule = (await scheduler.listSchedules()).first;
    expect(schedule.id, morning);
    expect(schedule.nextRunAt, day(8, 9));
  });

  test('周计划和间隔计划跳过滞后窗口，暂停恢复不补跑', () async {
    final weekly = await scheduler.createSchedule(
      title: '周回顾',
      cadence: AgentScheduleCadence.weekly,
      weekday: DateTime.wednesday,
      hour: 11,
      minute: 30,
      toolName: 'query_life_metrics',
    );
    final interval = await scheduler.createSchedule(
      title: '隔天整理',
      cadence: AgentScheduleCadence.intervalDays,
      intervalDays: 2,
      hour: 11,
      minute: 0,
      toolName: 'list_active_memories',
    );
    final initial = await scheduler.listSchedules();
    expect(initial.map((s) => s.nextRunAt), [day(7, 11), day(9, 11, 30)]);
    await scheduler.setEnabled(interval, false);
    clock = day(18, 12);
    final runs = await scheduler.runDueSchedules();
    expect(runs.single.scheduleId, weekly);
    await scheduler.setEnabled(interval, true);
    final resumed = await scheduler.listSchedules();
    expect(resumed.map((s) => s.nextRunAt), [day(19, 11), day(23, 11, 30)]);
    expect(await scheduler.runDueSchedules(), isEmpty);
    expect(
      (await scheduler.runDueSchedules(at: day(19, 11))).single.scheduleId,
      interval,
    );
    await scheduler.deleteSchedule(interval);
    expect((await scheduler.listSchedules()).single.id, weekly);
    expect(
      (await repo.database.query('agent_schedule_runs')).single['schedule_id'],
      weekly,
    );
    expect(await repo.agent.tasks(), hasLength(2));
  });

  test('拒绝写工具和非法计划；只读快照不能被 input.tool 替换', () async {
    await expectLater(
      scheduler.createSchedule(
        title: '不允许',
        cadence: AgentScheduleCadence.daily,
        hour: 11,
        minute: 0,
        toolName: 'create_task',
      ),
      throwsA(isA<RecordConflict>()),
    );
    await expectLater(
      scheduler.createSchedule(
        title: '非法间隔',
        cadence: AgentScheduleCadence.intervalDays,
        hour: 11,
        minute: 0,
        intervalDays: 0,
        toolName: 'list_active_memories',
      ),
      throwsA(isA<RecordConflict>()),
    );
    await expectLater(
      scheduler.createSchedule(
        title: '非法星期',
        cadence: AgentScheduleCadence.weekly,
        hour: 11,
        minute: 0,
        weekday: 0,
        toolName: 'list_active_memories',
      ),
      throwsA(isA<RecordConflict>()),
    );
    expect(await scheduler.listSchedules(), isEmpty);
    final thread = await repo.agent.generalThread();
    await scheduler.createSchedule(
      threadId: thread.id,
      title: '搜索授权记录',
      cadence: AgentScheduleCadence.daily,
      hour: 11,
      minute: 0,
      toolName: 'search_records',
      input: {'tool': 'create_task', 'query': '海边'},
    );
    final run = (await scheduler.runDueSchedules(at: day(7, 11))).single;
    final task = await repo.agent.task(run.taskId!);
    expect(task.threadId, thread.id);
    expect(jsonDecode(task.inputJson), {
      'tool': 'search_records',
      'query': '海边',
    });
    // D4 计划已触发仅代表排队，执行器完成前没有成果。
    expect(task.status, AgentTaskStatus.pending);
    expect(task.resultJson, isNull);
    expect(
      (await AgentTaskRunner(repo.agent).run(task.id)).status,
      AgentTaskStatus.succeeded,
    );
  });

  test('步骤写入失败时回滚任务头，记录失败且不重复处理窗口', () async {
    await daily(11);
    await repo.database.execute(
      '''CREATE TRIGGER inject_step_failure BEFORE INSERT ON agent_task_steps
      BEGIN SELECT RAISE(ABORT, 'fixture failure'); END''',
    );
    final run = (await scheduler.runDueSchedules(at: day(7, 11))).single;
    expect(run.status, AgentScheduleRunStatus.failed);
    expect(run.error, isNotEmpty);
    expect(run.taskId, isNull);
    expect(await repo.agent.tasks(), isEmpty);
    expect(
      (await repo.database.query('agent_schedule_runs')).single['status'],
      'failed',
    );
    expect(await scheduler.runDueSchedules(at: day(7, 11)), isEmpty);
    expect((await scheduler.listSchedules()).single.nextRunAt, day(8, 11));
  });

  test('运行记录写入失败时整笔回滚，重试只产生一个任务', () async {
    await daily(11);
    await repo.database.execute(
      '''CREATE TRIGGER inject_run_failure BEFORE INSERT ON agent_schedule_runs
      BEGIN SELECT RAISE(ABORT, 'fixture failure'); END''',
    );
    await expectLater(
      scheduler.runDueSchedules(at: day(7, 11)),
      throwsA(isA<DatabaseException>()),
    );
    expect(await repo.agent.tasks(), isEmpty);
    expect((await scheduler.listSchedules()).single.nextRunAt, day(7, 11));
    await repo.database.execute('DROP TRIGGER inject_run_failure');
    expect(
      (await scheduler.runDueSchedules(at: day(7, 11))).single.status,
      AgentScheduleRunStatus.triggered,
    );
    expect(await repo.agent.tasks(), hasLength(1));
  });
}
