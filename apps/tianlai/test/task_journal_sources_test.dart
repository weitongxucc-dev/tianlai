import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/agent/task_output_actions.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_editor.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  const shared = '岸边的长椅刷成了蓝色。';
  const separate = '岸边的备用路线经过北桥。';
  late RecordRepository repo;
  late CompanionMemoryStore memories;
  late AgentTaskRunner runner;
  late TaskJournal journal;
  late String threadId;
  late String taskId;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('task-materials-');
    addTearDown(() => directory.delete(recursive: true));
    repo = await RecordRepository.open(
      '${directory.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    for (final (id, title, body, day) in [
      ('bank', '河滩手札', shared, 10),
      ('map', '路线说明', '沿河出行的合成资料。', 11),
    ]) {
      await repo.save(
        RecordDraft(
          id: 'seed-$id',
          scope: 'synthetic-journal',
          entryId: id,
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 12, day),
          title: title,
          body: body,
          allowAi: true,
        ),
      );
    }
    memories = CompanionMemoryStore(repo.database);
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'map');
    await memories.confirm(source, shared);
    await memories.confirm(source, separate);
    final agent = repo.agent;
    threadId = (await agent.generalThread()).id;
    taskId = await agent.createTask(
      threadId: threadId,
      title: '整理河滩记录',
      steps: ['查找手札', '读取手札', '查岸边记忆'],
      stepInputs: [
        {'tool': 'search_records', 'query': '长椅'},
        {'tool': 'get_record', 'id': 'bank'},
        {'tool': 'list_active_memories', 'query': '岸边'},
      ],
    );
    runner = AgentTaskRunner(agent);
    expect((await runner.run(taskId)).status, AgentTaskStatus.succeeded);
    journal = TaskJournal(runner, threadId, taskId);
  });

  testWidgets('重复手札和记忆只勾选一次，保留两个出处并可编辑保存和打开原成果', (tester) async {
    final sections = (await tester.runAsync(
      () => runner.review(threadId, taskId),
    ))!;
    expect(sections.take(2).map((section) => section.sources.single.id), [
      'bank',
      'bank',
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: TaskOutputActions(
            runner: runner,
            threadId: threadId,
            taskId: taskId,
            sections: sections,
          ),
        ),
      ),
    );

    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 70 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(finder, findsOneWidget);
    }

    Future<void> tap(Finder finder) async {
      await waitFor(finder);
      await tester.ensureVisible(finder);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 350));
    }

    await tap(find.text('选入手札'));
    final merged = find.widgetWithText(CheckboxListTile, shared);
    await waitFor(merged);
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    expect(merged, findsOneWidget);
    expect(
      find.descendant(of: merged, matching: find.textContaining('手札 《河滩手札》')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: merged, matching: find.textContaining('记忆来自 《路线说明》')),
      findsOneWidget,
    );
    await tap(merged);
    await tap(find.text('生成草稿（1）'));
    final body = find.byKey(const Key('record-body'));
    await waitFor(body);
    expect(find.byType(RecordEditor), findsOneWidget);
    final draft = (await tester.runAsync(repo.listDrafts))!.single;
    expect(draft.body, startsWith('手札摘录'));
    expect(RegExp(RegExp.escape(shared)).allMatches(draft.body), hasLength(1));
    expect(draft.body, contains('出处 · 手札 《河滩手札》 · 2026-12-10'));
    expect(draft.body, contains('记忆来自 《路线说明》 · 2026-12-11'));
    expect(draft.body, isNot(contains(separate)));
    expect(draft.allowAi, isFalse);
    final edited = '${draft.body}\n\n下次带相机。';
    await tester.enterText(body, edited);
    await tap(find.byTooltip('保存记录'));
    await tap(find.text('打开手札'));
    final detail = find.byType(RecordDetail);
    await waitFor(detail);
    expect(tester.widget<RecordDetail>(detail).entryId, draft.entryId);
    expect(
      (await tester.runAsync(() => repo.get(draft.entryId)))!.body,
      edited,
    );
    expect(await tester.runAsync(repo.listDrafts), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('合并后的任一出处失效会拒绝旧选择，已有草稿继续恢复原文', () async {
    final available = await journal.availableExcerpts();
    final group = TaskJournal.group(
      available.keys,
    ).singleWhere((parts) => parts.first.text == shared);
    final stale = group.singleWhere((part) => part.memory);
    await memories.stop(
      (await memories.list()).singleWhere((m) => m.id == stale.id),
    );
    await expectLater(
      journal.createDraft(group),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repo.listDrafts(), isEmpty);
    final fresh = await journal.availableExcerpts();
    final note = fresh.keys.singleWhere((part) => part.text == separate);
    final draft = (await journal.createDraft([note])).draft!;
    expect(draft.body, startsWith('记忆摘录'));
    final legacy = draft.withContent(
      title: '原有草稿',
      body: '之前写下的草稿正文。',
      forXiaotong: false,
      allowAi: false,
      occurredAt: draft.occurredAt,
    );
    await repo.saveDraft(legacy);
    await memories.stop(
      (await memories.list()).singleWhere((m) => m.id == note.id),
    );
    final recovered = (await journal.createDraft([note])).draft!;
    expect(recovered.id, legacy.id);
    expect(recovered.body, legacy.body);
    expect(await repo.listDrafts(), hasLength(1));
  });
}
