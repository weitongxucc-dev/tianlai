import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_editor.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

Future<void> taskDeliveryWalk(
  WidgetTester tester, {
  required DatabaseFactory factory,
  required Directory root,
  bool checkEncoder = false,
}) async {
  const sourceId = 'synthetic-river-note';
  const sourceText = '沿江堤散步时看见一只白鹭。';
  const memoryText = '去看白鹭时带上望远镜。';
  const journalTitle = '整理江堤手札和记忆';
  const lookupTitle = '另查江堤手札';
  const journalInputs = [
    {'tool': 'get_record', 'id': sourceId},
    {'tool': 'list_active_memories', 'query': '白鹭'},
  ];
  const lookupInputs = [
    {'tool': 'search_records', 'query': '江堤'},
  ];

  final dir = (await tester.runAsync(
    () => root.createTemp('task-delivery-reopen-'),
  ))!;
  final dbPath = '${dir.path}/records.sqlite';
  late RecordRepository repo;
  Future<void> open() async {
    repo = await RecordRepository.open(dbPath, factory: factory);
    await repo.agent.recoverInterruptedTasks();
  }

  addTearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });

  final ids = (await tester.runAsync(() async {
    await open();
    await repo.save(
      RecordDraft(
        id: 'seed-river-note',
        scope: 'synthetic-delivery',
        entryId: sourceId,
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 10),
        title: '江堤散步手札',
        body: sourceText,
        allowAi: true,
      ),
    );
    final memories = CompanionMemoryStore(repo.database);
    await memories.confirm(
      await CompanionMemoryStore.sourceOn(repo.database, sourceId),
      memoryText,
    );
    final runtime = AgentRuntime(
      repo,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'journal-plan',
              name: 'create_task',
              arguments: {
                'title': journalTitle,
                'steps': ['读指定手札', '找白鹭相关记忆'],
                'stepInputs': journalInputs,
              },
            ),
            (
              id: 'lookup-plan',
              name: 'create_task',
              arguments: {
                'title': lookupTitle,
                'steps': ['查江堤手札'],
                'stepInputs': lookupInputs,
              },
            ),
          ],
        ),
        (content: '有两项整理，请确认。', toolCalls: const []),
        (content: '已保存这项整理。', toolCalls: const []),
        (content: '已保存另一项整理。', toolCalls: const []),
      ]),
    );
    if (checkEncoder) {
      final hits = await runtime.memorySearch.find(memoryText);
      expect(hits.single.memory.source.id, sourceId);
      expect(hits.single.score, greaterThan(.99));
      debugPrint('TL48 semantic engine ok');
    }
    final thread = await runtime.generalThread();
    final message = await runtime.send(thread.id, '帮我整理江堤散步的手札和记忆，再单独查一遍江堤手札。');
    await runtime.answer(message);
    expect(await runtime.tasks(), isEmpty);
    expect(await repo.listDrafts(), isEmpty);
    final pending = await runtime.toolConfirmations(pendingOnly: true);
    expect(pending.map((p) => p.toolName), ['create_task', 'create_task']);
    expect(pending.every((p) => p.threadId == thread.id), isTrue);
    final lookup = pending.singleWhere((p) => p.taskTitle == lookupTitle);
    final journal = pending.singleWhere((p) => p.taskTitle == journalTitle);
    await runtime.confirmTool(lookup.id);
    expect((await runtime.tasks()).single.title, lookupTitle);
    expect(
      (await runtime.toolConfirmations(pendingOnly: true)).single.id,
      journal.id,
    );
    await runtime.confirmTool(journal.id);
    expect(await runtime.toolConfirmations(pendingOnly: true), isEmpty);
    final receipts = {
      for (final item in await runtime.toolConfirmations())
        item.id: item.resultId!,
    };
    expect(await runtime.tasks(), hasLength(2));
    return (
      thread: thread.id,
      journal: receipts[journal.id]!,
      lookup: receipts[lookup.id]!,
    );
  }))!;

  Future<void> reopen() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await repo.close();
      await open();
    });
  }

  await reopen();
  final firstReceipt = (await tester.runAsync(() async {
    final runner = AgentTaskRunner(repo.agent);
    final progress = (await runner.progress(ids.thread, ids.journal))!;
    await runner.run(ids.journal, onlyStep: progress.next!);
    final first = (await repo.agent.taskSteps(ids.journal)).first;
    expect(first.status, AgentTaskStepStatus.succeeded);
    final interrupted = await repo.agent.claimNextStep(ids.journal);
    expect(interrupted?.position, 1);
    return first;
  }))!;
  await reopen();
  final completedSteps = (await tester.runAsync(() async {
    final runtime = repo.agent;
    expect((await runtime.generalThread()).id, ids.thread);
    final runner = AgentTaskRunner(runtime);
    for (final (id, inputs) in [
      (ids.lookup, lookupInputs),
      (ids.journal, journalInputs),
    ]) {
      final steps = await runtime.taskSteps(id);
      expect(steps.map((step) => jsonDecode(step.inputJson!)), inputs);
      if (id == ids.journal) {
        expect(steps.first, firstReceipt);
        expect(steps.last.status, AgentTaskStepStatus.pending);
      } else {
        expect(steps.single.status, AgentTaskStepStatus.pending);
      }
      expect((await runner.run(id)).status, AgentTaskStatus.succeeded);
    }
    expect((await runtime.taskSteps(ids.journal)).first, firstReceipt);
    final sections = await runner.review(ids.thread, ids.journal);
    expect(sections.first.sources.single.id, sourceId);
    expect(TaskJournal.excerpts(sections).map((part) => part.text), [
      sourceText,
      memoryText,
    ]);
    expect(
      (await runner.review(ids.thread, ids.lookup)).single.sources.single.id,
      sourceId,
    );
    return runtime.taskSteps(ids.journal);
  }))!;

  Future<void> waitFor(Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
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
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<Finder> openResults() async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AgentWorkbenchScreen(runtime: repo.agent),
      ),
    );
    await tap(find.text('查看整理结果'));
    final tile = find.byKey(PageStorageKey('lookup:${ids.journal}'));
    await waitFor(tile);
    if (!tester.widget<ExpansionTile>(tile).initiallyExpanded) {
      await tap(find.descendant(of: tile, matching: find.text(journalTitle)));
    }
    return tile;
  }

  // A fresh app instance opens the saved result and only copies chosen parts.
  await reopen();
  final tile = await openResults();
  final select = find.descendant(of: tile, matching: find.text('选入手札'));
  await tap(select);
  await tap(find.widgetWithText(CheckboxListTile, sourceText));
  await tap(find.widgetWithText(CheckboxListTile, memoryText));
  await tap(find.text('生成草稿（2）'));
  await waitFor(find.byType(RecordEditor));
  final drafts = (await tester.runAsync(repo.listDrafts))!;
  final chosen = drafts.single;
  expect(chosen.body, contains(sourceText));
  expect(chosen.body, contains(memoryText));
  expect(chosen.entryId, isNot(sourceId));
  expect(chosen.allowAi, isFalse);
  await tap(find.byTooltip('保存记录'));
  final savedAction = find.descendant(of: tile, matching: find.text('打开手札'));
  await waitFor(savedAction);

  await reopen();
  final reopenedTile = await openResults();
  await tap(find.descendant(of: reopenedTile, matching: find.text('打开手札')));
  final detail = find.byType(RecordDetail);
  await waitFor(detail);
  expect(tester.widget<RecordDetail>(detail).entryId, chosen.entryId);
  await tester.runAsync(() async {
    final runtime = repo.agent;
    final runner = AgentTaskRunner(runtime);
    final stored = await repo.get(chosen.entryId);
    expect(stored.body, chosen.body);
    expect((await repo.get(sourceId)).body, sourceText);
    expect(await repo.listDrafts(), isEmpty);
    final all = await repo.database.query('entries', columns: ['id']);
    expect(
      all.map((entry) => entry['id']),
      unorderedEquals([sourceId, chosen.entryId]),
    );
    expect(
      (await runner.completedLookups(ids.thread)).map((lookup) => lookup.id),
      unorderedEquals([ids.lookup, ids.journal]),
    );
    await runner.run(ids.journal);
    expect(await runtime.taskSteps(ids.journal), completedSteps);
    expect(await runtime.tasks(), hasLength(2));
  });
  await tester.pumpWidget(const SizedBox());
}
