import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_loop_journal.dart';
import 'package:tianlai/agent/task_loop_screen.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

const _goal = '赏花那天走了多少步？';
const _quote = '早上去看了绣球花。';
const _answer = '赏花那天走了 6217 步。';

AgentProviderResponse _tool(String name, Map<String, Object?> args) =>
    (content: null, toolCalls: [(id: 'decision', name: name, arguments: args)]);

FakeAgentProvider _provider({bool partial = false}) => FakeAgentProvider([
  _tool('decide_task_loop', {'action': 'next', 'text': '', 'citations': []}),
  _tool('decide_task_loop', {
    'action': partial ? 'partial' : 'finish',
    'text': _answer,
    'citations': [
      {'step': 1, 'item': 1},
      {'step': 2, 'item': 1},
    ],
  }),
  _tool('review_task_answer', {
    'checks': [
      {
        'goal': '核对步数',
        'verdict': 'supported',
        'gap': '',
        'evidence': [1, 2],
      },
    ],
  }),
]);

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late String thread, task;
  final day = DateTime(2026, 6, 4);
  Future<TaskLoop> open({bool partial = false}) => TaskLoop.open(
    AgentRuntime(repo, provider: _provider(partial: partial)),
    thread,
    task,
  );
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('loop-journal-');
    addTearDown(() => dir.delete(recursive: true));
    repo = await RecordRepository.open(
      '${dir.path}/journal.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    await repo.save(
      RecordDraft(
        id: 'flower-entry',
        scope: 'test:flower',
        kind: DraftKind.create,
        entryId: 'flower',
        targetId: null,
        baseRevision: null,
        occurredAt: day,
        title: '赏花',
        body: _quote,
        allowAi: true,
      ),
    );
    await LifeStore.of(repo).saveSteps(day, 6217);
    thread = (await repo.agent.generalThread()).id;
    task = await repo.agent.createTask(
      title: '核对赏花当天步数',
      threadId: thread,
      steps: ['找手札', '查步数'],
      stepInputs: [
        {'tool': 'search_records', 'query': '赏花'},
        {'tool': 'query_life_metrics', 'fromStep': 1},
      ],
    );
  });

  Future<TaskLoopJournal> checked() async {
    final loop = await open();
    final result = await loop.run(_goal);
    expect(result.stop, LoopStop.answered);
    return TaskLoopJournal(loop, result, _goal);
  }

  test('重复确认只保留一个草稿，继续编辑及正式保存后不恢复原内容', () async {
    final journal = await checked();
    expect((await journal.preview()).draft, isNull);
    expect(await repo.listDrafts(), isEmpty);
    final both = await Future.wait([
      for (var i = 0; i < 2; i++) journal.confirm(isCurrent: () => true),
    ]);
    final draft = (await repo.listDrafts()).single;
    expect(both.map((r) => r.draft!.entryId), everyElement(draft.entryId));
    expect(draft.title, _goal);
    expect(draft.body, contains(_answer));
    expect(draft.body, contains(_quote));
    expect(draft.body, contains('步数 6217 步'));
    expect(draft.body, isNot(contains('query_life_metrics')));
    expect(draft.allowAi, isFalse);
    expect(draft.forXiaotong, isFalse);
    final edited = draft.withContent(
      title: '花开那天',
      body: '自己改过的内容',
      occurredAt: day,
      allowAi: false,
      forXiaotong: false,
    );
    await repo.saveDraft(edited);
    expect(
      (await journal.confirm(isCurrent: () => true)).draft!.body,
      edited.body,
    );
    final saved = await repo.save(edited);
    expect((await journal.preview()).entryId, saved.id);
    expect(await repo.listDrafts(), isEmpty);
  });

  test('预览后修改步数、离开页面或伪造回答都不能落盘', () async {
    final journal = await checked();
    await journal.preview();
    final denied = throwsA(isA<RecordConflict>());
    await expectLater(journal.confirm(isCurrent: () => false), denied);
    final forged = TaskLoopJournal(journal.session, (
      stop: LoopStop.answered,
      text: '不属于这次核对的文本',
      citations: journal.result.citations,
    ), _goal);
    await expectLater(forged.confirm(isCurrent: () => true), denied);
    await LifeStore.of(repo).saveSteps(day, 7812);
    await expectLater(journal.confirm(isCurrent: () => true), denied);
    expect(await repo.listDrafts(), isEmpty);
  });

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(finder, findsOneWidget);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label);
    await waitFor(tester, button);
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
  }

  Future<void> start(WidgetTester tester, {bool partial = false}) async {
    final loop = await tester.runAsync(() => open(partial: partial));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: TaskLoopScreen(session: loop!, title: _goal),
      ),
    );
    await tap(tester, '同意并开始');
  }

  testWidgets('取消不写，亲自确认后进入原有手札编辑页', (tester) async {
    await start(tester);
    await tap(tester, '写成手札');
    await tap(tester, '取消');
    await tester.pumpAndSettle();
    expect(await tester.runAsync(repo.listDrafts), isEmpty);
    await tap(tester, '写成手札');
    await tap(tester, '保存草稿并编辑');
    await waitFor(tester, find.byKey(const Key('record-body')));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('record-title')))
          .controller!
          .text,
      _goal,
    );
    final body = tester
        .widget<TextField>(find.byKey(const Key('record-body')))
        .controller!
        .text;
    expect(body, contains(_answer));
    expect(body, contains(_quote));
    expect((await tester.runAsync(repo.listDrafts))!.single.body, body);
  });

  testWidgets('确认弹窗期间手札撤权，不能创建草稿', (tester) async {
    await start(tester);
    await tap(tester, '写成手札');
    await waitFor(tester, find.text('保存草稿并编辑'));
    await tester.runAsync(
      () => repo.database.update(
        'entries',
        {'allow_ai': 0},
        where: 'id = ?',
        whereArgs: ['flower'],
      ),
    );
    await tap(tester, '保存草稿并编辑');
    await waitFor(tester, find.textContaining('重新核对'));
    expect(find.byKey(const Key('record-body')), findsNothing);
    expect(await tester.runAsync(repo.listDrafts), isEmpty);
  });

  testWidgets('有引文但还没核对完整时不露出手札入口', (tester) async {
    await start(tester, partial: true);
    await waitFor(tester, find.text('还有些信息没查清'));
    expect(find.text('写成手札'), findsNothing);
  });
}
