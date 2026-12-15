import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_repeat.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

import 'companion_test_support.dart' show insertRecord;

void main() {
  sqfliteFfiInit();
  late Directory folder;
  late RecordRepository repo;
  late TaskRepeat repeat;
  late String thread, id;
  Future<void> open() async {
    repo = await RecordRepository.open(
      '${folder.path}/repeat.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    repeat = TaskRepeat(repo.agent);
  }

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('repeat-flow-');
    addTearDown(() => folder.delete(recursive: true));
    await open();
    addTearDown(() => repo.close());
    thread = (await repo.agent.generalThread()).id;
    await insertRecord(
      repo,
      id: 'trip',
      title: '冬游',
      body: '合成手札原文',
      createdAt: DateTime(2026, 1, 1),
    );
    id = await repo.agent.createTask(
      threadId: thread,
      title: '周末整理',
      steps: ['看手札', '看近况', '查记忆'],
      stepInputs: [
        {'tool': 'get_record', 'id': 'trip'},
        {'tool': 'query_life_metrics', 'days': 3},
        {'tool': 'list_active_memories', 'query': '步行'},
      ],
    );
  });

  test('确认前不写入，并发确认只建立一个待执行后继，重启后仍可找到且再次复用', () async {
    final runner = AgentTaskRunner(repo.agent);
    expect(await repeat.preview(thread, id), isNull);
    final source = await runner.run(id);
    final before = await repo.agent.taskSteps(id);
    expect(await repeat.preview('other', id), isNull);
    final plan = (await repeat.preview(thread, id))!;
    expect(plan.labels[0], contains('冬游'));
    expect(plan.labels[1], contains('3 天'));
    expect(plan.labels[2], contains('步行'));
    expect(plan.existingId, isNull);
    expect(await repo.agent.tasks(), hasLength(1));
    final ids = await Future.wait([repeat.confirm(plan), repeat.confirm(plan)]);
    expect(ids.first, ids.last);
    expect(ids.first, isNot(id));
    expect(await repo.agent.tasks(), hasLength(2));
    expect(await repo.agent.task(id), source);
    expect(await repo.agent.taskSteps(id), before);
    final next = await repo.agent.task(ids.first);
    expect(next.status, AgentTaskStatus.pending);
    expect(next.resultJson, isNull);
    final steps = await repo.agent.taskSteps(next.id);
    expect(steps.map((s) => s.inputJson), before.map((s) => s.inputJson));
    for (final (i, step) in steps.indexed) {
      expect(step.status, AgentTaskStepStatus.pending);
      expect(step.resultJson, isNull);
      expect(step.operationId, isNot(before[i].operationId));
    }
    await repo.close();
    await open();
    final reopened = (await repeat.preview(thread, id))!;
    expect(reopened.existingId, next.id);
    expect(await repeat.confirm(reopened), next.id);
    await expectLater(repeat.confirm(plan), throwsA(isA<RecordConflict>()));
    await AgentTaskRunner(repo.agent).run(next.id);
    final another = await repeat.confirm(
      (await repeat.preview(thread, next.id))!,
    );
    expect(another, isNot(next.id));
    expect(await repo.agent.tasks(), hasLength(3));
  });

  test('核对后修订或撤回指定手札不再沿用旧确认', () async {
    await AgentTaskRunner(repo.agent).run(id);
    final plan = (await repeat.preview(thread, id))!;
    await repo.database.update(
      'entries',
      {'revision': 2},
      where: 'id = ?',
      whereArgs: ['trip'],
    );
    await expectLater(repeat.confirm(plan), throwsA(isA<RecordConflict>()));
    final fresh = (await repeat.preview(thread, id))!;
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['trip'],
    );
    await expectLater(repeat.confirm(fresh), throwsA(isA<RecordConflict>()));
    expect(await repeat.preview(thread, id), isNull);
    expect(await repo.agent.tasks(), hasLength(1));
  });

  test('复用排除旧计划、未知写入、缺参数和更换了输入的旧确认', () async {
    await AgentTaskRunner(repo.agent).run(id);
    final plan = (await repeat.preview(thread, id))!;
    for (final input in [
      '{"tool":"list_active_memories"}',
      null,
      '{"tool":"create_task"}',
      '{"tool":"get_record"}',
      'bad-input',
    ]) {
      await repo.database.update(
        'agent_task_steps',
        {'input_json': input},
        where: 'task_id = ? AND position = 0',
        whereArgs: [id],
      );
      if (input != '{"tool":"list_active_memories"}') {
        expect(await repeat.preview(thread, id), isNull);
      }
      await expectLater(repeat.confirm(plan), throwsA(isA<RecordConflict>()));
    }
    expect(await repo.agent.tasks(), hasLength(1));
  });
}
