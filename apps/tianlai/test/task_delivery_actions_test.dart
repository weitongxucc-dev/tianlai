import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/agent/task_revision.dart';
import 'package:tianlai/agent/task_output_actions.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();

  testWidgets('勾选素材后编辑摘要和行动，确认写入并重开同一待办和手札', (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('delivery-actions-'),
    ))!;
    addTearDown(() => directory.delete(recursive: true));
    const sourceText = '读书会选了《河岸》作为下次讨论材料。\n待办：准备两份讨论提纲\n已完成：借书';
    final fixture = (await tester.runAsync(() async {
      final repo = await RecordRepository.open(
        '${directory.path}/records.sqlite',
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(repo.close);
      await repo.save(
        RecordDraft(
          id: 'seed-book',
          scope: 'synthetic',
          entryId: 'book',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 12, 1),
          title: '读书会记录',
          body: sourceText,
          allowAi: true,
        ),
      );
      final thread = (await repo.agent.generalThread()).id;
      final task = await repo.agent.createTask(
        title: '整理读书会',
        threadId: thread,
        steps: ['找读书会手札', '当天照片'],
        stepInputs: [
          {'tool': 'search_records', 'query': '读书会'},
          {'tool': 'search_album_photos', 'fromStep': 1},
        ],
      );
      final runner = AgentTaskRunner(repo.agent);
      await runner.run(
        task,
        onlyStep: (await runner.progress(thread, task))!.next,
      );
      final first = (await repo.agent.taskSteps(task)).first;
      final plan = await TaskRevision.load(repo.agent, thread, task);
      final edit = await (await plan.initial()).put(0, {
        'tool': 'list_active_memories',
        'fromStep': 1,
      });
      await plan.save(edit);
      await runner.run(task);
      expect((await repo.agent.taskSteps(task)).first, first);
      expect(
        (await runner.review(thread, task)).last.data?['tool'],
        'list_active_memories',
      );
      return (repo: repo, thread: thread, task: task);
    }))!;
    final repo = fixture.repo;
    final runner = AgentTaskRunner(repo.agent);
    final store = FollowUpStore(repo.agent);
    final journal = TaskJournal(runner, fixture.thread, fixture.task);
    final sections = (await tester.runAsync(
      () => runner.review(fixture.thread, fixture.task),
    ))!;
    tester.view.physicalSize = const Size(440, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final screenshot = Platform.environment['TIANLAI_TASK_DELIVERY_SCREENSHOT'];
    if (screenshot != null) {
      await tester.runAsync(() async {
        for (final (family, asset) in [
          ('MiSans', 'assets/fonts/MiSansVF.ttf'),
          ('Noto Sans SC', 'assets/fonts/notosanssc.ttf'),
          ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        ]) {
          await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
        }
      });
    }
    final frame = GlobalKey();
    Future<void> show() async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: Scaffold(
              body: TaskOutputActions(
                runner: runner,
                threadId: fixture.thread,
                taskId: fixture.task,
                sections: sections,
              ),
            ),
          ),
        ),
      );
    }

    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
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

    await show();
    await tap(find.text('整理摘要和待办'));
    await tap(find.byType(CheckboxListTile));
    await tap(find.text('整理所选素材（1）'));
    final summary = find.byKey(const Key('delivery-summary'));
    await waitFor(summary);
    expect(
      tester.widget<TextField>(summary).controller!.text,
      contains('《河岸》'),
    );
    final action = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == '行动项',
    );
    expect(tester.widget<TextField>(action).controller!.text, '准备两份讨论提纲');
    await tester.enterText(summary, '下次读书会讨论《河岸》，重点交流人物选择。');
    await tester.enterText(action, '准备两份《河岸》讨论提纲');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 250));
    await tap(find.byType(Checkbox));
    if (screenshot != null) {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() async {
        final boundary =
            frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File(screenshot).writeAsBytes(png.buffer.asUint8List());
        image.dispose();
      });
    }
    await tap(find.text('加入所选待办'));
    await tap(find.text('取消'));
    expect(await tester.runAsync(store.active), isEmpty);
    await tap(find.text('加入所选待办'));
    await tap(find.text('保存这些待办'));
    await waitFor(find.text('本机待办 · 待跟进'));
    final todo = (await tester.runAsync(store.active))!.single;
    expect(todo.task.title, '准备两份《河岸》讨论提纲');
    expect(todo.at, isNull);
    expect(todo.remind, isFalse);

    await tap(find.text('保存摘要与行动清单到手札'));
    final editor = find.byKey(const Key('record-body'));
    await waitFor(editor);
    final draft = (await tester.runAsync(repo.listDrafts))!.single;
    expect(draft.body, contains('下次读书会讨论《河岸》，重点交流人物选择。'));
    expect(draft.body, contains('行动清单\n\n□ 准备两份《河岸》讨论提纲'));
    expect(draft.body, contains('《读书会记录》'));
    await tap(find.byTooltip('保存记录'));
    await waitFor(summary);
    await tester.pageBack();
    await waitFor(find.text('查看本机待办'));

    await tester.pumpWidget(const SizedBox());
    await show();
    await waitFor(find.text('准备两份《河岸》讨论提纲 · 待跟进'));
    await waitFor(find.text('打开手札'));
    final added = await tester.runAsync(
      () => journal.saveActions(TaskJournal.excerpts(sections), [
        (original: '准备两份讨论提纲', title: '重复时改成别的标题'),
      ]),
    );
    expect(added, 0);
    expect((await tester.runAsync(store.active))!.single.task.id, todo.task.id);
    expect((await tester.runAsync(journal.receipt))!.entryId, draft.entryId);
    await tester.pumpWidget(const SizedBox());
  });
}
