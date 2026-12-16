import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/agent_workbench_screen.dart';
import 'package:tianlai/agent/task_journal.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

// Capture SQLite after the first streamed text, before the final reply commits.
class _Interrupted extends FakeAgentProvider {
  _Interrupted(this.snapshot) : super([]);
  final Future<void> Function() snapshot;

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    yield (delta: '正在整理', response: null);
    await snapshot();
    throw const AgentProviderCancelled();
  }
}

const AgentProviderResponse _plan = (
  content: null,
  toolCalls: [
    (
      id: 'plan',
      name: 'create_task',
      arguments: {
        'title': '整理溪谷观察',
        'steps': ['定位手札', '核对这篇手札的记忆'],
        'stepInputs': [
          {'tool': 'search_records', 'query': '溪谷观察'},
          {'tool': 'list_active_memories', 'fromStep': 1},
        ],
      },
    ),
  ],
);

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repo;
  late String thread;

  Future<void> open(String name) async {
    repo = await RecordRepository.open(
      '${directory.path}/$name.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    await repo.agent.recoverInterruptedMessages();
    await repo.agent.recoverInterruptedTasks();
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('daily60-');
    addTearDown(() => directory.delete(recursive: true));
    await open('daily');
    addTearDown(() => repo.close());
    thread = (await repo.agent.generalThread()).id;
  });

  testWidgets('流式回复中断重开，原消息提供重试，重试只生成一份待核对计划', (tester) async {
    final fresh = (await tester.runAsync(() async {
      final original = AgentRuntime(
        repo,
        provider: _Interrupted(() async {
          await repo.database.execute('VACUUM INTO ?', [
            '${directory.path}/restart.sqlite',
          ]);
        }),
      );
      final id = await original.send(thread, '把溪谷观察的手札和确认过的记忆一起整理。');
      await expectLater(
        original.answer(id, stream: true),
        throwsA(isA<AgentProviderCancelled>()),
      );
      await repo.close();
      await open('restart');
      final agent = AgentRuntime(repo, provider: FakeAgentProvider([_plan]));
      final messages = await agent.messages(thread);
      expect(messages.last.text, '正在整理');
      expect(messages.first.status, AgentMessageStatus.cancelled);
      expect(messages.last.status, AgentMessageStatus.cancelled);
      expect((await agent.audits(messageId: id)).single.status, 'cancelled');
      expect(await agent.toolConfirmations(), isEmpty);
      return (agent: agent, id: id, reply: messages.last.id);
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AgentWorkbenchScreen(runtime: fresh.agent),
      ),
    );
    final retry = find.byKey(ValueKey('agent-retry:${fresh.id}'));
    for (var i = 0; i < 80 && retry.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(retry, findsOneWidget);
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    await tester.tap(retry);
    for (var i = 0; i < 80 && retry.evaluate().isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(retry, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      final agent = fresh.agent;
      expect((await agent.toolConfirmations()).single.status, 'pending');
      expect(await agent.answer(fresh.id, stream: true), fresh.reply);
      expect((await agent.messages(thread)).map((m) => m.id), [
        fresh.id,
        fresh.reply,
      ]);
      expect((await agent.toolConfirmations()).single.status, 'pending');
      expect(await agent.tasks(), isEmpty);
    });
  });

  test('从本机查找到核对记忆，计划中断后只续办剩余步骤，交付可回原文和手札', () async {
    const original = '溪谷观察那天，我带了折叠放大镜。';
    const checked = '观察溪谷时带折叠放大镜。';
    await repo.save(
      RecordDraft(
        id: 'seed',
        scope: 'synthetic',
        entryId: 'brook',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 6, 4),
        title: '溪谷观察',
        body: original,
        allowAi: true,
      ),
    );
    final agent = AgentRuntime(repo, provider: FakeAgentProvider([_plan]));
    final answer = await agent.answerLocally(await agent.send(thread, '放大镜'));
    final source = (await agent.messages(thread)).last.citations.single;
    expect(source.valid, isTrue);
    final proposal = await agent.proposeMemory(
      sourceId: source.sourceId,
      threadId: thread,
      messageId: answer,
      text: '观察时带放大镜。',
    );
    expect(await agent.listActiveMemories(), isEmpty);
    final pending = (await agent.memoryProposals()).single;
    expect((await agent.memoryProposalSource(pending))!.body, original);
    await agent.confirmMemory(proposal, editedText: checked);
    await agent.answer(
      await agent.send(thread, '整理溪谷观察手札和它对应的记忆。'),
      stream: true,
    );
    final preview = (await TaskReadPreview.load(
      repo.database,
      (await agent.toolConfirmations()).single,
    ))!;
    expect(await agent.tasks(), isEmpty);
    final task = await agent.confirmLocalPlan(preview);
    final runner = AgentTaskRunner(agent);
    await runner.run(
      task,
      onlyStep: (await runner.progress(thread, task))!.next!,
    );
    final done = (await agent.taskSteps(task)).first;
    final interrupted = (await agent.claimNextStep(task))!;
    await repo.close();
    await open('daily');
    final resumed = AgentTaskRunner(repo.agent);
    final next = (await resumed.progress(thread, task))!.next!;
    expect(next.id, interrupted.id);
    expect(
      (await resumed.run(task, onlyStep: next)).status,
      AgentTaskStatus.succeeded,
    );
    expect((await repo.agent.taskSteps(task)).first, done);
    final journal = TaskJournal(resumed, thread, task);
    final parts = (await journal.availableExcerpts()).keys.toList();
    expect(parts.map((p) => p.text), [original, checked]);
    expect(parts.last.sourceId, source.sourceId);
    expect((await repo.agent.getRecord(parts.last.sourceId))!.body, original);
    final draft = (await journal.createDraft(parts)).draft!;
    expect(draft.allowAi, isFalse);
    expect(draft.body, contains(checked));
    final saved = await repo.save(draft);
    await repo.agent.withdrawMemory(proposal);
    expect((await journal.availableExcerpts()).keys.single.text, original);
    expect((await journal.receipt()).entryId, saved.id);
    expect((await repo.get(saved.id)).body, draft.body);
  });
}
