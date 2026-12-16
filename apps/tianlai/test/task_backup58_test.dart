import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  const memory = '合成记忆：观察台要提前预约。';
  late RecordRepository restored;
  late LocalBackupStore backup;
  late File reduced, full;
  late String thread, paused, finished;
  late RecordDraft draft;
  late AgentTaskRunner local;

  setUp(() async {
    final root = await Directory.systemTemp.createTemp('task-backup58-');
    addTearDown(() => root.delete(recursive: true));
    Future<RecordRepository> open(String name) async {
      final repo = await RecordRepository.open(
        '${root.path}/$name/records.sqlite',
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(repo.close);
      return repo;
    }

    final source = await open('source');
    final agent = source.agent;
    final runner = AgentTaskRunner(agent);
    thread = (await agent.generalThread()).id;
    await source.save(
      RecordDraft(
        id: 'seed',
        scope: 'synthetic',
        entryId: 'hill',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 1, 31, 23, 45),
        title: '山顶观星',
        body: '夜里云散了。',
        allowAi: true,
      ),
    );
    await CompanionMemoryStore(source.database).confirm(
      await CompanionMemoryStore.sourceOn(source.database, 'hill'),
      memory,
    );
    await LifeStore.of(source).saveSteps(DateTime(2026, 2, 1), 5137);
    Future<String> plan({required bool nextDay}) => agent.createTask(
      threadId: thread,
      title: nextDay ? '核对观星次日步数' : '整理观星资料',
      steps: ['查手札', '看相关记忆', if (nextDay) '查次日步数'],
      stepInputs: [
        {'tool': 'search_records', 'query': '山顶观星'},
        {'tool': 'list_active_memories', 'fromStep': 1},
        if (nextDay)
          {'tool': 'query_life_metrics', 'fromStep': 1, 'dayOffset': 1},
      ],
    );
    finished = await plan(nextDay: false);
    expect((await runner.run(finished)).resultJson, contains(memory));
    final journal = TaskJournal(runner, thread, finished);
    final excerpts = (await journal.availableExcerpts()).keys;
    draft = (await journal.createDraft(
      excerpts.where((e) => !e.memory),
    )).draft!;
    paused = await plan(nextDay: true);
    for (var i = 0; i < 2; i++) {
      final next = (await runner.progress(thread, paused))!.next!;
      await runner.run(paused, onlyStep: next);
    }
    await agent.pauseTask(paused);
    final store = LocalBackupStore(source);
    reduced = File('${root.path}/reduced.zip');
    full = File('${root.path}/full.zip');
    await store.exportTo(reduced, includeHistory: true);
    await store.exportTo(full, includeHistory: true, includeMemories: true);

    restored = await open('restored');
    local = AgentTaskRunner(restored.agent);
    backup = LocalBackupStore(restored);
    await backup.importFrom(reduced);
    expect(
      (await restored.agent.taskSteps(paused))[1].resultJson,
      isNot(contains(memory)),
    );
    expect(
      (await restored.agent.task(finished)).resultJson,
      isNot(contains(memory)),
    );
    expect(
      (await local.review(thread, finished)).last.data!['memories'],
      isEmpty,
    );
  });

  test('只有不含记忆的包，保留已完成步骤并按原手札日期跨月续查步数', () async {
    final before = await restored.agent.taskSteps(paused);
    final next = (await local.progress(thread, paused))!.next!;
    expect(next.id, before.last.id);
    expect(
      (await local.run(paused, onlyStep: next)).status,
      AgentTaskStatus.succeeded,
    );
    final results = await local.review(thread, paused);
    expect(results[1].data!['memories'], isEmpty);
    final day = results.last.data!;
    expect(day['recordDay'], '2026-02-01');
    expect(((day['metrics'] as Map)['items'] as List).single['steps'], 5137);
    expect((await restored.agent.taskSteps(paused)).take(2), before.take(2));
  });

  test('先恢复不含记忆的包，再补回同一进度的记忆，不覆盖草稿和回执', () async {
    final before = await restored.agent.taskSteps(paused);
    final completed = await restored.agent.taskSteps(finished);
    final memories = CompanionMemoryStore(restored.database);
    expect((await backup.reviewImport(full)).alreadyRestored, isFalse);
    expect(await memories.list(), isEmpty);
    expect((await backup.importFrom(full)).skipped, isFalse);
    final journal = TaskJournal(local, thread, finished);
    final parts = (await journal.availableExcerpts()).keys;
    expect(parts.singleWhere((e) => e.memory).text, memory);
    final copy = (await journal.createDraft(parts)).draft!;
    expect(copy.id, draft.id);
    expect(copy.body, draft.body);
    expect(copy.allowAi, isFalse);
    expect(await restored.agent.taskSteps(finished), completed);
    expect(await restored.agent.taskSteps(paused), before);
    final entry = await restored.save(copy);
    await memories.stop((await memories.list()).single);
    for (final file in [reduced, full]) {
      expect((await backup.importFrom(file)).skipped, isTrue);
    }
    expect((await journal.availableExcerpts()).keys.single.id, 'hill');
    expect((await local.progress(thread, paused))!.next!.id, before.last.id);
    expect((await journal.receipt()).entryId, entry.id);
    expect(await restored.listDrafts(), isEmpty);
  });

  test('恢复后取消，重复包与旧进度的完整包都不能重启任务或补入记忆', () async {
    final next = (await local.progress(thread, paused))!.next!;
    await restored.agent.cancelTask(paused);
    final cancelled = await restored.agent.taskSteps(paused);
    expect((await backup.importFrom(reduced)).skipped, isTrue);
    await expectLater(backup.importFrom(full), throwsA(isA<RecordConflict>()));
    expect(
      (await local.run(paused, onlyStep: next)).status,
      AgentTaskStatus.cancelled,
    );
    expect(await restored.agent.taskSteps(paused), cancelled);
    expect(await CompanionMemoryStore(restored.database).list(), isEmpty);
    expect((await restored.listDrafts()).single.id, draft.id);
  });
}
