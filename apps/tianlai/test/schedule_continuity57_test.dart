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
  late DateTime now;

  DateTime day(int date, int hour) => DateTime.utc(2026, 12, date, hour);

  Future<void> open() async {
    repo = await RecordRepository.open(
      path.join(directory.path, 'synthetic.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    scheduler = AgentScheduler(repo.agent, now: () => now);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('schedule57-');
    now = day(29, 10);
    await open();
  });

  tearDown(() async {
    await repo.close();
    await directory.delete(recursive: true);
  });

  Future<String> daily({Map<String, Object?> input = const {'days': 1}}) =>
      scheduler.createSchedule(
        title: '合成回顾',
        cadence: AgentScheduleCadence.daily,
        hour: 11,
        minute: 0,
        toolName: 'query_life_metrics',
        input: input,
      );

  test('旧游标回退到已补办的窗口，重开后只补一次尚未覆盖的日期', () async {
    final id = await daily();
    now = day(31, 12);
    final first = (await scheduler.runDueSchedules()).single;
    expect(first.windowKey, '${day(29, 11).millisecondsSinceEpoch}');
    await AgentTaskRunner(repo.agent).run(first.taskId!);
    await repo.database.update(
      'agent_schedules',
      {'next_run_at': day(29, 11).millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
    await repo.close();
    now = DateTime.utc(2027, 1, 2, 12);
    await open();
    final polls = await Future.wait([
      scheduler.runDueSchedules(),
      AgentScheduler(repo.agent).runDueSchedules(at: now),
    ]);
    final run = polls.expand((batch) => batch).single;
    expect(
      run.windowKey,
      '${DateTime.utc(2027, 1, 1, 11).millisecondsSinceEpoch}',
    );
    expect(run.status, AgentScheduleRunStatus.triggered);
    expect(await repo.agent.tasks(), hasLength(2));
    expect(
      (await scheduler.listSchedules()).single.nextRunAt,
      DateTime.utc(2027, 1, 3, 11),
    );
    expect(await scheduler.runDueSchedules(), isEmpty);
  });

  test('静默顺延后游标回退，重开时复用回执，次晨只入队一次', () async {
    final id = await daily();
    now = day(29, 23);
    final deferred = (await scheduler.runDueSchedules()).single;
    expect(deferred.status, AgentScheduleRunStatus.deferredQuiet);
    await repo.database.update(
      'agent_schedules',
      {'next_run_at': day(29, 11).millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
    await repo.close();
    now = day(30, 7);
    await open();
    expect(await scheduler.runDueSchedules(), isEmpty);
    expect((await scheduler.listSchedules()).single.nextRunAt, day(30, 9));
    expect(await repo.agent.tasks(), isEmpty);
    now = day(30, 9);
    final run = (await scheduler.runDueSchedules()).single;
    expect(run.windowKey, deferred.windowKey);
    expect(run.status, AgentScheduleRunStatus.triggered);
    expect(await scheduler.runDueSchedules(), isEmpty);
    expect(await repo.database.query('agent_schedule_runs'), hasLength(2));
    expect((await scheduler.listSchedules()).single.nextRunAt, day(30, 11));
  });

  test('跨日不绕过原计划的等待确认或暂停，同名独立计划照常入队', () async {
    final id = await daily();
    now = day(29, 11);
    final taskId = (await scheduler.runDueSchedules()).single.taskId!;
    await repo.database.update(
      'agent_tasks',
      {'status': AgentTaskStatus.waitingForUser.storageName},
      where: 'id = ?',
      whereArgs: [taskId],
    );
    now = day(29, 12);
    final other = await daily();
    await repo.close();
    now = day(30, 12);
    await open();
    expect((await scheduler.runDueSchedules()).single.scheduleId, other);
    final waiting = await repo.agent.task(taskId);
    expect(waiting.status, AgentTaskStatus.waitingForUser);
    expect(waiting.resultJson, isNull);
    await scheduler.setEnabled(other, false);
    await repo.agent.pauseTask(taskId);
    now = day(31, 12);
    expect(await scheduler.runDueSchedules(), isEmpty);
    expect((await repo.agent.task(taskId)).status, AgentTaskStatus.paused);
    expect(await repo.agent.tasks(), hasLength(2));
    await repo.agent.cancelTask(taskId);
    expect(await scheduler.runDueSchedules(), isEmpty);
    now = DateTime.utc(2027, 1, 1, 11);
    expect((await scheduler.runDueSchedules()).single.scheduleId, id);
    expect((await repo.agent.task(taskId)).status, AgentTaskStatus.cancelled);
  });

  test('创建和重启补办都校验本地单步参数，非法快照只记一次失败', () async {
    await expectLater(
      daily(input: {'fromStep': 1}),
      throwsA(isA<RecordConflict>()),
    );
    final id = await daily();
    await repo.database.update(
      'agent_schedules',
      {'input_json': '{"days":91,"kind":"personal_follow_up"}'},
      where: 'id = ?',
      whereArgs: [id],
    );
    await repo.close();
    now = day(31, 12);
    await open();
    final run = (await scheduler.runDueSchedules()).single;
    expect(run.status, AgentScheduleRunStatus.failed);
    expect(run.taskId, isNull);
    expect(await repo.agent.tasks(), isEmpty);
    expect(await scheduler.runDueSchedules(), isEmpty);
    expect((await scheduler.listSchedules()).single.lastRunAt, isNull);
  });
}
