import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/task_record_link.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

const _goal = '去白桦林看日出的那天走了多少步？';
const _entry = '早上在白桦林看日出。';
const _count = '步数 8132 步';
const _question = '想看日出那天还是第二天？';
const _answer = '日出那天走了 8132 步。';
const _source = {'step': 1, 'quote': _entry};
const _metric = {'step': 2, 'quote': _count};

AgentProviderResponse _reply(
  String action, [
  String text = '',
  List<Object?> citations = const [],
]) => (
  content: null,
  toolCalls: [
    (
      id: 'decision',
      name: 'decide_task_loop',
      arguments: {'action': action, 'text': text, 'citations': citations},
    ),
  ],
);

final _next = _reply('next');
final _ask = _reply('ask', _question);
final _finish = _reply('finish', _answer, [_source, _metric]);

class _Script extends FakeAgentProvider {
  _Script(super.responses);
  final requests = <Map<String, dynamic>>[];
  Future<void> Function(int index)? beforeReturn;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    requests.add(
      jsonDecode(messages.last['content'] as String) as Map<String, dynamic>,
    );
    final response = await super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
    await beforeReturn?.call(requests.length);
    return response;
  }
}

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repo;
  late String thread, task;

  Future<void> open() async {
    repo = await RecordRepository.open(
      '${directory.path}/loop.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    await repo.agent.recoverInterruptedTasks();
  }

  Future<void> entry(int day, String body) async {
    await repo.save(
      RecordDraft(
        id: 'draft-$day',
        scope: 'entry-$day',
        entryId: 'record-$day',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 6, day, 8),
        title: '白桦林',
        body: body,
        allowAi: true,
      ),
    );
  }

  Future<TaskLoop> session(_Script provider) =>
      TaskLoop.open(AgentRuntime(repo, provider: provider), thread, task);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('task-loop-');
    addTearDown(() => directory.delete(recursive: true));
    await open();
    addTearDown(() => repo.close());
    thread = (await repo.agent.generalThread()).id;
    task = await repo.agent.createTask(
      title: '核对步数',
      threadId: thread,
      steps: ['找手札', '核对当天步数'],
      stepInputs: [
        {'tool': 'search_records', 'query': '白桦林'},
        {'tool': 'query_life_metrics', 'fromStep': 1},
      ],
    );
    await entry(4, _entry);
    await LifeStore.of(repo).saveSteps(DateTime(2026, 6, 4), 8132);
  });

  test(
    '在线合成验证，查到手札后判断是否继续核对当天步数',
    () async {
      final key = Platform.environment['DEEPSEEK_API_KEY'];
      if (key == null || key.isEmpty) fail('缺少运行时凭据');
      final provider = DeepSeekAgentProvider(
        apiKey: key,
        model: defaultDeepseekPolishModel,
        maxRetries: 0,
        maxOutputTokens: 700,
      );
      final loop = await TaskLoop.open(
        AgentRuntime(repo, provider: provider),
        thread,
        task,
      );
      final result = await loop.run(_goal);
      expect(
        result.stop,
        LoopStop.answered,
        reason:
            '已使用 ${TaskLoop.maxCalls - loop.callsLeft} 轮，引用校验未通过 ${result.text.startsWith("没有在可用资料")}',
      );
      expect(result.text.replaceAll(',', ''), contains('8132'));
      expect(
        result.citations.any((c) => c.step == 2 && c.quote.contains('8132')),
        isTrue,
      );
      expect(loop.callsLeft, TaskLoop.maxCalls - 2);
    },
    skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test('先在本机找手札，再依判断查当天步数，两段引文均可核对', () async {
    final provider = _Script([_next, _finish]);
    final loop = await session(provider);
    final progress = <(int, int)>[];
    final result = await loop.run(
      _goal,
      onProgress: (done, total) => progress.add((done, total)),
    );
    expect(result.stop, LoopStop.answered);
    expect(result.text, _answer);
    expect(result.citations, [
      (step: 1, quote: _entry),
      (step: 2, quote: _count),
    ]);
    expect(progress, [(1, 2), (2, 2)]);
    expect(provider.requests.map((r) => r['remaining']), [
      [2],
      [],
    ]);
    expect(provider.requests.first['remainingTools'], {
      '2': 'query_life_metrics',
    });
    expect(
      provider.requests.first['observations'].toString(),
      contains(_entry),
    );
    expect(provider.requests.first.toString(), contains('记录日期 2026-06-04'));
    expect(provider.requests.first.toString(), isNot(contains('8132')));
    expect(provider.requests.last['observations'].toString(), contains(_count));
    expect(provider.requests.toString(), isNot(contains('record-4')));
    expect((await repo.agent.task(task)).status, AgentTaskStatus.succeeded);
    expect(loop.callsLeft, TaskLoop.maxCalls - 2);
  });

  test('追问时保留进度，补充后先交给模型判断并从第二步继续', () async {
    final provider = _Script([_ask, _next, _finish]);
    final loop = await session(provider);
    final result = await loop.run(_goal);
    expect(result.stop, LoopStop.question);
    expect(result.text, _question);
    expect(provider.requests, hasLength(1));
    final steps = await repo.agent.taskSteps(task);
    expect(steps.last.status, AgentTaskStepStatus.pending);
    const clarified = '想查当天。';
    final answer = await loop.run(clarified);
    expect(answer.stop, LoopStop.answered);
    expect(provider.requests.map((r) => r['goal']), [
      _goal,
      clarified,
      clarified,
    ]);
    expect(
      provider.requests[1]['observations'],
      provider.requests.first['observations'],
    );
    expect((await repo.agent.taskSteps(task)).first, steps.first);
    expect(loop.callsLeft, TaskLoop.maxCalls - 3);
  });

  test('部分结果保留可核对的原文，重开数据库后只继续剩余步骤', () async {
    final provider = _Script([
      _reply('partial', '找到日出的记录。', [_source]),
    ]);
    final result = await (await session(provider)).run(_goal);
    expect(result.stop, LoopStop.incomplete);
    expect(result.citations.single, (step: 1, quote: _entry));
    final before = await repo.agent.taskSteps(task);
    expect(before.last.status, AgentTaskStepStatus.pending);
    await repo.close();
    await open();
    final resumed = _Script([_next, _finish]);
    final answer = await (await session(resumed)).run(_goal);
    expect(answer.stop, LoopStop.answered);
    expect(resumed.requests.first['remaining'], [2]);
    expect((await repo.agent.taskSteps(task)).first, before.first);
  });

  test('引文真实但归错步骤时不展示模型结论', () async {
    final provider = _Script([
      _next,
      _reply('finish', _answer, [
        {'step': 1, 'quote': _count},
      ]),
    ]);
    final result = await (await session(provider)).run(_goal);
    expect(result.stop, LoopStop.incomplete);
    expect(result.citations, isEmpty);
    expect(result.text, isNot(contains('8132')));
    expect(provider.requests, hasLength(2));
  });

  for (final cancel in [true, false]) {
    test('首次判断期间${cancel ? '用户取消' : '撤回手札授权'}，不执行后续步骤也不追发', () async {
      final provider = _Script([_next, _finish]);
      final loop = await session(provider);
      provider.beforeReturn = (_) async {
        if (cancel) {
          loop.cancel();
        } else {
          await repo.database.update(
            'entries',
            {'allow_ai': 0},
            where: 'id = ?',
            whereArgs: ['record-4'],
          );
        }
      };
      await expectLater(
        loop.run(_goal),
        throwsA(cancel ? isA<AgentProviderCancelled>() : isA<RecordConflict>()),
      );
      expect(provider.requests, hasLength(1));
      expect(
        (await repo.agent.taskSteps(task)).last.status,
        AgentTaskStepStatus.pending,
      );
    });
  }

  test('多篇匹配时不发送任何资料，用户选定后只发送选中的手札', () async {
    await entry(5, '在白桦林等到天黑。');
    final provider = _Script([_next, _finish]);
    final result = await (await session(provider)).run(_goal);
    expect(result.stop, LoopStop.selection);
    expect(provider.requests, isEmpty);
    final link = TaskRecordLink(repo.agent);
    final choices = await link.choices(task, thread);
    await link.choose(
      thread,
      choices.singleWhere((c) => c.record.id == 'record-4'),
    );
    final answer = await (await session(provider)).run(_goal);
    expect(answer.stop, LoopStop.answered);
    expect(provider.requests.toString(), isNot(contains('天黑')));
  });

  test('多次追问共用本次预算，最后一轮要求继续时不再执行或追发', () async {
    final provider = _Script([
      for (var i = 1; i < TaskLoop.maxCalls; i++) _ask,
      _next,
    ]);
    final loop = await session(provider);
    for (var i = 1; i < TaskLoop.maxCalls; i++) {
      expect((await loop.run(_goal)).stop, LoopStop.question);
    }
    expect((await loop.run(_goal)).stop, LoopStop.budget);
    expect(loop.callsLeft, 0);
    expect((await loop.run(_goal)).stop, LoopStop.budget);
    expect(provider.requests, hasLength(TaskLoop.maxCalls));
    expect(
      (await repo.agent.taskSteps(task)).last.status,
      AgentTaskStepStatus.pending,
    );
  });
}
