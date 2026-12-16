import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_record_link.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late RecordRepository repo;
  late String task, thread;
  late TaskRecordLink links;
  late AgentTaskRunner runner;

  Future<void> open() async {
    repo = await RecordRepository.open(
      path.join(dir.path, 'resume.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    await repo.agent.recoverInterruptedTasks();
    links = TaskRecordLink(repo.agent);
    runner = AgentTaskRunner(repo.agent);
  }

  Future<void> note(String id, DateTime day, {String title = '灯塔'}) async {
    await repo.save(
      RecordDraft(
        id: 'draft-$id',
        scope: id,
        entryId: id,
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: day,
        title: title,
        body: '合成观察记录 $id',
        allowAi: true,
      ),
    );
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('resume59-');
    await open();
    addTearDown(() async {
      await repo.close();
      await dir.delete(recursive: true);
    });
    thread = (await repo.agent.generalThread()).id;
    await note('a', DateTime(2026, 12, 30));
    await note('b', DateTime(2026, 12, 31));
    task = await repo.agent.createTask(
      threadId: thread,
      title: '合成回顾',
      steps: ['查看指标', '找手札', '读选定手札'],
      stepInputs: [
        {'tool': 'query_life_metrics', 'days': 1},
        {'tool': 'search_records', 'query': '灯塔'},
        {'tool': 'get_record', 'fromStep': 2},
      ],
    );
    expect((await runner.run(task)).status, AgentTaskStatus.waitingForUser);
  });

  test('跨年重开后原候选全部过期，按原查询重选，保留前一步和本人选择', () async {
    final old = await links.choices(task, thread);
    final completed = (await repo.agent.taskSteps(task)).first;
    await repo.close();
    await open();
    await repo.database.rawUpdate(
      "UPDATE entries SET revision=revision+1, body='修订后的合成记录' WHERE id='a'",
    );
    await repo.database.rawUpdate("UPDATE entries SET allow_ai=0 WHERE id='b'");
    await note('other', DateTime(2027, 1, 1), title: '风车');
    final revised = (await links.choices(task, thread)).single;
    expect(revised.record.id, 'a');
    expect(revised.record.body, '修订后的合成记录');
    expect(revised.step.resultJson, isNot(contains('合成记录')));
    expect((await runner.run(task)).status, AgentTaskStatus.waitingForUser);
    expect((await repo.agent.taskSteps(task)).last.resultJson, isNull);
    await expectLater(
      links.choose(thread, old.last),
      throwsA(isA<RecordConflict>()),
    );
    await note('new', DateTime(2027, 1, 2));
    final fresh = await links.choices(task, thread);
    expect(fresh.map((item) => item.record.id), ['new', 'a']);
    await expectLater(
      links.choose(thread, revised),
      throwsA(isA<RecordConflict>()),
    );
    await links.choose(thread, fresh.last);
    final interrupted = (await repo.agent.claimNextStep(task))!;
    await repo.close();
    await open();
    expect((await runner.run(task)).status, AgentTaskStatus.succeeded);
    expect(
      await repo.agent.completeStep(interrupted, resultJson: '{}'),
      isFalse,
    );
    expect((await runner.review(thread, task)).last.sources.single.id, 'a');
    expect((await repo.agent.taskSteps(task)).first, completed);
  });

  test('候选全部撤权后可以稍后再选，暂停恢复不能自动选中新出现的唯一手札', () async {
    await repo.database.rawUpdate('UPDATE entries SET allow_ai=0');
    expect(await links.choices(task, thread), isEmpty);
    await repo.agent.pauseTask(task);
    await repo.close();
    await open();
    await note('c', DateTime(2027, 1, 1));
    await repo.agent.resumeTask(task);
    expect((await runner.run(task)).status, AgentTaskStatus.waitingForUser);
    final option = (await links.choices(task, thread)).single;
    expect(option.record.id, 'c');
    await repo.agent.cancelTask(task);
    await expectLater(
      links.choose(thread, option),
      throwsA(isA<RecordConflict>()),
    );
    expect(await links.choices(task, thread), isEmpty);
  });

  test('已经选定后原文变化，重开执行依赖步骤不能改用其他候选', () async {
    await links.choose(thread, (await links.choices(task, thread)).last);
    final before = await repo.agent.taskSteps(task);
    await repo.close();
    await open();
    await repo.database.rawUpdate(
      "UPDATE entries SET revision=revision+1 WHERE id='a'",
    );
    expect((await runner.run(task)).status, AgentTaskStatus.failed);
    expect(await links.choices(task, thread), isEmpty);
    expect((await repo.agent.taskSteps(task)).take(2), before.take(2));
    expect(
      (await runner.progress(thread, task))!.steps[1].result!.sources,
      isEmpty,
    );
  });
}
