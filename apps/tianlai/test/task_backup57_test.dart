import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_loop_screen.dart';
import 'package:tianlai/agent/task_record_link.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late Directory root;
  late RecordRepository source, restored;
  late String thread;
  const memory = '合成记忆：样本盒用橙色标签。';

  Future<RecordRepository> open(String name) async {
    final repo = await RecordRepository.open(
      '${root.path}/$name/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    return repo;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('task-backup57-');
    addTearDown(() => root.delete(recursive: true));
    source = await open('source');
    restored = await open('restored');
    for (final day in [1, 2]) {
      await source.save(
        RecordDraft(
          id: 'seed-$day',
          scope: 'synthetic',
          entryId: 'note-$day',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 6, day),
          title: '温室观察 $day',
          body: day == 1 ? '幼苗发芽。' : '叶片舒展。',
          allowAi: true,
        ),
      );
    }
    await CompanionMemoryStore(source.database).confirm(
      await CompanionMemoryStore.sourceOn(source.database, 'note-1'),
      memory,
    );
    thread = (await source.agent.generalThread()).id;
  });

  Future<String> plan({bool choose = true}) async {
    final id = await source.agent.createTask(
      title: '整理温室观察',
      threadId: thread,
      steps: ['查找手札', '读原文', '核对相关记忆'],
      stepInputs: [
        {'tool': 'search_records', 'query': '温室'},
        {'tool': 'get_record', 'fromStep': 1},
        {'tool': 'list_active_memories', 'fromStep': 1},
      ],
    );
    final runner = AgentTaskRunner(source.agent);
    expect((await runner.run(id)).status, AgentTaskStatus.waitingForUser);
    if (choose) {
      final link = TaskRecordLink(source.agent);
      final choices = await link.choices(id, thread);
      await link.choose(
        thread,
        choices.singleWhere((c) => c.record.id == 'note-1'),
      );
    }
    return id;
  }

  test('不含记忆的备份排除步骤及最终回执中的记忆，保留选定手札、完成状态和草稿', () async {
    final id = await plan();
    final runner = AgentTaskRunner(source.agent);
    expect((await runner.run(id)).resultJson, contains(memory));
    final steps = await source.agent.taskSteps(id);
    expect(steps.last.resultJson, contains(memory));
    final journal = TaskJournal(runner, thread, id);
    final notes = (await journal.availableExcerpts()).keys.where(
      (e) => !e.memory,
    );
    final draft = (await journal.createDraft(notes.toList())).draft!;
    final store = LocalBackupStore(source);
    final file = File('${root.path}/local.zip');
    await store.exportTo(file, includeHistory: true);
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    expect(
      utf8.decode(archive.findFile('data.json')!.content).contains(memory),
      isFalse,
    );
    expect((await store.reviewImport(file)).alreadyRestored, isFalse);
    expect((await source.agent.task(id)).resultJson, contains(memory));

    final backup = LocalBackupStore(restored);
    await backup.importFrom(file);
    final local = AgentTaskRunner(restored.agent);
    final after = await restored.agent.taskSteps(id);
    expect(after.take(2), steps.take(2));
    expect(after.last.operationId, steps.last.operationId);
    expect(after.last.status, AgentTaskStepStatus.succeeded);
    expect((await local.run(id)).status, AgentTaskStatus.succeeded);
    expect(await restored.agent.taskSteps(id), after);
    final parts = TaskJournal.excerpts(await local.review(thread, id));
    expect(parts.single.id, 'note-1');
    final copy = TaskJournal(local, thread, id);
    final resumed = (await copy.createDraft(parts)).draft!;
    expect(resumed.id, draft.id);
    expect(resumed.body, draft.body);
    final saved = await restored.save(resumed);
    expect((await backup.importFrom(file)).skipped, isTrue);
    expect((await copy.createDraft(parts)).entryId, saved.id);
    expect(await restored.listDrafts(), isEmpty);
  });

  testWidgets('暂停与待选任务分别续办，原会话授权不延续，已完成步骤不重跑', (tester) async {
    final session = await tester.runAsync(() async {
      final waiting = await plan(choose: false);
      final paused = await plan();
      final runner = AgentTaskRunner(source.agent);
      final next = (await runner.progress(thread, paused))!.next!;
      await runner.run(paused, onlyStep: next);
      final old = await TaskLoop.open(
        AgentRuntime(
          source,
          provider: FakeAgentProvider([
            (
              content: null,
              toolCalls: [
                (
                  id: 'ask',
                  name: 'decide_task_loop',
                  arguments: {
                    'action': 'ask',
                    'text': '还要核对标签吗？',
                    'citations': [],
                  },
                ),
              ],
            ),
          ]),
        ),
        thread,
        paused,
      );
      expect((await old.run('核对观察记录')).stop, LoopStop.question);
      await source.agent.pauseTask(paused);
      final before = await source.agent.taskSteps(paused);
      final archive = File('${root.path}/complete.zip');
      await LocalBackupStore(
        source,
      ).exportTo(archive, includeHistory: true, includeMemories: true);
      await LocalBackupStore(restored).importFrom(archive);
      final agent = AgentRuntime(restored, provider: FakeAgentProvider([]));
      final local = AgentTaskRunner(agent);
      expect((await local.run(waiting)).status, AgentTaskStatus.waitingForUser);
      expect((await local.progress(thread, waiting))!.next, isNull);
      final link = TaskRecordLink(agent);
      final choices = await link.choices(waiting, thread);
      expect(
        choices.map((c) => c.record.id),
        unorderedEquals(['note-1', 'note-2']),
      );
      await link.choose(
        thread,
        choices.singleWhere((c) => c.record.id == 'note-2'),
      );
      expect((await local.run(waiting)).status, AgentTaskStatus.succeeded);
      expect(
        TaskJournal.excerpts(await local.review(thread, waiting)).single.id,
        'note-2',
      );
      expect((await local.run(paused)).status, AgentTaskStatus.paused);
      expect(await agent.taskSteps(paused), before);
      return TaskLoop.open(agent, thread, paused);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: TaskLoopScreen(session: session!, title: '整理温室观察'),
      ),
    );
    expect(find.text('同意并开始'), findsOneWidget);
    expect(find.text('还要核对标签吗？'), findsNothing);
    expect(session.callsLeft, TaskLoop.maxCalls);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      final id = session.taskId;
      final local = AgentTaskRunner(restored.agent);
      final before = await source.agent.taskSteps(id);
      final next = (await local.progress(thread, id))!.next!;
      expect(next.id, before.last.id);
      expect(
        (await local.run(id, onlyStep: next)).status,
        AgentTaskStatus.succeeded,
      );
      final after = await restored.agent.taskSteps(id);
      expect(after.take(2), before.take(2));
      expect(after.last.resultJson, contains(memory));
      expect((await restored.agent.task(id)).resultJson, after.last.resultJson);
      await local.run(id, onlyStep: next);
      expect(await restored.agent.taskSteps(id), after);
    });
  });
}
