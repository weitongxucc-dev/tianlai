import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_results.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_loop_journal.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

AgentProviderResponse _call(String name, Map<String, Object?> args) =>
    (content: null, toolCalls: [(id: 'decision', name: name, arguments: args)]);

void main() {
  sqfliteFfiInit();
  testWidgets('确认计划后中断重开，核对回答重复保存只写一次，离线重进整理结果能打开原件', (tester) async {
    const goal = '核对看荷花那天走了多少步';
    const title = '沿湖散步小记';
    final day = DateTime(2026, 7, 21);
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('delivery65-'),
    ))!;
    late RecordRepository repo;
    Future<void> open() async {
      repo = await RecordRepository.open(
        '${dir.path}/db',
        factory: databaseFactoryFfiNoIsolate,
      );
      await repo.agent.recoverInterruptedTasks();
    }

    addTearDown(() async {
      await repo.close();
      await dir.delete(recursive: true);
    });
    await tester.runAsync(() async {
      await open();
      await repo.save(
        RecordDraft(
          id: 'seed-lotus',
          scope: 'day',
          entryId: 'lotus',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: day,
          title: '赏荷',
          body: '清早到湖畔看荷花。',
          allowAi: true,
        ),
      );
      await LifeStore.of(repo).saveSteps(day, 6250);
      final runtime = AgentRuntime(
        repo,
        provider: FakeAgentProvider([
          _call('create_task', {
            'title': goal,
            'steps': ['找手札', '查步数'],
            'stepInputs': [
              {'tool': 'search_records', 'query': '荷花'},
              {'tool': 'query_life_metrics', 'fromStep': 1},
            ],
          }),
        ]),
      );
      final thread = (await runtime.generalThread()).id;
      await runtime.answer(await runtime.send(thread, goal));
      final plan = (await runtime.toolConfirmations(pendingOnly: true)).single;
      final task = await runtime.confirmLocalPlan(
        (await TaskReadPreview.load(repo.database, plan))!,
      );
      final runner = AgentTaskRunner(runtime);
      await runner.run(
        task,
        onlyStep: (await runner.progress(thread, task))!.next!,
      );
      expect((await runtime.claimNextStep(task))!.position, 1);
      await repo.close();
      await open();
      final resumed = AgentTaskRunner(repo.agent);
      await resumed.run(
        task,
        onlyStep: (await resumed.progress(thread, task))!.next!,
      );
      final session = await TaskLoop.open(
        AgentRuntime(
          repo,
          provider: FakeAgentProvider([
            _call('decide_task_loop', {
              'action': 'finish',
              'text': '看荷花那天走了 6250 步。',
              'citations': [
                {'step': 1, 'item': 1},
                {'step': 2, 'item': 1},
              ],
            }),
            _call('review_task_answer', {
              'checks': [
                {
                  'goal': '核对步数',
                  'verdict': 'supported',
                  'gap': '',
                  'evidence': [1, 2],
                },
              ],
            }),
          ]),
        ),
        thread,
        task,
      );
      final result = await session.run(goal);
      expect(result.stop, LoopStop.answered);
      final journal = TaskLoopJournal(session, result, goal);
      final receipts = await Future.wait([
        for (var i = 0; i < 2; i++) journal.confirm(isCurrent: () => true),
      ]);
      final draft = (await repo.listDrafts()).single;
      expect(
        receipts.map((r) => r.draft!.entryId),
        everyElement(draft.entryId),
      );
      await repo.saveDraft(
        draft.withContent(
          title: title,
          body: draft.body,
          occurredAt: day,
          forXiaotong: false,
          allowAi: false,
        ),
      );
      await repo.close();
      await open();
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final boundary = GlobalKey();
    final captures = Platform.environment['TL027_CAPTURES'];
    if (captures != null) {
      await tester.runAsync(() async {
        await (FontLoader(
          'MiSans',
        )..addFont(rootBundle.load('assets/fonts/MiSansVF.ttf'))).load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }

    Future<void> capture(String name) async {
      if (captures == null) return;
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage();
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(captures).create(recursive: true);
          await File(
            '$captures/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }

    Future<void> showResults() async {
      final runner = AgentTaskRunner(repo.agent);
      final thread = (await tester.runAsync(repo.agent.generalThread))!.id;
      final lookups = (await tester.runAsync(
        () => runner.completedLookups(thread),
      ))!;
      expect(lookups, hasLength(1));
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: Scaffold(
              body: TaskResultsSheet(
                runner: runner,
                threadId: thread,
                lookups: lookups,
                openSource: (_, _, _) async {},
              ),
            ),
          ),
        ),
      );
    }

    Future<void> waitFor(Finder target) async {
      for (var i = 0; i < 80 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(target, findsOneWidget);
      await tester.pumpAndSettle();
    }

    await showResults();
    await waitFor(find.text('选入手札'));
    final link = find.textContaining(title);
    await waitFor(link);
    expect(find.text('继续写核对手札 · $title'), findsOneWidget);
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await capture('draft');
    await tester.tap(link);
    await waitFor(find.byKey(const Key('record-body')));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('record-body')))
          .controller!
          .text,
      contains('6250'),
    );
    final draft = (await tester.runAsync(repo.listDrafts))!.single;
    await tester.tap(find.byTooltip('保存记录'));
    await waitFor(find.text('选入手札'));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      expect(await repo.listDrafts(), isEmpty);
      expect((await repo.get(draft.entryId)).title, title);
      await repo.close();
      await open();
    });
    await showResults();
    await waitFor(link);
    expect(find.text('打开核对手札 · $title'), findsOneWidget);
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await capture('saved');
    await tester.tap(link);
    final detail = find.byType(RecordDetail);
    await waitFor(detail);
    expect(tester.widget<RecordDetail>(detail).entryId, draft.entryId);
    await tester.pumpWidget(const SizedBox());
  });
}
