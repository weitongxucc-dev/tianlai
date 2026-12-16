import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/follow_ups.dart';
import 'package:tianlai/agent/task_delivery_editor.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

// Commit the first item and interrupt the second inside its own transaction.
class _InterruptOnce extends AgentRuntime {
  _InterruptOnce(super.repository);
  int attempts = 0;

  @override
  Future<String> createTask({
    required String title,
    required List<String> steps,
    List<Map<String, Object?>>? stepInputs,
    Map<String, Object?> input = const {},
    String? threadId,
    bool waitingForUser = false,
    String? stableTaskId,
    Future<void> Function(Transaction txn)? beforeInsert,
  }) => super.createTask(
    title: title,
    steps: steps,
    stepInputs: stepInputs,
    input: input,
    threadId: threadId,
    waitingForUser: waitingForUser,
    stableTaskId: stableTaskId,
    beforeInsert: (txn) async {
      await beforeInsert?.call(txn);
      if (++attempts == 2) throw const RecordConflict('保存中断，请重试。');
    },
  );
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late RecordRepository repo;
  late String thread, task;
  Future<void> open() async {
    repo = await RecordRepository.open(
      '${dir.path}/db',
      factory: databaseFactoryFfiNoIsolate,
    );
    await repo.agent.recoverInterruptedTasks();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('delivery66-');
    await open();
    addTearDown(() async {
      await repo.close();
      await dir.delete(recursive: true);
    });
    await repo.save(
      RecordDraft(
        id: 'seed',
        scope: 'daily66',
        kind: DraftKind.create,
        entryId: 'outing',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 15),
        title: '湿地散步',
        body: '去湿地散步。\n待办：取望远镜\n待办：带水壶\n待办：还图册',
        allowAi: true,
      ),
    );
    final runtime = AgentRuntime(
      repo,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'ask',
              name: 'ask_task_detail',
              arguments: {'question': '是哪次活动？'},
            ),
          ],
        ),
        (
          content: null,
          toolCalls: [
            (
              id: 'plan',
              name: 'create_task',
              arguments: {
                'title': '整理湿地活动',
                'steps': ['找手札', '读原文'],
                'stepInputs': [
                  {'tool': 'search_records', 'query': '湿地'},
                  {'tool': 'get_record', 'fromStep': 1},
                ],
              },
            ),
          ],
        ),
      ]),
    );
    thread = (await runtime.generalThread()).id;
    final question = await runtime.answer(
      await runtime.send(thread, '帮我整理活动的待办'),
    );
    await runtime.answer(
      await runtime.send(thread, '湿地散步', planOnly: true, planFor: question),
    );
    await repo.close();
    await open();
    final pending = (await repo.agent.toolConfirmations(
      pendingOnly: true,
    )).single;
    final preview = (await TaskReadPreview.load(repo.database, pending))!;
    task = await repo.agent.confirmLocalPlan(preview);
    await AgentTaskRunner(repo.agent).run(task);
  });

  testWidgets('部分待办写入后重试只确认剩余项，次日完成和取消后回到整理结果不重建', (tester) async {
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(f, findsOneWidget);
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder f) async {
      await waitFor(f);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> show(TaskJournal journal) async {
      final choices = (await tester.runAsync(journal.availableExcerpts))!;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: TaskDeliveryEditor(
            journal: journal,
            materials: choices.keys.toList(),
            hasJournal: false,
          ),
        ),
      );
    }

    final journal = TaskJournal(
      AgentTaskRunner(_InterruptOnce(repo)),
      thread,
      task,
    );
    await show(journal);
    for (final title in ['取望远镜', '带水壶', '还图册']) {
      await tap(
        find.byKey(ValueKey('delivery-check:${journal.actionId(title)}')),
      );
    }
    await tap(find.text('加入所选待办'));
    await tap(find.text('保存这些待办'));
    await waitFor(find.text('本机待办 · 待跟进'));
    expect((await tester.runAsync(journal.savedActions))!.single.title, '取望远镜');
    expect(find.text('已保存 1 项，还有 2 项未保存。'), findsOneWidget);
    await tap(find.text('加入所选待办'));
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.textContaining('取望远镜')),
      findsNothing,
    );
    for (final title in ['带水壶', '还图册']) {
      expect(
        find.descendant(of: dialog, matching: find.textContaining(title)),
        findsOneWidget,
      );
    }
    await tap(find.text('保存这些待办'));
    await waitFor(find.text('已加入 2 项本机待办。'));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      expect(await journal.savedActions(), hasLength(3));
      await repo.database.update('agent_tasks', {
        'updated_at': DateTime(2026, 12, 15).millisecondsSinceEpoch,
      });
      await repo.close();
      await open();
      final store = FollowUpStore(repo.agent);
      final actions = await store.active();
      expect(actions, hasLength(3));
      await store.finish(
        actions.singleWhere((a) => a.task.title == '取望远镜'),
        done: true,
      );
      await store.finish(
        actions.singleWhere((a) => a.task.title == '还图册'),
        done: false,
      );
      await repo.close();
      await open();
    });
    final resumed = TaskJournal(AgentTaskRunner(repo.agent), thread, task);
    await show(resumed);
    await waitFor(find.text('本机待办 · 已完成'));
    expect(find.text('本机待办 · 已取消'), findsOneWidget);
    expect(find.text('本机待办 · 待跟进'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    await tester.runAsync(() async {
      final materials = (await resumed.availableExcerpts()).keys.toList();
      expect(
        await resumed.saveActions(
          materials,
          TaskJournal.suggestedActions(materials),
        ),
        0,
      );
      final items = await resumed.savedActions();
      expect(items, hasLength(3));
      expect(
        items.singleWhere((a) => a.title == '取望远镜').status,
        AgentTaskStatus.succeeded,
      );
      expect(
        (await FollowUpStore(repo.agent).active()).single.task.title,
        '带水壶',
      );
    });
    await tester.pumpWidget(const SizedBox());
  });
}
