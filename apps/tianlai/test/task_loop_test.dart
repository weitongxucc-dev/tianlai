import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/ai/ai_services.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/task_loop.dart';
import 'package:tianlai/agent/loop_decision.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/task_record_link.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

const _goal = '去白桦林看日出的那天走了多少步？';
const _entry = '早上在白桦林看日出。';
const _count = '步数 8132 步';
const _question = '想看日出那天还是第二天？';
const _answer = '日出那天走了 8132 步。';
const _source = {'step': 1, 'item': 1};
const _metric = {'step': 2, 'item': 1};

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

const _later = '我去白桦林看日出，之后的第一天走了多少步？我要后一天的数据。';
const _tomorrow = {'tool': 'query_life_metrics', 'fromStep': 1, 'dayOffset': 1};
AgentProviderResponse _change(List<Map<String, Object?>> inputs) => (
  content: null,
  toolCalls: [
    (
      id: 'change',
      name: 'decide_task_loop',
      arguments: {
        'action': 'revise',
        'text': '需要调整后面的查找。',
        'steps': inputs,
        'citations': [],
      },
    ),
  ],
);
AgentProviderResponse _check(String verdict, String gap) => (
  content: null,
  toolCalls: [
    (
      id: 'verify',
      name: 'review_task_answer',
      arguments: {
        'checks': [
          {
            'goal': '核对步数',
            'verdict': verdict,
            'gap': gap,
            'evidence': [1, 2],
          },
        ],
      },
    ),
  ],
);
final _verified = _check('supported', '');
Iterable<AgentProviderResponse> _checkedWithOther(
  AgentProviderResponse review,
) sync* {
  final call = review.toolCalls.single;
  yield (
    content: null,
    toolCalls: [
      (
        id: call.id,
        name: call.name,
        arguments: {
          ...call.arguments,
          'otherFindings': ['unused'],
        },
      ),
    ],
  );
  yield review;
}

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
  test('长任务保留目标和每步首条依据，拒绝引用裁剪掉的资料', () async {
    final provider = _Script([
      _reply('finish', _answer, [
        const {'step': 1, 'item': 3},
      ]),
    ]);
    final rows = [
      for (var i = 1; i <= 18; i++)
        {
          'step': i,
          'tool': 'search_records',
          'state': 'available',
          'items': ['首条', '"' * 320, '"' * 320],
          'truncated': false,
        },
    ];
    await expectLater(
      LoopDecision.decide(
        provider: provider,
        goal: _goal,
        observations: rows,
        remaining: const [],
        cancellation: AgentCancellationToken(),
      ),
      throwsA(isA<AgentProviderFailure>()),
    );
    final sent = provider.requests.single;
    expect(sent['goal'], _goal);
    final shown = sent['observations'] as List;
    expect(shown, hasLength(18));
    expect(shown.every((r) => r['items'].first == '首条'), isTrue);
    expect(shown.first['truncated'], isTrue);
    expect((rows.first['items'] as List), hasLength(3));
  });
  test('复核只检查决策确实见过的其他原文，不带裁掉的内容和待核线索', () async {
    final provider = _Script([
      _reply('finish', _answer, [_source]),
    ]);
    final decision = await LoopDecision.decide(
      provider: provider,
      goal: _goal,
      observations: [
        for (var n = 1; n <= 20; n++)
          {
            'step': n,
            'tool': 'search_records',
            'state': 'available',
            'items': ['首条$n', '"' * 318 + '次', '"' * 318 + '末'],
            'truncated': false,
          },
        {
          'step': 21,
          'tool': 'list_active_memories',
          'state': 'leads',
          'items': ['未核线索'],
          'truncated': false,
        },
      ],
      remaining: const [],
      cancellation: AgentCancellationToken(),
    );
    final visible = provider.requests.single['observations'] as List;
    expect(visible.first['truncated'], isTrue);
    expect(decision.uncited, [
      for (final row in visible)
        if (row['state'] == 'available')
          for (final quote in row['items'])
            if (quote != '首条1')
              (step: row['step'] as int, quote: quote as String),
    ]);
  });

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
      expect(loop.callsLeft, TaskLoop.maxCalls - 3);
    },
    skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test('模型提出改查次日，未同意不能改动，同意后接着做且共用预算', () async {
    await LifeStore.of(repo).saveSteps(DateTime(2026, 6, 5), 4965);
    final provider = _Script([
      _change([_tomorrow]),
      _reply('finish', '次日 4965 步。', [
        _source,
        {'step': 2, 'item': 1},
      ]),
      _verified,
    ]);
    final loop = await session(provider);
    final suggestion = await loop.run(_later);
    expect(suggestion.stop, LoopStop.revision);
    expect(loop.proposed.single, contains('后一天'));
    final before = await repo.agent.taskSteps(task);
    expect(before.last.inputJson, isNot(contains('dayOffset')));
    expect(before.last.status, AgentTaskStepStatus.pending);
    expect(provider.requests, hasLength(1));
    expect(provider.requests.first.toString(), isNot(contains('4965')));
    final result = await loop.run(_later, approveRevision: true);
    expect(result.stop, LoopStop.answered);
    expect(result.text, contains('4965'));
    expect(
      provider.requests[1]['observations'].toString(),
      isNot(contains('8132')),
    );
    expect(
      provider.requests.last.keys,
      unorderedEquals(['goal', 'answer', 'citations', 'coverage']),
    );
    final coverage = provider.requests.last['coverage'] as List;
    expect(coverage.last['fromStep'], 1);
    expect(coverage.last['dayOffset'], 1);
    expect(coverage.last['recordDay'], '2026-06-05');
    expect(coverage.last['state'], 'available');
    expect(coverage.toString(), isNot(contains('白桦林')));
    expect(coverage.toString(), isNot(contains('record-4')));
    expect((await repo.agent.taskSteps(task)).first, before.first);
    expect(loop.callsLeft, TaskLoop.maxCalls - 3);
  });

  test('已同意范围内自动调序，保留每项查找且不重做已有步骤', () async {
    task = await repo.agent.createTask(
      title: '当天的生活',
      threadId: thread,
      steps: ['找手札', '照片', '步数'],
      stepInputs: [
        {'tool': 'search_records', 'query': '白桦林'},
        {'tool': 'search_album_photos', 'fromStep': 1},
        {'tool': 'query_life_metrics', 'fromStep': 1},
      ],
    );
    final provider = _Script([
      _change([
        {'keepStep': 3},
        {'keepStep': 2},
      ]),
      _next,
      _finish,
      _verified,
    ]);
    final result = await (await session(provider)).run(_goal);
    expect(result.stop, LoopStop.answered);
    expect(provider.requests[1]['remaining'], [3]);
    expect(provider.requests[1]['observations'].toString(), contains('8132'));
    final saved = await repo.agent.taskSteps(task);
    expect(saved[1].inputJson, contains('query_life_metrics'));
    expect(saved[2].inputJson, contains('search_album_photos'));
    expect(
      saved.every((s) => s.status == AgentTaskStepStatus.succeeded),
      isTrue,
    );
  });

  test('首次没找到指定手札，调整搜索后接着查，失败详情不外发', () async {
    task = await repo.agent.createTask(
      title: '核对步数',
      threadId: thread,
      steps: ['找手札', '当天步数'],
      stepInputs: [
        {'tool': 'search_records', 'query': '本机私密旧词'},
        {'tool': 'query_life_metrics', 'fromStep': 1},
      ],
    );
    final provider = _Script([
      _change([
        {'tool': 'search_records', 'query': '白桦林'},
        {'tool': 'query_life_metrics', 'fromStep': 1},
      ]),
      _next,
      _finish,
      _verified,
    ]);
    final loop = await session(provider);
    final change = await loop.run(_goal);
    expect(change.stop, LoopStop.revision);
    expect(provider.requests.single['planStructure']['1']['failed'], true);
    expect(provider.requests.single.toString(), isNot(contains('本机私密旧词')));
    expect(
      (await repo.agent.taskSteps(task)).first.status,
      AgentTaskStepStatus.failed,
    );
    final answer = await loop.run(_goal, approveRevision: true);
    expect(answer.stop, LoopStop.answered);
    expect(provider.requests, hasLength(4));
  });

  test('确认新范围前撤回原文权限，原计划保留', () async {
    final provider = _Script([
      _change([_tomorrow]),
    ]);
    final loop = await session(provider);
    expect((await loop.run(_later)).stop, LoopStop.revision);
    final before = await repo.agent.taskSteps(task);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['record-4'],
    );
    await expectLater(
      loop.run(_later, approveRevision: true),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repo.agent.taskSteps(task), before);
    expect(provider.requests, hasLength(1));
  });

  test('核对发现缺项，补查获准后新建一份结果，保留已有记录和预算', () async {
    await LifeStore.of(repo).saveSteps(DateTime(2026, 6, 5), 4965);
    final provider = _Script([
      _next,
      _finish,
      _check('missing', '还缺后一天的步数。'),
      _change([_tomorrow]),
      _reply('finish', '当天 8132 步，次日 4965 步。', [
        _metric,
        {'step': 3, 'item': 1},
      ]),
      ..._checkedWithOther(_verified),
    ]);
    const goal = '看日出的那天和第二天分别走了多少步？';
    final loop = await session(provider);
    final suggestion = await loop.run(goal);
    expect(suggestion.stop, LoopStop.revision);
    expect(loop.proposingExtra, isTrue);
    expect(provider.requests.last['reviewGap'], contains('后一天'));
    expect(provider.requests.toString(), isNot(contains('4965')));
    final source = await repo.agent.task(task);
    final before = await repo.agent.taskSteps(task);
    expect(source.status, AgentTaskStatus.succeeded);
    expect(await repo.agent.tasks(), hasLength(1));
    final checked = await loop.run(goal, approveRevision: true);
    expect(loop.callsLeft, TaskLoop.maxCalls - 7);
    expect(checked.stop, LoopStop.answered);
    expect(checked.citations.last.quote, contains('4965'));
    expect(loop.taskId, isNot(task));
    expect(await repo.agent.taskSteps(task), before);
    expect(await repo.agent.task(task), source);
    final child = await repo.agent.taskSteps(loop.taskId);
    expect(child, hasLength(3));
    expect(child[1].resultJson, isNull);
    expect(child.first.resultJson, isNot(contains(_entry)));
    expect(child.last.status, AgentTaskStepStatus.succeeded);
    await repo.close();
    await open();
    final again = await TaskLoop.open(
      AgentRuntime(
        repo,
        provider: _Script([_finish, ..._checkedWithOther(_verified)]),
      ),
      thread,
      loop.taskId,
    );
    expect((await again.run(_goal)).stop, LoopStop.answered);
  });

  test('同一目标连续补查多次，原结果保留，核对发现遗漏仍可接着查', () async {
    for (final day in [5, 6, 7]) {
      await LifeStore.of(repo).saveSteps(DateTime(2026, 6, day), 4000 + day);
    }
    final provider = _Script([
      _next,
      _change([_tomorrow]),
      _change([
        {..._tomorrow, 'dayOffset': 2},
      ]),
      _finish,
      _check('missing', '最后一天的步数还缺依据。'),
      _change([
        {..._tomorrow, 'dayOffset': 3},
      ]),
      _reply('finish', '首日 8132 步，随后是 4005、4006、4007 步。', [
        for (int step = 2; step <= 5; step++) {'step': step, 'item': 1},
      ]),
      ..._checkedWithOther((
        content: null,
        toolCalls: [
          (
            id: 'verify',
            name: 'review_task_answer',
            arguments: {
              'checks': [
                {
                  'goal': '核对四天步数',
                  'verdict': 'supported',
                  'evidence': [1, 2, 3, 4],
                  'gap': '',
                },
              ],
            },
          ),
        ],
      )),
    ]);
    const goal = '去白桦林那天和随后三天各走了多少步？';
    final loop = await session(provider);
    expect(TaskLoop.maxCalls, 20);
    final previous = <String, List<AgentTaskStep>>{};
    var result = await loop.run(goal);
    for (final day in [5, 6, 7]) {
      expect(result.stop, LoopStop.revision);
      expect(loop.proposingExtra, isTrue);
      expect(provider.requests.toString(), isNot(contains('${4000 + day}')));
      previous[loop.taskId] = await repo.agent.taskSteps(loop.taskId);
      result = await loop.run(goal, approveRevision: true);
      expect(loop.callsLeft, 20 - provider.requests.length);
    }
    expect(result.stop, LoopStop.answered);
    expect(result.citations, hasLength(4));
    expect(result.citations.last.quote, contains('4007'));
    expect(loop.callsLeft, 11);
    expect(previous, hasLength(3));
    for (final entry in previous.entries) {
      expect(await repo.agent.taskSteps(entry.key), entry.value);
    }
    expect((await repo.agent.taskSteps(loop.taskId)), hasLength(5));
  });

  test('已完成一次补查后仍拒绝再次查询相同的记录范围', () async {
    final provider = _Script([
      _next,
      _change([_tomorrow]),
      _change([_tomorrow]),
    ]);
    final loop = await session(provider);
    expect((await loop.run(_later)).stop, LoopStop.revision);
    final result = await loop.run(_later, approveRevision: true);
    expect(result.stop, LoopStop.incomplete);
    expect(loop.proposingExtra, isFalse);
    expect(await repo.agent.tasks(), hasLength(2));
    expect(provider.requests, hasLength(3));
  });

  test('已完成任务建议补查，取消或撤权都不创建后续任务', () async {
    final loop = await session(
      _Script([
        _next,
        _change([_tomorrow]),
      ]),
    );
    expect((await loop.run(_later)).stop, LoopStop.revision);
    loop.cancel();
    await expectLater(
      loop.run(_later, approveRevision: true),
      throwsA(isA<AgentProviderCancelled>()),
    );
    final other = await session(
      _Script([
        _change([_tomorrow]),
      ]),
    );
    expect((await other.run(_later)).stop, LoopStop.revision);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['record-4'],
    );
    await expectLater(
      other.run(_later, approveRevision: true),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repo.agent.tasks(), hasLength(1));
    expect((await repo.agent.task(task)).status, AgentTaskStatus.succeeded);
  });

  test('补查归一化默认日期后阻止重复读取', () async {
    final loop = await session(
      _Script([
        _next,
        _change([
          {'tool': 'query_life_metrics', 'fromStep': 1, 'dayOffset': 0},
        ]),
      ]),
    );
    expect((await loop.run(_goal)).stop, LoopStop.incomplete);
    expect(loop.proposingExtra, isFalse);
    expect(await repo.agent.tasks(), hasLength(1));
  });

  test(
    '在线合成验证，原计划完成后针对新目标提出增查并保留旧结果',
    () async {
      await LifeStore.of(repo).saveSteps(DateTime(2026, 6, 5), 4965);
      await AgentTaskRunner(repo.agent).run(task);
      final before = await repo.agent.taskSteps(task);
      final key = Platform.environment['DEEPSEEK_API_KEY'];
      if (key == null || key.isEmpty) fail('缺少运行时凭据');
      final provider = DeepSeekAgentProvider(
        apiKey: key,
        model: defaultDeepseekPolishModel,
        maxRetries: 0,
        maxOutputTokens: 950,
      );
      final loop = await TaskLoop.open(
        AgentRuntime(repo, provider: provider),
        thread,
        task,
      );
      const goal = '我去白桦林看日出那天和紧接着的第二天分别走了多少步？';
      final proposal = await loop.run(goal);
      expect(proposal.stop, LoopStop.revision);
      expect(loop.proposed, hasLength(1));
      expect(loop.proposed.single, contains('后一天'));
      final result = await loop.run(goal, approveRevision: true);
      expect(result.stop, LoopStop.answered);
      expect(result.text.replaceAll(',', ''), contains('4965'));
      expect(result.text.replaceAll(',', ''), contains('8132'));
      expect(await repo.agent.taskSteps(task), before);
      expect(loop.callsLeft, TaskLoop.maxCalls - 3);
    },
    skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test('独立核对能看到漏引的原文，纠正后不再重复附送', () async {
    final provider = _Script([
      _next,
      _reply('finish', '未查到步数。', [_source]),
      (
        content: null,
        toolCalls: [
          (
            id: 'review',
            name: 'review_task_answer',
            arguments: {
              'checks': [
                {
                  'goal': '步数',
                  'verdict': 'conflict',
                  'gap': '漏看已有读数',
                  'evidence': [1],
                },
              ],
            },
          ),
        ],
      ),
      _finish,
      _verified,
    ]);
    final result = await (await session(provider)).run(_goal);
    expect(result.stop, LoopStop.answered);
    final other = (provider.requests[2]['uncited'] as List).single;
    expect(provider.requests[3]['rejectedCitations'], [_source]);
    expect(provider.requests.last.containsKey('rejectedCitations'), isFalse);
    expect(other['step'], 2);
    expect(other['quote'], contains(_count));
    expect(
      other.keys,
      unorderedEquals(['step', 'source', 'sourceDay', 'quote']),
    );
    expect(provider.requests.last.containsKey('uncited'), isFalse);
    expect(result.text, _answer);
  });

  test('反证检查通过仍需只凭引文独立作答，缺依据不能交付', () async {
    final provider = _Script([
      _next,
      _reply('finish', _answer, [_source]),
      for (final isolated in [false, true])
        (
          content: null,
          toolCalls: [
            (
              id: 'v',
              name: 'review_task_answer',
              arguments: {
                if (!isolated) 'otherFindings': ['unused'],
                'checks': [
                  {
                    'goal': '步数',
                    'verdict': isolated ? 'missing' : 'supported',
                    'gap': isolated ? '缺少原始读数' : '',
                    'evidence': [1],
                  },
                ],
              },
            ),
          ],
        ),
      _finish,
      _verified,
    ]);
    final result = await (await session(provider)).run(_goal);
    expect(provider.requests[2]['uncited'], isNotEmpty);
    expect(provider.requests[3].containsKey('uncited'), isFalse);
    expect(provider.requests[3]['citations'], hasLength(1));
    expect(provider.requests[4]['reviewGap'], '缺少原始读数');
    expect(result.citations, hasLength(2));
    expect(result.stop, LoopStop.answered);
  });

  test('已有证据能纠正数字时，重新核对后仅交付修正结果', () async {
    const wrong = '走了 8312 步。';
    final provider = _Script([
      _next,
      _reply('finish', wrong, [_source, _metric]),
      _check('conflict', '数字与引文不一致。'),
      _finish,
      _verified,
    ]);
    final loop = await session(provider);
    final result = await loop.run(_goal);
    expect(result.stop, LoopStop.answered);
    expect(result.text, _answer);
    expect(provider.requests[3]['rejectedAnswer'], wrong);
    expect(provider.requests[4]['answer'], _answer);
    expect(provider.requests[4].toString(), isNot(contains(wrong)));
    expect(loop.callsLeft, TaskLoop.maxCalls - 5);
    await loop.verifyDelivery(result);
    await expectLater(
      loop.verifyDelivery((
        stop: result.stop,
        text: wrong,
        citations: result.citations,
      )),
      throwsA(isA<RecordConflict>()),
    );
    await repo.database.update('entries', {'allow_ai': 0});
    await expectLater(
      loop.verifyDelivery(result),
      throwsA(isA<RecordConflict>()),
    );
  });

  test('原样提交未通过的答案并交换引文顺序时，停止重复核对', () async {
    final provider = _Script([
      _next,
      _finish,
      _check('conflict', '日期不符。'),
      _reply('finish', _answer, [_metric, _source]),
    ]);
    final result = await (await session(provider)).run(_goal);
    expect(result.stop, LoopStop.incomplete);
    expect(result.text, '日期不符。');
    expect(provider.requests, hasLength(4));
  });

  test('复核后补查建议缺步骤时允许重新组织一次，不能直接执行', () async {
    final provider = _Script([
      _next,
      _finish,
      _check('missing', '还缺第二天。'),
      _reply('revise', '需要改查。'),
      _change([_tomorrow]),
    ]);
    final loop = await session(provider);
    final result = await loop.run(_later);
    expect(result.stop, LoopStop.revision);
    expect(loop.callsLeft, TaskLoop.maxCalls - 5);
    expect(loop.proposingExtra, isTrue);
    expect(loop.taskId, task);
    expect(await repo.agent.taskSteps(task), hasLength(2));
  });

  test('真实引文无法证明整段答案时，不展示推测', () async {
    final provider = _Script([
      _next,
      _reply('finish', '还骑行了十公里。', [_source, _metric]),
      _check('missing', '记录里没有骑行里程。'),
      _reply('partial', '没有可以核对的其他资料。'),
    ]);
    final result = await (await session(provider)).run(_goal);
    expect(result.stop, LoopStop.incomplete);
    expect(result.text, contains('没有骑行里程'));
    expect(result.text, isNot(contains('十公里')));
    expect(result.citations, isEmpty);
  });

  test(
    '在线合成验证，目标与原计划日期不一致，主动改查后一天',
    () async {
      await LifeStore.of(repo).saveSteps(DateTime(2026, 6, 5), 4965);
      final key = Platform.environment['DEEPSEEK_API_KEY'];
      if (key == null || key.isEmpty) fail('缺少运行时凭据');
      final provider = DeepSeekAgentProvider(
        apiKey: key,
        model: defaultDeepseekPolishModel,
        maxRetries: 0,
        maxOutputTokens: 850,
      );
      final loop = await TaskLoop.open(
        AgentRuntime(repo, provider: provider),
        thread,
        task,
      );
      final change = await loop.run(_later);
      expect(change.stop, LoopStop.revision);
      expect(loop.proposed, hasLength(1));
      expect(loop.proposed.single, contains('后一天'));
      final result = await loop.run(_later, approveRevision: true);
      expect(
        result.stop,
        LoopStop.answered,
        reason: '已使用 ${TaskLoop.maxCalls - loop.callsLeft} 轮',
      );
      expect(result.text.replaceAll(',', ''), contains('4965'));
      expect(
        result.citations.any((c) => c.step == 2 && c.quote.contains('4965')),
        isTrue,
      );
      expect(loop.callsLeft, TaskLoop.maxCalls - 3);
    },
    skip: Platform.environment['TIANLAI_LIVE_DEEPSEEK'] != '1',
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test('先在本机找手札，再依判断查当天步数，两段引文均可核对', () async {
    final provider = _Script([_next, _finish, _verified]);
    final loop = await session(provider);
    final progress = <(int, int)>[];
    final result = await loop.run(
      _goal,
      onProgress: (done, total) => progress.add((done, total)),
    );
    expect(result.stop, LoopStop.answered);
    expect(result.text, _answer);
    expect(result.citations.map((c) => c.step), [1, 2]);
    expect(result.citations.first.quote, contains(_entry));
    expect(result.citations.last.quote, contains(_count));
    expect(progress, [(1, 2), (2, 2)]);
    expect(provider.requests.map((r) => r['remaining']), [
      [2],
      [],
      null,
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
    expect(provider.requests[1]['observations'].toString(), contains(_count));
    expect(provider.requests.toString(), isNot(contains('record-4')));
    expect((await repo.agent.task(task)).status, AgentTaskStatus.succeeded);
    expect(loop.callsLeft, TaskLoop.maxCalls - 3);
  });

  test('追问时保留进度，补充后先交给模型判断并从第二步继续', () async {
    final provider = _Script([_ask, _next, _finish, _verified]);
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
      clarified,
    ]);
    expect(
      provider.requests[1]['observations'],
      provider.requests.first['observations'],
    );
    expect((await repo.agent.taskSteps(task)).first, steps.first);
    expect(loop.callsLeft, TaskLoop.maxCalls - 4);
  });

  test('部分结果保留可核对的原文，重开数据库后只继续剩余步骤', () async {
    final provider = _Script([
      _reply('partial', '找到日出的记录。', [_source]),
    ]);
    final result = await (await session(provider)).run(_goal);
    expect(result.stop, LoopStop.incomplete);
    expect(result.citations.single.quote, contains(_entry));
    final before = await repo.agent.taskSteps(task);
    expect(before.last.status, AgentTaskStepStatus.pending);
    await repo.close();
    await open();
    final resumed = _Script([_next, _finish, _verified]);
    final answer = await (await session(resumed)).run(_goal);
    expect(answer.stop, LoopStop.answered);
    expect(resumed.requests.first['remaining'], [2]);
    expect((await repo.agent.taskSteps(task)).first, before.first);
  });

  test('引文真实但归错步骤时不展示模型结论', () async {
    final provider = _Script([
      _next,
      _reply('finish', _answer, [
        {'step': 1, 'item': 2},
      ]),
    ]);
    await expectLater(
      (await session(provider)).run(_goal),
      throwsA(isA<AgentProviderFailure>()),
    );
    expect(provider.requests, hasLength(2));
  });

  for (final cancel in [true, false]) {
    test('首次判断期间${cancel ? '用户取消' : '撤回手札授权'}，不执行后续步骤也不追发', () async {
      final provider = _Script([_next, _finish, _verified]);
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
    final provider = _Script([_next, _finish, _verified]);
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
