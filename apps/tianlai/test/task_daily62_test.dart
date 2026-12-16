import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  const source = '周末去植物园。\n待办：带花盆\n待办：借相机\n待办：查路线';
  const edited = '带两个小花盆';
  const custom = '准备遮阳帽';
  late RecordRepository repo;
  late TaskJournal journal;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('task-daily62-');
    addTearDown(() => dir.delete(recursive: true));
    Future<RecordRepository> open() => RecordRepository.open(
      '${dir.path}/test.db',
      factory: databaseFactoryFfiNoIsolate,
    );
    repo = await open();
    addTearDown(() => repo.close());
    await repo.save(
      RecordDraft(
        id: 'plant-draft',
        scope: 'new',
        kind: DraftKind.create,
        entryId: 'plant',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2025, 12, 31),
        title: '出游准备',
        body: source,
        allowAi: true,
      ),
    );
    final thread = (await repo.agent.generalThread()).id;
    final task = await repo.agent.createTask(
      title: '整理出游准备',
      threadId: thread,
      steps: ['找手札', '查照片'],
      stepInputs: [
        {'tool': 'search_records', 'query': '出游准备'},
        {'tool': 'search_album_photos', 'fromStep': 1},
      ],
    );
    final runner = AgentTaskRunner(repo.agent);
    await runner.run(task);
    journal = TaskJournal(runner, thread, task);
    final materials = TaskJournal.excerpts(await runner.review(thread, task));
    expect(
      await journal.saveActions(materials, [
        (original: '带花盆', title: edited),
        (original: custom, title: custom),
        (original: '借相机', title: '借相机'),
      ]),
      3,
    );
    final followUps = FollowUpStore(repo.agent);
    await followUps.finish(
      (await followUps.active()).singleWhere((f) => f.task.title == '借相机'),
      done: false,
    );
    await repo.database.update(
      'agent_tasks',
      {'updated_at': DateTime(2025, 12, 31).millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [task],
    );
    await repo.close();
    repo = await open();
    journal = TaskJournal(AgentTaskRunner(repo.agent), thread, task);
  });

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(finder, findsOneWidget);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await waitFor(tester, finder);
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> openChecklist(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AgentWorkbenchScreen(runtime: repo.agent),
      ),
    );
    await tap(tester, find.text('查看整理结果'));
    await tap(tester, find.text('整理摘要和待办'));
    await tap(tester, find.byType(CheckboxListTile));
    await tap(tester, find.text('整理所选素材（1）'));
    await waitFor(tester, find.byKey(const Key('delivery-summary')));
    await tester.pumpAndSettle();
    await waitFor(tester, find.text('本机待办 · 已取消'));
    await waitFor(tester, find.text(edited));
    expect(find.text(custom), findsOneWidget);
  }

  testWidgets('跨日重开整理结果，手札保留已改名和自己补的待办，已取消的事项不再列为待办', (tester) async {
    await openChecklist(tester);
    await tap(tester, find.text('保存摘要与行动清单到手札'));
    await waitFor(tester, find.byKey(const Key('record-body')));
    final draft = (await tester.runAsync(repo.listDrafts))!.single;
    final list = draft.body.split('手札摘录').first;
    expect(list, contains('□ $edited'));
    expect(list, contains('□ $custom'));
    expect(list, contains('□ 查路线'));
    expect(list, isNot(contains('□ 带花盆')));
    expect(list, isNot(contains('□ 借相机')));
    expect(draft.body, contains(source));
    await tap(tester, find.byTooltip('保存记录'));
    await waitFor(tester, find.text('打开已有手札'));
    expect((await tester.runAsync(journal.receipt))!.entryId, draft.entryId);
    expect(await tester.runAsync(journal.savedActions), hasLength(3));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('整理途中其他页面完成待办，先保留编辑再按更新后的清单重试', (tester) async {
    await openChecklist(tester);
    const note = '这次只带小件。';
    final summary = find.byKey(const Key('delivery-summary'));
    await tester.enterText(summary, note);
    await tester.runAsync(() async {
      final followUps = FollowUpStore(repo.agent);
      final item = (await followUps.active()).singleWhere(
        (f) => f.task.title == custom,
      );
      await followUps.finish(item, done: true);
    });
    final save = find.text('保存摘要与行动清单到手札');
    await tap(tester, save);
    await waitFor(tester, find.textContaining('待办有变化'));
    expect(await tester.runAsync(repo.listDrafts), isEmpty);
    expect(tester.widget<TextField>(summary).controller!.text, note);
    await waitFor(tester, find.text('本机待办 · 已完成'));
    await tap(tester, save);
    await waitFor(tester, find.byKey(const Key('record-body')));
    final draft = (await tester.runAsync(repo.listDrafts))!.single;
    expect(draft.body, contains(note));
    expect(draft.body, contains('□ $edited'));
    expect(draft.body, isNot(contains(custom)));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
