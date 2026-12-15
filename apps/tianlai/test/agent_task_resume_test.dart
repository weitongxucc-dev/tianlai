import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repo;
  late String id;
  late AgentTaskStep completed;

  Future<void> open() async {
    repo = await RecordRepository.open(
      path.join(directory.path, 'resume.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    await repo.agent.recoverInterruptedTasks();
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('resume-plan-');
    addTearDown(() => directory.delete(recursive: true));
    await open();
    addTearDown(() => repo.close());
    final agent = repo.agent;
    final thread = await agent.generalThread();
    id = await agent.createTask(
      title: '整理旅途回忆',
      threadId: thread.id,
      steps: ['查照片', '读旅行手札', '查相关记忆'],
      stepInputs: [
        {'tool': 'search_album_photos'},
        {'tool': 'get_record', 'id': 'trip'},
        {'tool': 'list_active_memories'},
      ],
    );
    final first = (await agent.claimNextStep(id))!;
    await agent.completeStep(first, resultJson: '{"photos":["合成的旧照片"]}');
    expect((await agent.task(id)).currentStep, 1);
    // Only the earlier day's clock and first read result are synthetic.
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final stamp = yesterday.millisecondsSinceEpoch;
    await repo.database.update(
      'agent_tasks',
      {'created_at': stamp, 'updated_at': stamp},
      where: 'id = ?',
      whereArgs: [id],
    );
    await repo.database.update(
      'agent_task_steps',
      {'updated_at': stamp},
      where: 'task_id = ?',
      whereArgs: [id],
    );
    completed = (await agent.taskSteps(id)).first;
  });

  Future<void> restoreRecord() => repo.save(
    RecordDraft(
      id: 'trip-draft',
      scope: 'resume-task',
      entryId: 'trip',
      kind: DraftKind.create,
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime(2026, 2, 1),
      title: '海边',
      body: '一起去看了海',
      allowAi: true,
    ),
  );

  Future<void> waitFor(
    WidgetTester tester,
    Finder ready, {
    bool absent = false,
  }) async {
    for (var i = 0; i < 20 && ready.evaluate().isEmpty != absent; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(ready, absent ? findsNothing : findsOneWidget);
    await tester.pumpAndSettle();
  }

  Future<void> reopen(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await repo.close();
      await open();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AgentWorkbenchScreen(runtime: repo.agent),
      ),
    );
    await waitFor(tester, find.byKey(const Key('agent-offline-status')));
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label).hitTestable();
    expect(button, findsOneWidget);
    await tester.tap(button);
    await waitFor(tester, find.text(label), absent: true);
  }

  testWidgets('隔天重进长对话直接继续，失败再重开只重试未完成部分', (tester) async {
    final thread = await repo.agent.generalThread();
    for (var i = 0; i < 8; i++) {
      await repo.agent.answerLocally(
        await repo.agent.send(thread.id, '聊聊旅途 $i'),
      );
    }
    // Older saves kept the cursor on the last completed step.
    await repo.database.update(
      'agent_tasks',
      {'current_step': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    await reopen(tester);
    expect(find.textContaining('第 2 步').hitTestable(), findsOneWidget);
    expect(
      find.textContaining('已完成 1/3 步 · 下一步：读旅行手札').hitTestable(),
      findsOneWidget,
    );
    expect(find.textContaining('合成的旧照片'), findsNothing);
    await tap(tester, '继续');
    expect((await repo.agent.task(id)).status, AgentTaskStatus.failed);
    expect(
      (await repo.agent.taskSteps(id)).last.status,
      AgentTaskStepStatus.pending,
    );
    await tester.pumpWidget(const SizedBox());
    await restoreRecord();
    await reopen(tester);
    expect(find.textContaining('这一步：读旅行手札'), findsOneWidget);
    await tap(tester, '重试');
    await waitFor(tester, find.text('海边'));
    expect(find.text('整理结果'), findsOneWidget);
    expect(find.text('一起去看了海'), findsOneWidget);
    final steps = await repo.agent.taskSteps(id);
    expect(steps.first, completed);
    expect(steps[1].resultJson, contains('一起去看了海'));
    expect(steps.last.status, AgentTaskStepStatus.succeeded);
    await reopen(tester);
    expect(find.byKey(ValueKey('agent-task:$id')), findsNothing);
  });

  testWidgets('整理结果跨天可查看和回到原文，修订后只看新内容，撤权后保留其他步骤', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await restoreRecord();
    final runner = AgentTaskRunner(repo.agent);
    await runner.run(id);
    final before = await repo.agent.taskSteps(id);
    expect(await runner.review('other-thread', id), isEmpty);
    await reopen(tester);
    await tester.tap(find.text('查看整理结果'));
    await waitFor(tester, find.text('一起去看了海'));
    expect(find.text('没有找到相关照片。'), findsOneWidget);
    expect(find.textContaining('合成的旧照片'), findsNothing);
    expect(find.text('没有找到已确认的相关记忆。'), findsOneWidget);
    await tester.tap(find.text('海边'));
    await waitFor(tester, find.byType(RecordDetail));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('整理结果'), findsOneWidget);
    Future<void> edit(int base, bool allowed) async {
      await tester.runAsync(
        () => repo.save(
          RecordDraft(
            id: 'trip-edit-$base',
            scope: 'resume-task',
            entryId: 'trip',
            kind: DraftKind.edit,
            targetId: 'trip',
            baseRevision: base,
            occurredAt: DateTime(2026, 2, 1),
            title: '海边',
            body: '傍晚一起去看了海',
            allowAi: allowed,
          ),
        ),
      );
      await tester.pump();
    }

    await edit(1, true);
    await waitFor(tester, find.text('傍晚一起去看了海'));
    expect(find.text('一起去看了海'), findsNothing);
    await edit(2, false);
    await waitFor(tester, find.text('这一步的资料现在无法查看。'));
    expect(find.text('傍晚一起去看了海'), findsNothing);
    expect(find.text('没有找到相关照片。'), findsOneWidget);
    expect(await repo.agent.taskSteps(id), before);
    await tester.pumpWidget(const SizedBox());
  });

  test('单步执行只接着做选定的一步，过期按钮不能推进，回看不复用撤权内容', () async {
    await restoreRecord();
    final runtime = repo.agent;
    final thread = await runtime.generalThread();
    final runner = AgentTaskRunner(runtime);
    await runtime.pauseTask(id);
    expect(await runner.progress('other-thread', id), isNull);
    final before = (await runner.progress(thread.id, id))!;
    expect(before.steps.last.result, isNull);
    expect(before.next!.status, AgentTaskStatus.paused);
    final pending = await runner.run(id, onlyStep: before.next!);
    expect(pending.status, AgentTaskStatus.pending);
    final after = (await runner.progress(thread.id, id))!;
    expect(after.steps[1].result!.sources.single.body, '一起去看了海');
    final unchanged = await runtime.taskSteps(id);
    expect(unchanged.first, completed);
    expect(unchanged.last.status, AgentTaskStepStatus.pending);
    await runner.run(id, onlyStep: before.next!);
    expect(await runtime.taskSteps(id), unchanged);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['trip'],
    );
    final withdrawn = (await runner.progress(thread.id, id))!;
    expect(withdrawn.steps[1].result!.sources, isEmpty);
    expect(withdrawn.steps[1].result!.data, isNull);
    expect(await runtime.taskSteps(id), unchanged);
    await runtime.cancelTask(id);
    expect(await runner.progress(thread.id, id), isNull);
    expect(
      (await runner.run(id, onlyStep: after.next!)).status,
      AgentTaskStatus.cancelled,
    );
  });

  test('失败后只重试当前一步，旧重试操作不会越过失败步骤', () async {
    final runner = AgentTaskRunner(repo.agent);
    final thread = await repo.agent.generalThread();
    final first = (await runner.progress(thread.id, id))!.next!;
    expect(
      (await runner.run(id, onlyStep: first)).status,
      AgentTaskStatus.failed,
    );
    final retry = (await runner.progress(thread.id, id))!.next!;
    await runner.run(id, onlyStep: retry, retryFailed: true);
    final failedAgain = await repo.agent.taskSteps(id);
    await restoreRecord();
    await runner.run(id, onlyStep: retry, retryFailed: true);
    expect(await repo.agent.taskSteps(id), failedAgain);
    final next = (await runner.progress(thread.id, id))!.next!;
    await runner.run(id, onlyStep: next, retryFailed: true);
    await runner.run(id, onlyStep: first);
    final saved = await repo.agent.taskSteps(id);
    expect(saved.first, completed);
    expect(saved[1].status, AgentTaskStepStatus.succeeded);
    expect(saved.last.status, AgentTaskStepStatus.pending);
    await repo.close();
    await open();
    expect(
      (await AgentTaskRunner(repo.agent).run(id)).status,
      AgentTaskStatus.succeeded,
    );
    expect((await repo.agent.taskSteps(id)).take(2), saved.take(2));
  });

  testWidgets('从其他页面完成整理后，已打开的对话自动显示结果', (tester) async {
    await restoreRecord();
    await reopen(tester);
    await waitFor(tester, find.text('查看进度'));
    final agent = repo.agent;
    await AgentTaskRunner(agent).run(id);
    await waitFor(tester, find.text('查看整理结果'));
    expect(find.text('查看进度'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('整理结果生成手札时复核授权，重试和重开只回到一份草稿和一份原件', () async {
    await restoreRecord();
    final agent = repo.agent;
    final thread = await agent.generalThread();
    final runner = AgentTaskRunner(agent);
    await runner.run(id);
    final journal = TaskJournal(runner, thread.id, id);
    final parts = TaskJournal.excerpts(await runner.review(thread.id, id));
    expect(parts.single.text, '一起去看了海');
    await expectLater(
      TaskJournal(runner, 'other-thread', id).receipt(),
      throwsA(isA<RecordConflict>()),
    );
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['trip'],
    );
    await expectLater(
      journal.createDraft(parts),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repo.listDrafts(), isEmpty);
    await repo.database.update(
      'entries',
      {'allow_ai': 1},
      where: 'id=?',
      whereArgs: ['trip'],
    );
    final copies = await Future.wait([
      journal.createDraft(parts),
      journal.createDraft(parts),
    ]);
    final draft = copies.first.draft!;
    expect(copies.last.draft!.entryId, draft.entryId);
    expect((await repo.listDrafts()).single.id, draft.id);
    expect(draft.allowAi, isFalse);
    expect(draft.forXiaotong, isFalse);
    expect(draft.body, isNot(contains('合成的旧照片')));
    final edited = draft.withContent(
      title: '海边旅行',
      body: '我写的新内容',
      forXiaotong: false,
      allowAi: false,
      occurredAt: draft.occurredAt,
    );
    await repo.saveDraft(edited);
    expect((await journal.createDraft(parts)).draft!.body, '我写的新内容');
    await repo.close();
    await open();
    final resumed = TaskJournal(AgentTaskRunner(repo.agent), thread.id, id);
    final saved = await repo.save((await resumed.receipt()).draft!);
    expect((await repo.save(edited)).id, saved.id);
    expect((await repo.get('trip')).body, '一起去看了海');
    await repo.close();
    await open();
    final finalCopy = await TaskJournal(
      AgentTaskRunner(repo.agent),
      thread.id,
      id,
    ).createDraft(parts);
    expect(finalCopy.entryId, saved.id);
    expect(finalCopy.draft, isNull);
    expect(await repo.listDrafts(), isEmpty);
    expect((await repo.get(saved.id)).body, '我写的新内容');
  });

  test('选入手札只复制勾选的记忆，停用的版本不进入草稿', () async {
    await restoreRecord();
    final agent = repo.agent;
    final thread = await agent.generalThread();
    final store = CompanionMemoryStore(repo.database);
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'trip');
    await store.confirm(source, '带上手绘地图');
    final runner = AgentTaskRunner(agent);
    await runner.run(id);
    final journal = TaskJournal(runner, thread.id, id);
    final parts = TaskJournal.excerpts(await runner.review(thread.id, id));
    final note = parts.singleWhere((p) => p.memory);
    await store.stop((await store.list()).single);
    await expectLater(
      journal.createDraft([note]),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repo.listDrafts(), isEmpty);
    await store.confirm(source, '带上新的地图');
    final next = TaskJournal.excerpts(
      await runner.review(thread.id, id),
    ).singleWhere((p) => p.memory);
    final copy = (await journal.createDraft([next])).draft!;
    expect(copy.body, contains('带上新的地图'));
    expect(copy.body, isNot(contains('一起去看了海')));
  });

  testWidgets('暂停后重进可以一键继续', (tester) async {
    await restoreRecord();
    await repo.agent.pauseTask(id);
    await reopen(tester);
    expect(find.textContaining('已暂停'), findsOneWidget);
    await tap(tester, '继续');
    expect((await repo.agent.task(id)).status, AgentTaskStatus.succeeded);
    expect((await repo.agent.taskSteps(id)).first, completed);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('中途退出后取消剩余步骤，原来做完的步骤保留', (tester) async {
    await repo.agent.claimNextStep(id);
    await reopen(tester);
    await tap(tester, '取消');
    await reopen(tester);
    expect((await repo.agent.task(id)).status, AgentTaskStatus.cancelled);
    final steps = await repo.agent.taskSteps(id);
    expect(steps.first, completed);
    expect(
      steps.skip(1).every((s) => s.status == AgentTaskStepStatus.cancelled),
      isTrue,
    );
    expect(find.byKey(ValueKey('agent-task:$id')), findsNothing);
  });
}
