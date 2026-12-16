import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_loop_screen.dart';
import 'package:tianlai/agent/task_planning.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

class _Model extends FakeAgentProvider {
  _Model(super.responses, {required super.name});

  final sent = <String>[];
  Future<void> Function()? beforeReply;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    sent.add(jsonEncode(messages));
    await beforeReply?.call();
    return super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
  }
}

AgentProviderResponse _call(String name, Map<String, Object?> arguments) =>
    (content: null, toolCalls: [(id: name, name: name, arguments: arguments)]);

const _goal = '帮我回顾那晚的手札，核对第二天的步数。缺记录就注明。';
const _detail = '是《芦苇滩夜观》，只看手札和次日生活指标。';
const _original = '$_goal\n补充：$_detail';
const _other = '无关对话里的合成便签';
final _ask = _call('ask_task_detail', {'question': '是哪次观察？'});
final _plan = _call('create_task', {
  'title': '夜观回顾',
  'steps': ['定位手札', '核对生活指标'],
  'stepInputs': [
    {'tool': 'search_records', 'query': '芦苇滩夜观'},
    {'tool': 'query_life_metrics', 'fromStep': 1, 'dayOffset': 1},
  ],
});

void main() {
  sqfliteFfiInit();
  late Directory root;
  late RecordRepository source;
  late String thread;
  late File file;

  Future<RecordRepository> open(String name) async {
    final repo = await RecordRepository.open(
      '${root.path}/$name/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(() async {
      if (repo.database.isOpen) await repo.close();
    });
    return repo;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('task-backup59-');
    addTearDown(() => root.delete(recursive: true));
    source = await open('source');
    thread = (await source.agent.generalThread()).id;
    file = File('${root.path}/backup.zip');
  });

  Future<AgentRuntime> reopen(_Model provider) async {
    final target = await open('target');
    await LocalBackupStore(target).importFrom(file);
    await target.close();
    final repo = await open('target');
    final agent = AgentRuntime(repo, provider: provider);
    await agent.recoverInterruptedMessages();
    await agent.recoverInterruptedTasks();
    return agent;
  }

  test('普通对话等待流式规划时备份，换库后可手动重试原话，复用同一个回复位置', () async {
    final model = _Model([_ask], name: '原模拟服务');
    final original = AgentRuntime(source, provider: model);
    final request = await original.send(thread, _goal);
    model.beforeReply = () async {
      await LocalBackupStore(source).exportTo(file, includeHistory: true);
    };
    final reply = await original.answer(request, stream: true);
    expect(
      TaskPlanning.needsDetail((await original.messages(thread)).last),
      isTrue,
    );
    final fresh = _Model([_ask], name: '新模拟服务');
    final restored = await reopen(fresh);
    final messages = await restored.messages(thread);
    expect(messages.map((m) => m.id), [request, reply]);
    expect(messages.first.text, _goal);
    expect(
      messages.map((m) => m.status),
      everyElement(AgentMessageStatus.cancelled),
    );
    expect(
      (await restored.audits(messageId: request)).single.status,
      'cancelled',
    );
    expect(fresh.sent, isEmpty);
    expect(await restored.answer(request, stream: true), reply);
    expect(
      (await restored.messages(
        thread,
      )).where(TaskPlanning.needsDetail).single.id,
      reply,
    );
    expect(
      (await LocalBackupStore(restored.repository).importFrom(file)).skipped,
      isTrue,
    );
    expect(await restored.answer(request, stream: true), reply);
    expect(fresh.sent, hasLength(1));
    expect(await restored.tasks(), isEmpty);
  });

  testWidgets('自然发起后补充范围，隔日换库只在重新同意后续查剩余步骤', (tester) async {
    final fresh = _Model([
      _call('decide_task_loop', {
        'action': 'next',
        'text': '',
        'citations': [],
      }),
      _call('decide_task_loop', {
        'action': 'ask',
        'text': '需要列出日期吗？',
        'citations': [],
      }),
    ], name: '新模拟服务');
    late AgentTaskStep done, interrupted;
    final session = (await tester.runAsync(() async {
      await source.save(
        RecordDraft(
          id: 'seed',
          entryId: 'reed',
          scope: 'synthetic',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 6, 30, 23, 50),
          title: '芦苇滩夜观',
          body: '看见两只夜鹭。',
          allowAi: true,
        ),
      );
      await LifeStore.of(source).saveSteps(DateTime(2026, 7, 1), 6231);
      final old = AgentRuntime(
        source,
        provider: _Model([
          _ask,
          _plan,
          _call('decide_task_loop', {
            'action': 'ask',
            'text': '旧会话追问',
            'citations': [],
          }),
        ], name: '原模拟服务'),
      );
      await old.answerLocally(await old.send(thread, _other));
      final question = await old.answer(
        await old.send(thread, _goal),
        stream: true,
      );
      await old.answer(
        await old.send(thread, _detail, planOnly: true, planFor: question),
      );
      final preview = (await TaskReadPreview.load(
        source.database,
        (await old.toolConfirmations()).single,
      ))!;
      final task = await old.confirmLocalPlan(preview);
      final first = await TaskLoop.open(
        old,
        thread,
        task,
        includePlanning: true,
      );
      expect(first.originalGoal, _original);
      expect(first.callsLeft, TaskLoop.maxCalls - 2);
      expect((await first.run(_original)).stop, LoopStop.question);
      done = (await old.taskSteps(task)).first;
      interrupted = (await old.claimNextStep(task))!;
      // Simulate an earlier day, including messages tied to the millisecond.
      final yesterday = DateTime.now()
          .subtract(const Duration(days: 1))
          .millisecondsSinceEpoch;
      await source.database.update('agent_messages', {'created_at': yesterday});
      await source.database.update('agent_tasks', {
        'created_at': yesterday,
        'updated_at': yesterday,
      });
      await LocalBackupStore(source).exportTo(file, includeHistory: true);
      final agent = await reopen(fresh);
      expect((await agent.toolConfirmations()).single.resultId, task);
      expect(await agent.toolConfirmations(pendingOnly: true), isEmpty);
      expect((await agent.tasks()).single.status, AgentTaskStatus.pending);
      final progress = (await AgentTaskRunner(agent).progress(thread, task))!;
      expect(progress.next!.id, interrupted.id);
      expect(progress.steps.first.result!.sources.single.id, 'reed');
      final loop = await TaskLoop.open(agent, thread, task);
      expect(loop.labels, preview.labels);
      expect(loop.originalGoal, _original);
      expect(loop.callsLeft, TaskLoop.maxCalls);
      return loop;
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: TaskLoopScreen(session: session, title: '夜观回顾'),
      ),
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      _original,
    );
    expect(find.textContaining('新模拟服务'), findsOneWidget);
    expect(find.textContaining('后一天'), findsOneWidget);
    final approve = find.text('同意并开始');
    await tester.ensureVisible(approve);
    await tester.pumpAndSettle();
    expect(fresh.sent, isEmpty);
    await tester.tap(approve);
    for (var i = 0; i < 100 && find.text('还想确认一下').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(find.text('还想确认一下'), findsOneWidget);
    expect(fresh.sent, hasLength(2));
    final request = jsonDecode(
      jsonDecode(fresh.sent.first).last['content'] as String,
    );
    expect(request['goal'], _original);
    expect(request['remaining'], [2]);
    expect(fresh.sent.last, contains('6231'));
    for (final excluded in [_other, '旧会话追问']) {
      expect(fresh.sent.join(), isNot(contains(excluded)));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      final agent = session.runtime;
      final steps = await agent.taskSteps(session.taskId);
      expect(steps.first, done);
      expect(steps.last.operationId, interrupted.operationId);
      expect(steps.last.inputJson, interrupted.inputJson);
      expect(steps.last.status, AgentTaskStepStatus.succeeded);
      expect(
        (await LocalBackupStore(agent.repository).importFrom(file)).skipped,
        isTrue,
      );
      expect(await agent.taskSteps(session.taskId), steps);
    });
  });
}
