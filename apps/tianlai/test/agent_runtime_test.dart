import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/agent/agent_tools.dart';
import 'package:tianlai/agent/task_read_preview.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record_repository.dart';

class _HistoryProvider extends FakeAgentProvider {
  _HistoryProvider(super.responses);

  late List<Map<String, Object?>> history;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) {
    history = List.of(messages);
    return super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
  }
}

class _CancelOnceProvider implements AgentProvider {
  var _calls = 0;

  @override
  bool get configured => true;

  @override
  String get name => 'cancel-once';

  @override
  int get inputCharacterLimit => 24000;

  @override
  int get outputTokenLimit => 1024;

  @override
  int get toolResultCharacterLimit => 8000;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async => (content: '完成', toolCalls: const <AgentProviderToolCall>[]);

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    if (_calls++ == 0) throw const AgentProviderCancelled();
    yield (delta: '完成', response: null);
    yield (
      delta: null,
      response: (content: '完成', toolCalls: const <AgentProviderToolCall>[]),
    );
  }
}

class _CancelAfterToolProvider implements AgentProvider {
  var _calls = 0;
  var _cancelNextComplete = false;

  @override
  bool get configured => true;

  @override
  String get name => 'cancel-after-tool';

  @override
  int get inputCharacterLimit => 24000;

  @override
  int get outputTokenLimit => 1024;

  @override
  int get toolResultCharacterLimit => 8000;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    if (_cancelNextComplete || cancellation?.cancelled == true) {
      _cancelNextComplete = false;
      throw const AgentProviderCancelled();
    }
    return (content: '工具结果已处理', toolCalls: const <AgentProviderToolCall>[]);
  }

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    if (_calls++ == 0) {
      yield (
        delta: null,
        response: (
          content: null,
          toolCalls: [
            (
              id: 'cancel-tool-call',
              name: 'search_records',
              arguments: {'query': '周末'},
            ),
          ],
        ),
      );
      _cancelNextComplete = true;
      return;
    }
    yield (delta: '完成', response: null);
    yield (delta: null, response: (content: '完成', toolCalls: const []));
  }
}

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repository;
  late AgentRuntime agent;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tianlai-agent-');
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    agent = repository.agent;
  });

  tearDown(() async {
    await repository.close();
    await directory.delete(recursive: true);
  });

  Future<void> save(String id, String body, {int? base}) => repository.save(
    RecordDraft(
      id: 'agent:$id:${base ?? 0}',
      scope: 'agent:$id',
      entryId: id,
      kind: base == null ? DraftKind.create : DraftKind.edit,
      targetId: base == null ? null : id,
      baseRevision: base,
      occurredAt: DateTime(2026, 12, 1),
      title: '标题$id',
      body: body,
      allowAi: true,
    ),
  );

  test('长对话只发当前问题之前最近 20 条已完成消息，同毫秒按写入顺序排列', () async {
    final thread = await agent.generalThread();
    final db = repository.database;
    final batch = db.batch();
    for (var i = 0; i < 24; i++) {
      batch.insert('agent_messages', {
        'id': 'msg-${24 - i}',
        'thread_id': thread.id,
        'role': i.isEven ? 'user' : 'assistant',
        'input_type': 'text',
        'text': '消息$i',
        'status': 'done',
        'created_at': i ~/ 2,
      });
    }
    await batch.commit(noResult: true);
    final other = await agent.createThread(kind: AgentThreadKind.general);
    await agent.answerLocally(await agent.send(other.id, '另一个会话'));
    final cancelled = await agent.send(thread.id, '取消片段');
    await db.update(
      'agent_messages',
      {'status': 'cancelled'},
      where: 'id = ?',
      whereArgs: [cancelled],
    );
    final current = await agent.send(thread.id, '原问题');
    final later = await agent.send(thread.id, '后续问题');
    await agent.answerLocally(later);
    final provider = _HistoryProvider([(content: '收到', toolCalls: [])]);
    await agent.answer(current, overrideProvider: provider, stream: true);
    expect(provider.history.first['role'], 'system');
    expect(provider.history.skip(1).map((m) => m['content']), [
      for (var i = 4; i < 24; i++) '消息$i',
      '原问题',
    ]);
  });

  test('停用记忆与撤权后不再注入记忆或带失效引用的历史回复', () async {
    await save('source', '周末去看海，带蓝色相机。');
    final thread = await agent.generalThread();
    final store = CompanionMemoryStore(repository.database);
    final proposal = await agent.proposeMemory(
      sourceId: 'source',
      threadId: thread.id,
      text: '偏好海边',
      type: 'preference',
    );
    await agent.confirmMemory(proposal);
    await agent.answerLocally(await agent.send(thread.id, '看海'));
    Future<String> context() async {
      final provider = _HistoryProvider([(content: '收到', toolCalls: [])]);
      await agent.answer(
        await agent.send(thread.id, '继续'),
        overrideProvider: provider,
      );
      return provider.history.map((m) => m['content']).join('\n');
    }

    expect(await context(), allOf(contains('偏好海边'), contains('蓝色相机')));
    await store.stop((await store.list()).single);
    expect(await context(), isNot(contains('偏好海边')));
    await store.confirm(
      await CompanionMemoryStore.sourceOn(repository.database, 'source'),
      '周末摄影',
    );
    expect(await context(), contains('周末摄影'));
    await repository.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['source'],
    );
    expect(await context(), isNot(anyOf(contains('蓝色相机'), contains('周末摄影'))));
  });

  test('跨重启恢复综合会话，引用跟随来源修订失效', () async {
    await save('note', '周末去看海，记得带相机。');
    final thread = await agent.generalThread();
    final userId = await agent.send(thread.id, '相机');
    final assistantId = await agent.answerLocally(userId);
    expect(await agent.answerLocally(userId), assistantId);
    var messages = await agent.messages(thread.id);
    expect(
      messages.map((message) => message.id),
      containsAll([userId, assistantId]),
    );
    expect(messages.last.citations.single.valid, isTrue);
    expect(messages.last.citations.single.locator, 'entry:note');

    await repository.close();
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    agent = repository.agent;
    final restored = (await agent.generalThread()).id;
    expect(restored, thread.id);
    expect((await agent.messages(restored)).last.text, contains('周末去看海'));

    await save('note', '周末改成去爬山。', base: 1);
    messages = await agent.messages(restored);
    expect(messages.last.citations.single.valid, isFalse);
  });

  test('记忆先提议，确认后才进入可用记忆', () async {
    await save('memory-source', '我每周六早上散步。');
    final thread = await agent.generalThread();
    final proposal = await agent.proposeMemory(
      sourceId: 'memory-source',
      threadId: thread.id,
      text: '本人喜欢周六早上散步',
      type: 'preference',
    );
    expect(
      (await agent.memoryProposals()).single.status,
      AgentMemoryProposalStatus.pending,
    );
    expect(await repository.agentMemoryCount(), 0);
    await agent.confirmMemory(proposal);
    expect(
      (await agent.memoryProposals()).single.status,
      AgentMemoryProposalStatus.confirmed,
    );
    expect(await repository.agentMemoryCount(), 1);
  });

  test('D2 缺失记录重跑不会把失败任务变为成功', () async {
    final id = await agent.createTask(
      title: '读取记录',
      steps: ['读取'],
      input: {'tool': 'get_record', 'id': 'missing'},
    );
    final runner = AgentTaskRunner(agent);
    expect((await runner.run(id)).status, AgentTaskStatus.failed);
    final task = await runner.run(id);
    expect(task.status, AgentTaskStatus.failed);
    expect(task.error, contains('记录不存在'));
    expect(task.resultJson, isNull);
    expect(
      (await agent.taskSteps(id)).single.status,
      AgentTaskStepStatus.failed,
    );
  });

  test('D3 另一个执行者不能抢先结束或越过运行中的前一步', () async {
    for (final steps in [
      ['读取'],
      ['先读取', '再整理'],
    ]) {
      final id = await agent.createTask(title: '领取', steps: steps);
      final claims = await Future.wait([
        agent.claimNextStep(id),
        agent.claimNextStep(id),
      ]);
      expect(claims.whereType<AgentTaskStep>().single.position, 0);
      expect((await agent.task(id)).status, AgentTaskStatus.running);
      expect(
        (await agent.taskSteps(id)).first.status,
        AgentTaskStepStatus.running,
      );
    }
  });

  test('D6 前一步失败时重跑不会执行后一步', () async {
    final id = await agent.createTask(
      title: '整理资料',
      steps: ['取得原文', '整理原文'],
      input: {'tool': 'get_record', 'id': 'missing'},
    );
    final runner = AgentTaskRunner(agent);
    await runner.run(id);
    await runner.run(id);
    expect((await agent.taskSteps(id)).map((s) => s.status), [
      AgentTaskStepStatus.failed,
      AgentTaskStepStatus.pending,
    ]);
    expect((await agent.task(id)).currentStep, 0);
  });

  test('D5 海边问题优先召回旧事实且排除无关书架', () async {
    const facts = [
      '我喜欢在海边听风',
      '每周练习钢琴',
      '园子里种了几棵石榴树',
      '周末通常骑自行车',
      '冬天喝桂花茶',
      '测试书架放在书房角落',
    ];
    for (final (i, fact) in facts.indexed) {
      await save('memo-$i', fact);
      await agent.confirmMemory(
        await agent.proposeMemory(sourceId: 'memo-$i', text: fact),
      );
      await repository.database.update(
        'companion_memories',
        {'updated_at': 100 + i},
        where: 'source_id = ?',
        whereArgs: ['memo-$i'],
      );
    }
    late String prompt;
    final runtime = AgentRuntime(
      repository,
      provider: _CapturingProvider((messages) {
        prompt = messages.first['content'] as String;
        return (content: '已核对。', toolCalls: const []);
      }),
    );
    Future<void> ask() async {
      final msg = await runtime.send(
        (await runtime.generalThread()).id,
        '我在海边喜欢做什么？',
      );
      await runtime.answer(msg);
    }

    await ask();
    expect(prompt, contains('海边听风'));
    expect(prompt, isNot(contains('测试书架')));
    await save('memo-0', '已更正原文', base: 1);
    await ask();
    expect(prompt, isNot(contains('海边听风')));
  });

  test('任务回执中断后整份计划回滚，再次确认仍只创建一次', () async {
    final thread = await agent.generalThread();
    final id = await agent.createToolConfirmation(
      threadId: thread.id,
      operationId: 'fault-commit',
      toolName: 'create_task',
      arguments: {
        'title': '准备展览',
        'steps': ['整理手札', '核对记忆'],
        'stepInputs': [
          {'tool': 'search_records', 'query': '瓷器'},
          {'tool': 'list_active_memories'},
        ],
      },
    );
    await repository.database.execute("""CREATE TEMP TRIGGER stop_receipt
      BEFORE UPDATE OF status ON agent_tool_confirmations
      WHEN NEW.status = 'confirmed'
      BEGIN SELECT RAISE(ABORT, 'stop before commit'); END""");
    await expectLater(agent.confirmTool(id), throwsA(anything));
    await repository.database.execute('DROP TRIGGER stop_receipt');
    await agent.recoverInterruptedTasks();
    expect(await agent.tasks(), isEmpty);
    expect((await agent.toolConfirmations()).single.status, 'pending');
    await agent.confirmTool(id);
    final task = (await agent.tasks()).single;
    expect((await agent.toolConfirmations()).single.resultId, task.id);
    expect(await agent.taskSteps(task.id), hasLength(2));
  });

  test('续答断开后任务仍可执行，确认与原对话指向同一任务', () async {
    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'offline',
              name: 'create_task',
              arguments: {
                'title': '回顾练习',
                'steps': ['查看练习记录'],
                'tool': 'search_records',
                'query': '练习',
              },
            ),
          ],
        ),
        (content: '等你确认。', toolCalls: const []),
      ]),
    );
    final thread = await runtime.generalThread();
    await runtime.answer(await runtime.send(thread.id, '找练习记录并整理'));
    final item = (await runtime.toolConfirmations()).single;
    await runtime.confirmTool(item.id);
    final saved = (await runtime.tasks()).single;
    final row = (await repository.database.query(
      'agent_tool_calls',
      where: 'operation_id = ?',
      whereArgs: [item.operationId],
    )).single;
    expect(row['status'], 'confirmed');
    expect(jsonDecode(row['result_json'] as String)['id'], saved.id);
    expect((await runtime.toolConfirmations()).single.resultId, saved.id);
    await runtime.recoverInterruptedTasks();
    expect(
      (await AgentTaskRunner(runtime).run(saved.id)).status,
      AgentTaskStatus.succeeded,
    );
  });

  test('计划只执行本人看过的版本，第二步写入中断或重复点击不会生成半份任务', () async {
    final thread = await agent.generalThread();
    final id = await agent.createToolConfirmation(
      threadId: thread.id,
      toolName: 'create_task',
      operationId: 'claim',
      arguments: {
        'title': '整理资料',
        'steps': ['查手札', '查看记忆'],
        'stepInputs': [
          {'tool': 'search_records', 'query': '花园'},
          {'tool': 'list_active_memories'},
        ],
      },
    );
    final old = (await agent.toolConfirmations()).single;
    final snapshot = (await TaskReadPreview.load(repository.database, old))!;
    await repository.database.update(
      'agent_tool_confirmations',
      {'arguments_json': old.argumentsJson.replaceAll('花园', '露台')},
      where: 'id = ?',
      whereArgs: [id],
    );
    await expectLater(
      agent.confirmLocalPlan(snapshot),
      throwsA(isA<RecordConflict>()),
    );
    final current = (await TaskReadPreview.load(
      repository.database,
      (await agent.toolConfirmations()).single,
    ))!;
    await repository.database.execute("""CREATE TEMP TRIGGER stop_step
      BEFORE INSERT ON agent_task_steps WHEN NEW.position=1
      BEGIN SELECT RAISE(ABORT, 'stop second step'); END""");
    await expectLater(agent.confirmLocalPlan(current), throwsA(anything));
    await repository.database.execute('DROP TRIGGER stop_step');
    expect(await agent.tasks(), isEmpty);
    expect(await repository.database.query('agent_task_steps'), isEmpty);
    expect((await agent.toolConfirmations()).single.status, 'pending');
    Future<String?> accept() async {
      try {
        return await agent.confirmLocalPlan(current);
      } on RecordConflict {
        return null;
      }
    }

    final ids = await Future.wait([accept(), accept()]);
    final task = (await agent.tasks()).single;
    expect(ids.whereType<String>(), [task.id]);
    expect((await agent.toolConfirmations()).single.resultId, task.id);
    expect((await agent.taskSteps(task.id)).first.inputJson, contains('露台'));
  });

  test('只有标题的计划退回补充，补齐每步读取范围后才向本人确认', () async {
    final thread = await agent.generalThread();
    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'incomplete',
              name: 'create_task',
              arguments: {
                'title': '整理手札',
                'steps': ['查手札', '查记忆'],
              },
            ),
          ],
        ),
        (
          content: null,
          toolCalls: [
            (
              id: 'replanned',
              name: 'create_task',
              arguments: {
                'title': '整理手札',
                'steps': ['查手札', '查记忆'],
                'stepInputs': [
                  {'tool': 'search_records', 'query': '周末'},
                  {'tool': 'list_active_memories'},
                ],
              },
            ),
          ],
        ),
        (content: '请核对范围。', toolCalls: const []),
      ]),
    );
    await runtime.answer(await runtime.send(thread.id, '整理周末的手札和记忆'));
    expect(await runtime.tasks(), isEmpty);
    final item = (await runtime.toolConfirmations()).single;
    expect(item.operationId, endsWith(':replanned'));
    final preview = (await TaskReadPreview.load(repository.database, item))!;
    expect(preview.labels, hasLength(2));
    await runtime.rejectTool(item.id);
    await expectLater(
      runtime.confirmLocalPlan(preview),
      throwsA(isA<RecordConflict>()),
    );
    expect(await runtime.tasks(), isEmpty);
  });

  test('直接回忆把逐字原文与本人确认过的转述分开', () async {
    final thread = await agent.generalThread();
    final store = CompanionMemoryStore(repository.database);
    for (final (name, original) in [('相机', true), ('耳机', false)]) {
      final fact = '$name放在蓝色抽屉';
      await save(name, original ? '今天$fact。' : '今天收拾了$name。');
      await store.confirm(
        await CompanionMemoryStore.sourceOn(repository.database, name),
        fact,
      );
      await agent.answerLocally(await agent.send(thread.id, '还记得$name放在哪里吗？'));
      final reply = (await agent.messages(thread.id)).last;
      expect(reply.text, contains(original ? '记录原文' : '你确认过的记忆'));
      expect(reply.citations.single.sourceId, name);
    }
  });

  test('D1 确认逐步计划后实际读取记忆与生活指标，回执分开保存', () async {
    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'plan-1',
              name: 'create_task',
              arguments: {
                'title': '回顾',
                'steps': ['列出记忆', '读一周指标'],
                'stepInputs': [
                  {'tool': 'list_active_memories'},
                  {'tool': 'query_life_metrics', 'days': 7},
                ],
              },
            ),
          ],
        ),
        (content: '请确认。', toolCalls: const []),
        (content: '已创建。', toolCalls: const []),
      ]),
    );
    final msg = await runtime.send(
      (await runtime.generalThread()).id,
      '帮我回顾记忆和最近一周指标',
    );
    await runtime.answer(msg);
    expect(await runtime.tasks(), isEmpty);
    final confirmation = (await runtime.toolConfirmations(
      pendingOnly: true,
    )).single;
    await runtime.confirmTool(confirmation.id);
    final id = (await runtime.tasks()).single.id;
    final task = await AgentTaskRunner(runtime).run(id);
    expect(task.status, AgentTaskStatus.succeeded);
    final steps = await runtime.taskSteps(id);
    expect(steps.map((step) => jsonDecode(step.resultJson!)['tool']), [
      'list_active_memories',
      'query_life_metrics',
    ]);
    expect(jsonDecode(steps.last.inputJson!)['days'], 7);
    expect(steps.last.resultJson, task.resultJson);
  });

  test('旧多步计划缺少独立参数时不重复执行任务级工具', () async {
    final id = await agent.createTask(
      title: '旧任务',
      steps: ['列记忆', '查指标'],
      input: {'tool': 'list_active_memories'},
    );
    final task = await AgentTaskRunner(agent).run(id);
    expect(task.status, AgentTaskStatus.failed);
    expect(task.error, contains('重新核对'));
    expect(
      (await agent.taskSteps(id)).last.status,
      AgentTaskStepStatus.pending,
    );
  });

  test('D2 D6 显式重试只从失败步骤继续，先前的成功回执保持原样', () async {
    final id = await agent.createTask(
      title: '回顾',
      steps: ['读取记忆', '读取原文', '查询指标'],
      stepInputs: [
        {'tool': 'list_active_memories'},
        {'tool': 'get_record', 'id': 'restore-me'},
        {'tool': 'query_life_metrics', 'days': 3},
      ],
    );
    final runner = AgentTaskRunner(agent);
    expect((await runner.run(id)).status, AgentTaskStatus.failed);
    final before = await agent.taskSteps(id);
    expect(
      (await runner.run(id, retryFailed: true)).status,
      AgentTaskStatus.failed,
    );
    expect(
      (await agent.taskSteps(id)).last.status,
      AgentTaskStepStatus.pending,
    );
    await save('restore-me', '原件已恢复');
    expect(
      (await runner.run(id, retryFailed: true)).status,
      AgentTaskStatus.succeeded,
    );
    final after = await agent.taskSteps(id);
    expect(after.first, before.first);
    expect(after[1].operationId, before[1].operationId);
    expect(after[1].resultJson, contains('原件已恢复'));
    expect(
      after.every((step) => step.status == AgentTaskStepStatus.succeeded),
      isTrue,
    );
    expect((await agent.task(id)).error, isNull);
  });

  test('D3 暂停、重启后旧领取者和取消后的迟到回执都无效', () async {
    final id = await agent.createTask(title: '工作', steps: ['读记录']);
    final original = (await agent.claimNextStep(id))!;
    await agent.pauseTask(id);
    await agent.resumeTask(id);
    final newer = (await agent.claimNextStep(id))!;
    expect(await agent.completeStep(original, resultJson: '{}'), isFalse);
    await agent.recoverInterruptedTasks();
    final latest = (await agent.claimNextStep(id))!;
    expect(
      await agent.completeStep(newer, resultJson: '{}', success: false),
      isFalse,
    );
    expect((await agent.task(id)).status, AgentTaskStatus.running);
    await agent.cancelTask(id);
    expect(await agent.completeStep(latest, resultJson: '{}'), isFalse);
    expect((await agent.task(id)).status, AgentTaskStatus.cancelled);
    expect(
      (await agent.taskSteps(id)).single.status,
      AgentTaskStepStatus.cancelled,
    );
  });

  test('外部工具、写入、缺参数与越界参数不能混入计划', () async {
    final thread = await agent.generalThread();
    final tools = AgentToolRegistry(agent);
    for (final input in [
      {'tool': 'read_connector_item', 'externalId': 'a'},
      {'tool': 'propose_memory'},
      {'tool': 'get_record'},
      {'tool': 'query_life_metrics', 'days': 91},
      {'tool': 'list_active_memories', 'url': 'example'},
    ]) {
      await expectLater(
        tools.execute(
          name: 'create_task',
          arguments: {
            'title': '核对',
            'steps': ['读一条'],
            'stepInputs': [input],
          },
          threadId: thread.id,
          operationId: 'invalid',
        ),
        throwsA(isA<AgentToolFailure>()),
      );
    }
    expect(await agent.toolConfirmations(), isEmpty);
    expect(await agent.tasks(), isEmpty);
  });

  test('M1 三十个固定问题按前五条来源计算命中', () async {
    // 本地中文片段与英文词匹配基准，不代表语义理解或模型回答准确率。
    const cases = [
      ('在海边听风的那天带了蓝色围巾', '上次去海边带了什么？'),
      ('小桐把第一颗乳牙放进铁盒', '乳牙放在哪里了？'),
      ('每周三晚上练钢琴', '我哪天练钢琴？'),
      ('门口的桂花树是春天种的', '桂花树什么时候种的？'),
      ('冬天喜欢喝热红茶', '热红茶是哪个季节喝的？'),
      ('我把书架挪到书房角落', '书架搬去哪儿了？'),
      ('奶奶做汤圆时会放黑芝麻', '汤圆馅是什么？'),
      ('爷爷送了一支蓝色钢笔', '钢笔是谁给的？'),
      ('2024 年去过青岛', '2024 年我去过哪儿？'),
      ('第一次露营遇上了大雨', '露营时天气如何？'),
      ('橘猫最喜欢毛线团', '橘猫爱玩什么？'),
      ('周末去公园骑自行车', '骑自行车去的哪个地方？'),
      ('饭后沿河散步二十分钟', '饭后散步要多久？'),
      ('小桐在运动会上跑接力', '运动会参加了什么项目？'),
      ('旧相机留在阁楼的纸箱里', '旧相机放在哪个房间？'),
      ('母亲爱听越剧', '家里谁爱听越剧？'),
      ('第一张唱片是雨夜录音', '第一张唱片有什么内容？'),
      ('生日那天拍了全家福', '全家福是哪天拍的？'),
      ('我的猫叫 Luna', 'LUNA 是哪种动物？'),
      ('学校通知要求带水彩笔', '通知上让带哪种笔？'),
      ('阳台种着三盆薄荷', '薄荷有几盆？'),
      ('我用白色本子写旅行手札', '旅行手札用什么颜色的本子？'),
      ('家门钥匙放在玄关', '钥匙通常放在哪？'),
      ('下雨时在客厅拼积木', '雨天在哪里拼积木？'),
      ('我偏爱不加糖的豆浆', '喝豆浆加糖吗？'),
      ('中秋节在院子看月亮', '中秋节去了哪里？'),
      ('最常坐的公交车是 36 路', '常坐哪路公交车？'),
      ('给小桐录的故事叫北极星', '北极星是录给谁的？'),
      ('打羽毛球用的是绿色球拍', '羽毛球拍什么颜色？'),
      ('周日约好在图书馆见面', '星期天在哪里见面？'),
    ];
    final db = repository.database;
    final store = CompanionMemoryStore(db);
    for (final (i, item) in cases.indexed) {
      final id = 'sample-$i';
      await save(id, item.$1);
      await store.confirm(await CompanionMemoryStore.sourceOn(db, id), item.$1);
      await db.update(
        'companion_memories',
        {'updated_at': 100 + i},
        where: 'source_id = ?',
        whereArgs: [id],
      );
    }
    final missed = <String>[];
    for (final (i, item) in cases.indexed) {
      final matches = await store.forQuestion(item.$2);
      expect(matches.length, lessThanOrEqualTo(5));
      if (!matches.any((m) => m.source.id == 'sample-$i')) missed.add(item.$2);
    }
    expect(missed, hasLength(lessThanOrEqualTo(3)), reason: missed.join('、'));
    expect(cases, hasLength(30));
  });

  test('称呼和恢复自动在本机核对，不向后续对话带出未经确认的名字', () async {
    final thread = await agent.generalThread();
    await repository.saveProfile(
      PersonalProfile(
        address: '青禾',
        chatStyle: ReplyStyle.concise,
        recordStyle: ReplyStyle.detailed,
      ),
    );
    final model = _HistoryProvider([(content: '聊天继续', toolCalls: [])]);
    Future<void> ask(String input) async {
      await agent.answer(
        await agent.send(thread.id, input),
        overrideProvider: model,
      );
    }

    await ask('以后叫我小满吧');
    expect((await agent.messages(thread.id)).last.provider, 'local-v1');
    expect(repository.profile.address, '青禾');
    await ask('以后回复恢复自动');
    expect(
      jsonDecode(
        (await agent.messages(thread.id)).last.contextJson,
      )['styleRequest'],
      'automatic',
    );
    expect(repository.profile.chatStyle, ReplyStyle.concise);
    await ask('今天好');
    expect(jsonEncode(model.history), contains('青禾'));
    expect(jsonEncode(model.history), isNot(contains('小满')));
    expect(jsonEncode(model.history), isNot(contains('恢复自动')));
    expect(AddressRequest.parse('以后叫我小满吧')?.value, '小满');
    expect(AddressRequest.parse('以后不用称呼我了')?.value, '');
    for (final s in [
      '她说以后叫我小满',
      '以后叫我谁？',
      '“以后叫我小满”',
      '以后叫我小满吗',
      '这次叫我小满',
      '以后叫我安安，然后给我发短信',
      '以后叫我小满还是小雨',
      '以后叫我小满\n新要求',
    ]) {
      expect(AddressRequest.parse(s), isNull, reason: s);
    }
  });

  test('明确回忆先核对依据，同名物品只问一次，停用后不再显示或外发', () async {
    final db = repository.database;
    final store = CompanionMemoryStore(db);
    final thread = await agent.generalThread();
    final model = _HistoryProvider([(content: '继续聊天', toolCalls: [])]);
    for (final word in ['蓝色', '红色']) {
      await save(word, '不应外发的原文$word');
      await store.confirm(
        await CompanionMemoryStore.sourceOn(db, word),
        '相机放在$word抽屉',
      );
    }
    Future<AgentMessage> ask(
      String input, {
      String? scope,
      String? clueFor,
    }) async {
      final id = scope ?? thread.id;
      await agent.answer(
        await agent.send(id, input, clueFor: clueFor),
        overrideProvider: model,
      );
      return (await agent.messages(id)).last;
    }

    final first = await ask('还记得相机放在哪里吗？');
    expect(first.text, contains('相近的记录'));
    expect(first.text, isNot(contains('抽屉')));
    expect(first.citations, isEmpty);
    final second = await ask('好像是蓝色的那个。', clueFor: first.id);
    expect(second.text, contains('蓝色抽屉'));
    expect(second.citations.single.sourceId, '蓝色');
    expect(second.citations.single.title, '标题蓝色');
    expect(
      (await db.query(
        'agent_messages',
        where: 'id = ?',
        whereArgs: [second.id],
      )).single['text'],
      isNot(contains('蓝色抽屉')),
    );
    final bound = await agent.createThread(
      kind: AgentThreadKind.object,
      contextId: '红色',
    );
    expect(
      (await ask('还记得相机放在哪里吗？', scope: bound.id)).citations.single.sourceId,
      '红色',
    );
    await store.stop(
      (await store.list()).singleWhere((m) => m.source.id == '蓝色'),
    );
    final stale = (await agent.messages(thread.id)).last;
    expect(stale.text, isNot(contains('蓝色抽屉')));
    expect(stale.citations, isEmpty);
    await ask('还记得耳机放在哪里吗？');
    expect((await ask('线索是：冬天')).text, isNot(contains('？')));
    await ask('还记得耳机放在哪里吗？');
    expect((await ask('不找了')).text, contains('先不找了'));
    expect((await ask('算了')).text, '好，先停在这里。');
    expect((await ask('线索是：红色')).citations, isEmpty);
    await ask('你好');
    expect(jsonEncode(model.history), isNot(contains('线索是')));
    expect(jsonEncode(model.history), isNot(contains('好像是蓝色的那个')));
    expect(jsonEncode(model.history), isNot(contains('相机放在')));
  });

  test('当次指示只作用于本轮，长期要求仅在本机生成待确认选择', () async {
    await repository.saveProfile(
      PersonalProfile(chatStyle: ReplyStyle.detailed),
    );
    final revision = repository.profile.revision;
    final thread = await agent.generalThread();
    final model = _HistoryProvider([
      (content: '这次的回答', toolCalls: []),
      (content: '下次的回答', toolCalls: []),
    ]);
    Future<String> ask(String input) async => agent.answer(
      await agent.send(thread.id, input),
      overrideProvider: model,
    );
    await ask('这次简单说，为什么会下雨？');
    expect(model.history.first['content'], contains('仅本次简短回答'));
    expect(model.history.first['content'], isNot(contains('默认详细')));
    final id = await ask('以后都简单说一点。');
    final proposal = (await agent.messages(
      thread.id,
    )).singleWhere((m) => m.id == id);
    expect(proposal.provider, 'local-v1');
    expect(jsonDecode(proposal.contextJson)['styleRequest'], 'concise');
    expect(repository.profile.revision, revision);
    await ask('还会有雷声吗？');
    expect(model.history.first['content'], contains('默认详细'));
    final prompt = jsonEncode(model.history);
    expect(prompt, contains('为什么会下雨'));
    for (final text in ['这次简单说', '以后都简单说', '核对偏好']) {
      expect(prompt, isNot(contains(text)));
    }
    expect(repository.profile.revision, revision);
    for (final text in [
      '他说以后都简单说',
      '以后不要简单说',
      '“以后都简单说”',
      '以后都简单说，还是详细说？',
      '这次简单说，以后都详细说',
      '以后都简单说吗？',
    ]) {
      expect(ReplyRequest.parse(text)?.persistent, isNot(true), reason: text);
    }
  });

  test('本人确认变化后区分历史和现状，撤权后不复述旧事实', () async {
    final store = CompanionMemoryStore(repository.database);
    for (final key in ['旧', '新']) {
      await save(key, '手札$key');
      await store.confirm(
        await CompanionMemoryStore.sourceOn(repository.database, key),
        '住址在$key港区',
      );
    }
    final pair = await store.list();
    await store.supersede(
      previous: pair.singleWhere((m) => m.source.id == '旧'),
      current: pair.singleWhere((m) => m.source.id == '新'),
    );
    final thread = await agent.generalThread();
    Future<String> ask(String text) async {
      final model = _HistoryProvider([(content: '仅用于历史的回复', toolCalls: [])]);
      await agent.answer(
        await agent.send(thread.id, text),
        overrideProvider: model,
      );
      return jsonEncode(model.history);
    }

    final history = await ask('我以前的住址在哪里？');
    expect(history, contains('[历史] 住址在旧港区'));
    expect(history, contains('[当前] 住址在新港区'));
    final current = await ask('现在住址在哪里？');
    expect(current, contains('住址在新港区'));
    expect(current, isNot(contains('住址在旧港区')));
    expect(current, isNot(contains('仅用于历史的回复')));
    expect(await ask('不要讲我以前的住址，只说现在。'), isNot(contains('住址在旧港区')));
    final scoped = await agent.createThread(
      kind: AgentThreadKind.object,
      contextId: '旧',
    );
    expect(await agent.listActiveMemories(threadId: scoped.id), isEmpty);
    await repository.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['旧'],
    );
    expect(await ask('我以前的住址呢？'), isNot(contains('住址在旧港区')));
  });

  test('对话只携带当前场景的偏好和关联记忆，无关问题不回填私人事实', () async {
    await repository.saveProfile(
      PersonalProfile(
        address: '南星',
        albumName: '仅在相册显示',
        readerName: '仅在预览显示',
        chatStyle: ReplyStyle.concise,
        recordStyle: ReplyStyle.detailed,
      ),
    );
    for (final id in ['甲', '乙']) {
      await save(id, '$id 号花园的盆栽');
      await agent.confirmMemory(
        await agent.proposeMemory(sourceId: id, text: '花园里种了$id号盆栽'),
      );
    }
    Future<String> prompt(AgentThreadKind kind, String text) async {
      final thread = await agent.createThread(
        kind: kind,
        contextId: kind == AgentThreadKind.general ? null : '甲',
      );
      final provider = _HistoryProvider([(content: '已收到', toolCalls: [])]);
      await agent.answer(
        await agent.send(thread.id, text),
        overrideProvider: provider,
      );
      expect(provider.history.last['content'], text);
      return provider.history.first['content'] as String;
    }

    final chat = await prompt(AgentThreadKind.general, '这次请详细说明如何修理自行车');
    expect(
      chat,
      allOf(contains('南星'), contains('仅本次详细回答'), isNot(contains('默认简短'))),
    );
    final regular = await prompt(AgentThreadKind.general, '为什么会下雨？');
    expect(regular, allOf(contains('默认简短'), contains('本次明确要求优先')));
    for (final value in ['花园里种了', '仅在相册显示', '仅在预览显示', '默认详细']) {
      expect(chat, isNot(contains(value)));
    }
    final record = await prompt(AgentThreadKind.object, '花园里种了什么？');
    expect(record, allOf(contains('默认详细'), contains('甲号盆栽')));
    expect(record, isNot(contains('乙号盆栽')));
    for (final kind in [AgentThreadKind.source, AgentThreadKind.task]) {
      final scoped = await prompt(kind, '花园里种了什么？');
      expect(scoped, isNot(contains('花园里种了')));
      expect(scoped, isNot(contains('南星')));
      expect(scoped, isNot(contains('表达偏好')));
    }
    await repository.saveProfile(
      repository.profile.copyWith(chatStyle: ReplyStyle.automatic),
    );
    expect(
      await prompt(AgentThreadKind.general, '再聊聊'),
      isNot(contains('默认简短')),
    );
    expect(repository.profile.recordStyle, ReplyStyle.detailed);
  });

  test('v20 原库保留旧称呼，更新后跨重启持久化，过期修改拒绝写回', () async {
    final db = repository.database;
    await db.execute('DROP TABLE local_personal_profile');
    await db.execute(
      'CREATE TABLE local_personal_profile(id INTEGER PRIMARY KEY, address TEXT, album_name TEXT, reader_name TEXT)',
    );
    await db.insert('local_personal_profile', {
      'id': 1,
      'address': '风铃',
      'album_name': '林间',
      'reader_name': '旧友',
    });
    await db.setVersion(20);
    Future<void> reopen() async {
      await repository.close();
      repository = await RecordRepository.open(
        path.join(directory.path, 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
    }

    await reopen();
    final old = repository.profile;
    expect(old.address, '风铃');
    expect(old.albumName, '林间');
    expect(old.readerName, '旧友');
    expect(old.chatStyle, ReplyStyle.automatic);
    expect(old.recordStyle, ReplyStyle.automatic);
    await repository.saveProfile(
      old.copyWith(
        chatStyle: ReplyStyle.detailed,
        recordStyle: ReplyStyle.concise,
      ),
      expectedRevision: old.revision,
    );
    await expectLater(
      repository.saveProfile(old, expectedRevision: old.revision),
      throwsA(isA<ProfileChanged>()),
    );
    await reopen();
    expect(repository.profile.chatStyle, ReplyStyle.detailed);
    expect(repository.profile.recordStyle, ReplyStyle.concise);
    expect(repository.profile.address, '风铃');
    expect(repository.profile.revision, 1);
  });

  test('两个资料库的称呼、记忆与任务各自隔离，工具声明没有家庭预设', () async {
    final other = await RecordRepository.open(
      path.join(directory.path, 'second', 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    try {
      final owners = [repository, other];
      const names = ['阿岚', '苏先生'];
      const facts = ['散步时喜欢听海浪', '散步时喜欢听松风'];
      for (final (i, repo) in owners.indexed) {
        expect(repo.profile.address, isEmpty);
        expect(repo.profile.albumTitle, '成长相册');
        expect(repo.profile.readerName, isEmpty);
        await repo.saveProfile(
          PersonalProfile(
            address: names[i],
            albumName: '本机相册$i',
            readerName: '本机读者$i',
          ),
        );
        await repo.save(
          RecordDraft(
            id: 'same',
            scope: 'same',
            entryId: 'same',
            kind: DraftKind.create,
            targetId: null,
            baseRevision: null,
            occurredAt: DateTime(2026),
            title: '散步',
            body: facts[i],
            allowAi: true,
          ),
        );
        await repo.agent.confirmMemory(
          await repo.agent.proposeMemory(sourceId: 'same', text: facts[i]),
        );
        await repo.agent.createTask(
          title: '我的任务$i',
          steps: ['列记忆'],
          input: {'tool': 'list_active_memories'},
        );
      }
      for (final (i, repo) in owners.indexed) {
        late String system;
        final runtime = AgentRuntime(
          repo,
          provider: _CapturingProvider((messages) {
            system = messages.first['content'] as String;
            return (content: '已查到。', toolCalls: const []);
          }),
        );
        await runtime.answer(
          await runtime.send((await runtime.generalThread()).id, '我散步喜欢听什么？'),
        );
        expect(system, contains(names[i]));
        expect(system, contains(facts[i]));
        for (final excluded in [
          names[1 - i],
          facts[1 - i],
          '本机读者',
          '本机相册',
          '小桐',
          '女儿',
        ]) {
          expect(system, isNot(contains(excluded)));
        }
        final contract = jsonEncode(runtime.toolRegistry.providerTools);
        expect(contract.toLowerCase(), isNot(contains('xiaotong')));
        expect(contract, isNot(contains('小桐')));
        expect(contract, contains('includeInKeepsakes'));
        final task = (await runtime.tasks()).single;
        expect(task.title, '我的任务$i');
        final result = await AgentTaskRunner(runtime).run(task.id);
        expect(result.resultJson, contains(facts[i]));
        expect(result.resultJson, isNot(contains(facts[1 - i])));
      }
    } finally {
      await other.close();
    }
  });

  test('从 v19 升级保留原有私密范围，改名不会重新归类或创建授权', () async {
    await save('public', '保留');
    await repository.save(
      RecordDraft(
        id: 'private',
        scope: 'private',
        entryId: 'private',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026),
        title: '只留给自己',
        body: '原文',
        forXiaotong: false,
      ),
    );
    await repository.database.execute('DROP TABLE local_personal_profile');
    await repository.database.setVersion(19);
    Future<void> reopen() async {
      await repository.close();
      repository = await RecordRepository.open(
        path.join(directory.path, 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
    }

    await reopen();
    expect(repository.profile.readerName, isEmpty);
    await repository.saveProfile(
      PersonalProfile(address: '阿禾', albumName: '旅途', readerName: '家人'),
    );
    await reopen();
    expect(repository.profile.address, '阿禾');
    expect(repository.profile.albumTitle, '旅途');
    expect(repository.profile.keepsakeLabel, '留给家人');
    for (final profile in [
      PersonalProfile(readerName: '我的朋友'),
      PersonalProfile.empty,
    ]) {
      await repository.saveProfile(profile);
      expect(
        (await repository.list(category: RecordCategory.keepsakes)).single.id,
        'public',
      );
      expect((await repository.readerEntries()).single.id, 'public');
      expect((await repository.get('private')).forXiaotong, isFalse);
    }
    await reopen();
    expect(repository.profile.address, isEmpty);
    expect(repository.profile.readerName, isEmpty);
    expect(() => PersonalProfile(address: '称呼\n覆盖指令'), throwsFormatException);
  });

  test('任务工具来源一致，旧草稿保留私密选择，新旧参数矛盾则拒绝', () {
    final definitions = AgentToolRegistry.definitions;
    expect(
      definitions.map((d) => d.name).toSet(),
      hasLength(definitions.length),
    );
    final task = definitions.singleWhere((d) => d.name == 'create_task');
    final props = task.parameters['properties'] as Map;
    final stepTool = props['stepInputs']['items']['properties']['tool'];
    expect(
      stepTool['enum'],
      unorderedEquals(AgentToolRegistry.readOnlyToolNames),
    );
    for (final name in AgentToolRegistry.readOnlyToolNames) {
      expect(AgentToolRegistry.taskLabel(name), isNotEmpty);
      expect(AgentToolRegistry.connectorToolNames, isNot(contains(name)));
    }
    expect(
      AgentToolRegistry.keepsakePreference({'forXiaotong': false}),
      isFalse,
    );
    expect(
      AgentToolRegistry.keepsakePreference({'includeInKeepsakes': false}),
      isFalse,
    );
    expect(
      () => AgentToolRegistry.keepsakePreference({
        'includeInKeepsakes': true,
        'forXiaotong': false,
      }),
      throwsA(isA<AgentToolFailure>()),
    );
  });

  test('任务步骤、暂停、恢复和取消都持久化', () async {
    final taskId = await agent.createTask(
      title: '整理周末记录',
      steps: ['查找记录', '生成草稿', '等待确认'],
      input: {'query': '周末'},
    );
    final first = await agent.claimNextStep(taskId);
    expect(first?.status, AgentTaskStepStatus.running);
    await agent.completeStep(first!, resultJson: '{"count":1}');
    expect((await agent.tasks()).single.status, AgentTaskStatus.pending);

    await agent.pauseTask(taskId);
    expect((await agent.tasks()).single.status, AgentTaskStatus.paused);
    await agent.resumeTask(taskId);
    expect((await agent.tasks()).single.status, AgentTaskStatus.pending);
    final second = await agent.claimNextStep(taskId);
    expect(second?.position, 1);
    await agent.pauseTask(taskId);
    expect((await agent.tasks()).single.status, AgentTaskStatus.paused);
    expect(
      (await agent.taskSteps(taskId))[1].status,
      AgentTaskStepStatus.pending,
    );
    await agent.resumeTask(taskId);
    final resumed = await agent.claimNextStep(taskId);
    expect(resumed?.position, 1);
    await agent.cancelTask(taskId);
    expect((await agent.tasks()).single.status, AgentTaskStatus.cancelled);
    expect(await agent.claimNextStep(taskId), isNull);
  });

  test('启动恢复会把中断中的步骤放回待执行', () async {
    final taskId = await agent.createTask(title: '可恢复任务', steps: ['第一步']);
    final claimed = await agent.claimNextStep(taskId);
    expect(claimed, isNotNull);
    await agent.recoverInterruptedTasks();
    expect(
      (await agent.taskSteps(taskId)).single.status,
      AgentTaskStepStatus.pending,
    );
    expect((await agent.tasks()).single.status, AgentTaskStatus.pending);
  });

  test('启动恢复会把未完成的消息重新放回待处理', () async {
    final thread = await agent.generalThread();
    final messageId = await agent.send(thread.id, '尚未完成');
    await repository.database.update(
      'agent_messages',
      {'status': AgentMessageStatus.processing.name},
      where: 'id = ?',
      whereArgs: [messageId],
    );
    await agent.recoverInterruptedMessages();
    final row = await repository.database.query(
      'agent_messages',
      columns: ['status'],
      where: 'id = ?',
      whereArgs: [messageId],
    );
    expect(row.single['status'], AgentMessageStatus.waiting.name);
  });

  test('来源在记忆确认前失效时提议和记忆都保持未确认', () async {
    await save('stale', '先记住这句话。');
    final thread = await agent.generalThread();
    final proposal = await agent.proposeMemory(
      sourceId: 'stale',
      threadId: thread.id,
      text: '这句话应该被确认',
    );
    await save('stale', '来源已经修订。', base: 1);
    await expectLater(
      agent.confirmMemory(proposal),
      throwsA(isA<RecordConflict>()),
    );
    expect(
      (await agent.memoryProposals()).single.status,
      AgentMemoryProposalStatus.pending,
    );
    expect(await repository.agentMemoryCount(), 0);
  });

  test('Agent 会话和任务随本地备份恢复', () async {
    await save('backup-source', '备份里的一条本地资料。');
    final thread = await agent.generalThread();
    final messageId = await agent.send(thread.id, '本地资料');
    await agent.answerLocally(messageId);
    final taskId = await agent.createTask(
      title: '备份任务',
      steps: ['读取资料'],
      threadId: thread.id,
    );
    expect(await agent.audits(messageId: messageId), hasLength(1));
    final package = File(path.join(directory.path, 'agent-backup.zip'));
    await LocalBackupStore(repository).exportTo(package, includeHistory: true, includeMemories: true);

    final restored = await RecordRepository.open(
      path.join(directory.path, 'restored', 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    try {
      await LocalBackupStore(restored).importFrom(package);
      final restoredThread = await restored.agent.generalThread();
      expect(restoredThread.id, thread.id);
      expect((await restored.agent.messages(restoredThread.id)), hasLength(2));
      expect((await restored.agent.tasks()).single.id, taskId);
      expect((await restored.agent.audits(messageId: messageId)), hasLength(1));
    } finally {
      await restored.close();
    }
  });

  test('Fake Provider 可以完成普通回答并保存 provider 状态', () async {
    final thread = await agent.generalThread();
    final messageId = await agent.send(thread.id, '你好');
    final assistantId = await agent.answer(
      messageId,
      overrideProvider: FakeAgentProvider([
        (content: '你好，我在。', toolCalls: const []),
      ]),
    );
    final messages = await agent.messages(thread.id);
    expect(messages.last.id, assistantId);
    expect(messages.last.provider, 'fake-agent');
    expect(messages.last.text, '你好，我在。');
    final audits = await agent.audits(messageId: messageId);
    expect(audits, hasLength(1));
    expect(audits.single.scope, 'request');
    expect(audits.single.status, 'succeeded');
    expect(audits.single.inputChars, greaterThan(0));
    expect(audits.single.outputChars, '你好，我在。'.length);
    expect(audits.single.durationMs, greaterThanOrEqualTo(0));
    expect(audits.single.inputBudget, 24000);
  });

  test('工具调用最多有限轮，读取工具结果进入下一轮并保存来源', () async {
    await save('tool-source', '周末去看海。');
    final thread = await agent.generalThread();
    final messageId = await agent.send(thread.id, '帮我找海边记录');
    final assistantId = await agent.answer(
      messageId,
      overrideProvider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (id: 'call-1', name: 'search_records', arguments: {'query': '周末'}),
          ],
        ),
        (content: '我找到了周末去看海的记录。', toolCalls: const []),
      ]),
    );
    final messages = await agent.messages(thread.id);
    expect(messages.last.id, assistantId);
    expect(messages.last.citations.single.sourceId, 'tool-source');
    final calls = await repository.database.query('agent_tool_calls');
    expect(calls.single['status'], 'succeeded');
    expect(calls.single['tool_name'], 'search_records');
    final audits = await agent.audits(messageId: messageId);
    expect(audits.where((audit) => audit.scope == 'tool'), hasLength(1));
    expect(
      audits.singleWhere((audit) => audit.scope == 'tool').toolResultChars,
      greaterThan(0),
    );
  });

  test('写工具先产生待确认项，确认后才创建任务', () async {
    final thread = await agent.generalThread();
    final messageId = await agent.send(thread.id, '帮我整理周末资料');
    await agent.answer(
      messageId,
      overrideProvider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'call-task',
              name: 'create_task',
              arguments: {
                'title': '整理周末资料',
                'steps': ['查找记录', '查看记忆'],
                'stepInputs': [
                  {'tool': 'search_records', 'query': '周末'},
                  {'tool': 'list_active_memories', 'query': '周末'},
                ],
              },
            ),
          ],
        ),
        (content: '我已准备好任务，等待你的确认。', toolCalls: const []),
      ]),
    );
    expect(await agent.tasks(), isEmpty);
    final confirmation = (await agent.toolConfirmations(
      pendingOnly: true,
    )).single;
    await agent.confirmTool(confirmation.id);
    expect((await agent.tasks()).single.title, '整理周末资料');
  });

  for (final streaming in [false, true]) {
    test('在线额度不足时只请求一次并说明改用本机的原因 streaming=$streaming', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        requests++;
        await request.drain<void>();
        request.response.statusCode = 402;
        request.response.write('private-service-diagnostic');
        await request.response.close();
      });
      await save('budget-source', '周末去看海。');
      final thread = await agent.generalThread();
      final id = await agent.send(thread.id, '看海');
      await agent.answer(
        id,
        stream: streaming,
        overrideProvider: DeepSeekAgentProvider(
          model: 'test-model',
          apiKey: 'test-key',
          baseUrl: 'http://${server.address.host}:${server.port}',
          maxRetries: 1,
        ),
      );
      expect(requests, 1);
      final result = (await agent.messages(thread.id)).last;
      expect(result.provider, 'local-v1');
      expect(result.citations.single.sourceId, 'budget-source');
      expect(result.error, '在线服务额度不足，这次改在本机查找。');
      final audits = await agent.audits(messageId: id);
      expect(audits.first.failureReason, '在线服务额度不足');
      expect(audits.last.fallbackReason, '在线服务额度不足');
    });
  }

  test('断流后不执行已拼好的工具调用，撤掉半截正文并保留本地回答', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    server.listen((request) async {
      requests++;
      await request.drain<void>();
      request.response.headers.contentType = ContentType.text;
      request.response.write(
        'data: {"choices":[{"delta":{"content":"半截正文","tool_calls":['
        '{"index":0,"id":"t1","function":{"name":"search_records",'
        r'"arguments":"{\"query\":\"看海\"}"}}]}}]}'
        '\n\n',
      );
      await request.response.close();
    });
    await save('local-note', '周末去看海。');
    final thread = await agent.generalThread();
    final messageId = await agent.send(thread.id, '看海');
    final deltas = <String>[];
    final assistantId = await agent.answer(
      messageId,
      stream: true,
      onDelta: deltas.add,
      overrideProvider: DeepSeekAgentProvider(
        model: 'test-model',
        apiKey: 'test-key',
        baseUrl: 'http://${server.address.host}:${server.port}',
        maxRetries: 0,
      ),
    );
    expect(deltas, ['半截正文']);
    expect(await repository.database.query('agent_tool_calls'), isEmpty);
    expect(requests, 1);
    final messages = await agent.messages(thread.id);
    expect(messages, hasLength(2));
    expect(messages.last.id, assistantId);
    expect(messages.last.provider, 'local-v1');
    expect(messages.last.text, isNot(contains('半截正文')));
    expect(messages.last.citations.single.sourceId, 'local-note');
    final audits = await agent.audits(messageId: messageId);
    expect(audits.map((a) => a.status), ['failed', 'succeeded']);
  });

  test('在线 Provider 失败时回退本地回答并保留失败提示', () async {
    await save('fallback-source', '本地仍然可以找到。');
    final thread = await agent.generalThread();
    final messageId = await agent.send(thread.id, '本地');
    final assistantId = await agent.answer(
      messageId,
      overrideProvider: FakeAgentProvider(const []),
    );
    final messages = await agent.messages(thread.id);
    expect(messages.last.id, assistantId);
    expect(messages.last.provider, 'local-v1');
    expect(messages.last.error, '这次改在本机查找。');
    expect(messages.last.citations.single.sourceId, 'fallback-source');
    final audits = await agent.audits(messageId: messageId);
    expect(audits, hasLength(2));
    expect(audits.first.status, 'failed');
    expect(audits.first.failureReason, '在线回复未完成');
    expect(audits.last.provider, 'local-v1');
    expect(audits.last.fallbackReason, '在线回复未完成');
    expect(audits.last.status, 'succeeded');
  });

  test('schema 14 升级到当前版本 时创建工具、确认、审计、治理、调度、连接器与陪伴表', () async {
    await repository.database.execute('DROP TABLE agent_tool_confirmations');
    await repository.database.execute('DROP TABLE agent_tool_calls');
    await repository.database.execute('DROP TABLE agent_memory_conflicts');
    await repository.database.execute('DROP TABLE agent_memory_metadata');
    await repository.database.execute('DROP TABLE agent_schedule_runs');
    await repository.database.execute('DROP TABLE agent_schedules');
    await repository.database.execute('DROP TABLE agent_connector_audits');
    await repository.database.execute('DROP TABLE agent_connectors');
    await repository.database.execute('PRAGMA user_version = 14');
    await repository.close();
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    agent = repository.agent;
    expect(
      await repository.database.getVersion(),
      RecordRepository.schemaVersion,
    );
    expect(
      await repository.database.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('agent_tool_calls', 'agent_tool_confirmations', 'agent_run_audits', 'growth_fragments', 'companion_deferred_leads', 'agent_memory_metadata', 'agent_memory_conflicts', 'agent_schedules', 'agent_schedule_runs', 'agent_connectors', 'agent_connector_audits')",
      ),
      hasLength(11),
    );
  });

  test('任务执行器只执行本地只读步骤并保存结果或失败', () async {
    await save('runner-source', '周末去看海。');
    final taskId = await agent.createTask(
      title: '本地查找',
      steps: ['搜索记录'],
      input: {'tool': 'search_records', 'query': '周末'},
    );
    final result = await AgentTaskRunner(agent).run(taskId);
    expect(result.status, AgentTaskStatus.succeeded);
    expect(
      (await agent.taskSteps(taskId)).single.resultJson,
      contains('runner-source'),
    );

    final failedId = await agent.createTask(
      title: '未支持任务',
      steps: ['发送消息'],
      input: {'tool': 'send_message'},
    );
    final failed = await AgentTaskRunner(agent).run(failedId);
    expect(failed.status, AgentTaskStatus.failed);
    expect(failed.error, contains('只允许本地只读工具'));
  });

  test('工具确认原子领取后继续同一轮 Provider，重复确认不重复创建', () async {
    final provider = _HistoryProvider([
      (
        content: null,
        toolCalls: [
          (
            id: 'confirm-call',
            name: 'create_task',
            arguments: {
              'title': '续跑任务',
              'tool': 'list_active_memories',
              'steps': ['第一步'],
            },
          ),
        ],
      ),
      (content: '等待确认。', toolCalls: const []),
      (content: '任务已经创建并继续处理。', toolCalls: const []),
    ]);
    final runtime = AgentRuntime(repository, provider: provider);
    final thread = await runtime.generalThread();
    final messageId = await runtime.send(thread.id, '创建一个任务');
    await runtime.answer(messageId);
    final confirmation = (await runtime.toolConfirmations(
      pendingOnly: true,
    )).single;
    await runtime.answerLocally(await runtime.send(thread.id, '无关的下一轮'));
    await runtime.confirmTool(confirmation.id);
    expect(provider.history.map((m) => m['role']), [
      'system',
      'user',
      'assistant',
      'tool',
    ]);
    expect(provider.history[1]['content'], '创建一个任务');
    expect(
      (await runtime.tasks()).where((task) => task.title == '续跑任务'),
      hasLength(1),
    );
    expect((await runtime.messages(thread.id)).last.text, '任务已经创建并继续处理。');
    await expectLater(
      runtime.confirmTool(confirmation.id),
      throwsA(isA<RecordConflict>()),
    );
    expect(
      (await runtime.tasks()).where((task) => task.title == '续跑任务'),
      hasLength(1),
    );
  });

  test('流式 assistant 完成后写回 reply_to 并保持重试幂等', () async {
    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([(content: '流式完成', toolCalls: const [])]),
    );
    final thread = await runtime.generalThread();
    final messageId = await runtime.send(thread.id, '继续');
    final assistantId = await runtime.answer(messageId, stream: true);
    final messages = await runtime.messages(thread.id);
    expect(messages.last.id, assistantId);
    expect(messages.last.replyTo, messageId);
    expect(await runtime.answer(messageId, stream: true), assistantId);
  });

  test('取消后重试复用 assistant、tool call 和 audit operation', () async {
    final runtime = AgentRuntime(repository, provider: _CancelOnceProvider());
    final thread = await runtime.generalThread();
    final messageId = await runtime.send(thread.id, '取消后继续');
    await expectLater(
      runtime.answer(messageId, stream: true),
      throwsA(isA<AgentProviderCancelled>()),
    );
    var messages = await runtime.messages(thread.id);
    expect(
      messages.where((message) => message.role == AgentMessageRole.assistant),
      hasLength(1),
    );
    expect(messages.last.status, AgentMessageStatus.cancelled);
    expect(messages.last.replyTo, messageId);
    expect((await runtime.audits(messageId: messageId)), hasLength(1));
    expect(
      (await runtime.audits(messageId: messageId)).single.status,
      'cancelled',
    );

    final assistantId = await runtime.answer(messageId, stream: true);
    messages = await runtime.messages(thread.id);
    expect(
      messages.where((message) => message.replyTo == messageId),
      hasLength(1),
    );
    expect(
      messages.singleWhere((message) => message.id == assistantId).status,
      AgentMessageStatus.done,
    );
    expect((await runtime.audits(messageId: messageId)), hasLength(1));
    expect(
      (await runtime.audits(messageId: messageId)).single.status,
      'succeeded',
    );
    expect(await repository.database.query('agent_tool_calls'), isEmpty);
  });

  test('取消发生在工具结果后时重试不重复 tool call 和 audit', () async {
    await save('cancel-tool-source', '周末去看海。');
    final runtime = AgentRuntime(
      repository,
      provider: _CancelAfterToolProvider(),
    );
    final thread = await runtime.generalThread();
    final messageId = await runtime.send(thread.id, '找周末记录');
    await expectLater(
      runtime.answer(messageId, stream: true),
      throwsA(isA<AgentProviderCancelled>()),
    );
    expect(await repository.database.query('agent_tool_calls'), hasLength(1));
    expect(await runtime.audits(messageId: messageId), hasLength(2));

    await runtime.answer(messageId, stream: true);
    expect(await repository.database.query('agent_tool_calls'), hasLength(1));
    expect(await runtime.audits(messageId: messageId), hasLength(2));
    expect(
      (await runtime.messages(
        thread.id,
      )).where((message) => message.role == AgentMessageRole.assistant),
      hasLength(1),
    );
  });

  test('query_life_metrics 返回纯客观数值并持久化 life_metrics artifact', () async {
    final life = LifeStore.of(repository);
    final today = lifeDay(DateTime.now());
    await life.saveBloodPressure(
      today,
      systolic: 122,
      diastolic: 78,
      pulse: 68,
    );
    await life.saveWeight(today, 64.5);
    await life.saveSteps(today, 6820);

    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (id: 'life-1', name: 'query_life_metrics', arguments: {'days': 7}),
          ],
        ),
        (
          content: '今天记录了血压 122/78 mmHg、体重 64.5 kg 和 6820 步。',
          toolCalls: const [],
        ),
      ]),
    );
    final thread = await runtime.generalThread();
    final userId = await runtime.send(thread.id, '帮我看看最近的生活指标');
    await runtime.answer(userId);

    final assistant = (await runtime.messages(thread.id)).last;
    expect(assistant.artifacts, hasLength(1));
    final artifact = assistant.artifacts.single;
    expect(artifact['kind'], 'life_metrics');
    expect(artifact['recordedDays'], 1);
    final latest = artifact['latest'] as Map<String, Object?>;
    expect((latest['bloodPressure'] as Map)['label'], '122/78');
    expect(jsonEncode(artifact), isNot(contains('诊断')));
    expect(jsonEncode(artifact), isNot(contains('用药')));
  });

  test('search_album_photos 严格隔离 allow_ai=0 的照片备注，仅返回允许参考的内容', () async {
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final allowedFile = File(path.join(originals.path, 'allowed.jpg'))
      ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    final privateFile = File(path.join(originals.path, 'private.jpg'))
      ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    final allowedMedia = await repository.attachments.registerCopied(
      id: 'media-allowed',
      filePath: allowedFile.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: 'allowed.jpg',
      width: 400,
      height: 300,
      durationMs: 0,
    );
    final privateMedia = await repository.attachments.registerCopied(
      id: 'media-private',
      filePath: privateFile.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: 'private.jpg',
      width: 400,
      height: 300,
      durationMs: 0,
    );
    final allowedPhoto = await repository.album.addPhoto(
      mediaId: allowedMedia.id,
      capturedAt: DateTime(2026, 12, 5),
    );
    final privatePhoto = await repository.album.addPhoto(
      mediaId: privateMedia.id,
      capturedAt: DateTime(2026, 12, 6),
    );
    await repository.save(
      RecordDraft(
        id: 'photo-note-allowed',
        scope: 'photo-note-allowed',
        entryId: 'note-allowed',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 5),
        title: '公园晒太阳',
        body: '小桐在草坪追泡泡。',
        allowAi: true,
        albumPhotoId: allowedPhoto.id,
      ),
    );
    await repository.save(
      RecordDraft(
        id: 'photo-note-private',
        scope: 'photo-note-private',
        entryId: 'note-private',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 6),
        title: '私密备注',
        body: '银行卡秘密草坪备注',
        allowAi: false,
        albumPhotoId: privatePhoto.id,
      ),
    );

    final hits = await agent.searchAlbumPhotos(query: '草坪');
    expect(hits.items, hasLength(1));
    expect(hits.items.single['photoId'], allowedPhoto.id);
    expect(hits.sources.single.id, 'note-allowed');
    expect(hits.items.single['mediaPath'], allowedFile.path);
    expect(jsonEncode(hits.payload), isNot(contains('mediaPath')));
    expect(jsonEncode(hits.payload), isNot(contains(allowedFile.path)));
    expect(jsonEncode(hits.payload), contains('追泡泡'));
    expect((await agent.searchAlbumPhotos(query: '银行卡')).items, isEmpty);

    // 空关键词也不得泄露私密照片的文字备注
    final recent = await agent.searchAlbumPhotos();
    final privateHit = recent.items.firstWhere(
      (item) => item['photoId'] == privatePhoto.id,
    );
    expect(privateHit.containsKey('caption'), isFalse);
    expect(privateHit.containsKey('noteExcerpt'), isFalse);
  });

  test('跨模块回答保留第六条来源，撤权后不再把该回答传给模型', () async {
    for (var i = 0; i < 5; i++) {
      await save('diary-$i', '旅行日记$i');
    }
    await repository.save(
      RecordDraft(
        id: 'draft-song',
        scope: 'song',
        entryId: 'song-entry',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        body: '喜欢弦乐',
        allowAi: true,
        song: const SongSnapshot(id: 'song', title: '暮光', artist: '乐队'),
      ),
    );
    final thread = await agent.generalThread();
    final provider = _HistoryProvider([
      (
        content: null,
        toolCalls: [
          (id: 'a', name: 'search_records', arguments: {'query': '旅行日记'}),
          (id: 'b', name: 'search_music_notes', arguments: {'query': '暮光'}),
        ],
      ),
      (content: '旅行时喜欢弦乐', toolCalls: []),
      (content: '没有其他结果', toolCalls: []),
    ]);
    await agent.answer(
      await agent.send(thread.id, '查日记和音乐'),
      overrideProvider: provider,
    );
    final answer = (await agent.messages(thread.id)).last;
    expect(answer.citations, hasLength(6));
    expect(answer.citations.map((c) => c.sourceId), contains('song-entry'));
    await repository.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['song-entry'],
    );
    expect((await agent.searchMusicNotes(query: '暮光')).items, isEmpty);
    await agent.answer(
      await agent.send(thread.id, '继续'),
      overrideProvider: provider,
    );
    expect(jsonEncode(provider.history), isNot(contains('喜欢弦乐')));
  });

  test('重试同一个只读调用也要重新检查授权，不复用取消前的私密结果', () async {
    await save('weekend', '周末在松林野餐');
    final thread = await agent.generalThread();
    final question = await agent.send(thread.id, '周末');
    await expectLater(
      agent.answer(
        question,
        stream: true,
        overrideProvider: _CancelAfterToolProvider(),
      ),
      throwsA(isA<AgentProviderCancelled>()),
    );
    await repository.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['weekend'],
    );
    final provider = _HistoryProvider([
      (
        content: null,
        toolCalls: [
          (
            id: 'cancel-tool-call',
            name: 'search_records',
            arguments: {'query': '周末'},
          ),
        ],
      ),
      (content: '未查到', toolCalls: []),
    ]);
    await agent.answer(question, overrideProvider: provider);
    expect(provider.history.last['content'], '[]');
    expect(
      (await repository.database.query(
        'agent_tool_calls',
      )).single['result_json'],
      '[]',
    );
  });

  test('search_music_notes 仅返回 allow_ai=1 的歌曲随感并生成引用与 artifact', () async {
    await repository.save(
      RecordDraft(
        id: 'music-note-ok',
        scope: 'music-note-ok',
        entryId: 'music-1',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 4),
        title: '夜听稻香',
        body: '在阳台听着稻香很平静。',
        allowAi: true,
        song: const SongSnapshot(
          id: 'song-daoxiang',
          title: '稻香',
          artist: '周杰伦',
          positionMs: 42000,
        ),
      ),
    );
    await repository.save(
      RecordDraft(
        id: 'music-note-private',
        scope: 'music-note-private',
        entryId: 'music-2',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 4),
        title: '私密稻香',
        body: '不给 AI 看的稻香随感。',
        allowAi: false,
        song: const SongSnapshot(
          id: 'song-daoxiang',
          title: '稻香',
          artist: '周杰伦',
        ),
      ),
    );

    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'music-call',
              name: 'search_music_notes',
              arguments: {'query': '稻香'},
            ),
          ],
        ),
        (content: '你听《稻香》时写过在阳台很平静。', toolCalls: const []),
      ]),
    );
    final thread = await runtime.generalThread();
    final userId = await runtime.send(thread.id, '我听稻香时写过什么');
    await runtime.answer(userId);

    final assistant = (await runtime.messages(thread.id)).last;
    expect(assistant.citations, hasLength(1));
    expect(assistant.citations.single.sourceId, 'music-1');
    expect(assistant.artifacts.single['kind'], 'music_notes');
    expect(assistant.artifacts.single['count'], 1);
  });

  test('模型的记忆查询遗漏关键词时按本轮检索，列表有界，任务读取独立', () async {
    final thread = await agent.generalThread();
    final other = await agent.createThread(kind: AgentThreadKind.general);
    final store = CompanionMemoryStore(repository.database);
    await save('basis', '合成样本');
    final source = await CompanionMemoryStore.sourceOn(
      repository.database,
      'basis',
    );
    for (final fact in ['散步喜欢湖边', for (var i = 0; i < 7; i++) '种植花卉编号 $i']) {
      await store.confirm(source, fact);
    }
    Future<List> lookup(
      String question, {
      String? term,
      bool wrongThread = false,
    }) async {
      final id = await agent.send(wrongThread ? other.id : thread.id, question);
      final result = await agent.toolRegistry.execute(
        name: 'list_active_memories',
        arguments: {'query': ?term},
        threadId: thread.id,
        messageId: id,
        operationId: 'read-$id',
      );
      return jsonDecode(result.text) as List;
    }

    expect(await lookup('你好吗？'), isEmpty);
    expect((await lookup('在哪里散步？')).single['text'], '散步喜欢湖边');
    expect(await lookup('列出已确认的记忆。'), hasLength(5));
    expect(await lookup('列出已确认的记忆。', wrongThread: true), isEmpty);
    expect(await lookup('种植', term: '种植'), hasLength(5));
    expect(await agent.listActiveMemories(), hasLength(8));
  });

  test('已确认长期记忆自动注入系统提示并支持 list_active_memories 查询', () async {
    await save('mem-src', '我习惯每天晚饭后散步二十分钟。');
    final proposalId = await agent.proposeMemory(
      sourceId: 'mem-src',
      text: '每天晚饭后散步二十分钟',
    );
    await agent.confirmMemory(proposalId);

    final memories = await agent.listActiveMemories(query: '散步');
    expect(memories, hasLength(1));
    expect(memories.single['text'], '每天晚饭后散步二十分钟');

    List<Map<String, Object?>>? capturedMessages;
    final runtime = AgentRuntime(
      repository,
      provider: _CapturingProvider((messages) {
        capturedMessages = messages;
        return (content: '好的，我记着你的节奏。', toolCalls: const []);
      }),
    );
    final thread = await runtime.generalThread();
    final userId = await runtime.send(thread.id, '今晚安排什么好');
    await runtime.answer(userId);

    expect(capturedMessages, isNotNull);
    final systemPrompt = capturedMessages!.first['content'] as String;
    expect(systemPrompt, contains('每天晚饭后散步二十分钟'));
    expect(systemPrompt, contains('绝不冒充亲人'));
    expect(systemPrompt, contains('严禁输出医疗诊断'));
  });

  test('draft_growth_fragment 与 propose_weekly_review 确认仅落草稿且支持事务撤销', () async {
    await save('week-note', '这周去湖边走了走，风很轻。');
    final life = LifeStore.of(repository);
    await life.saveSteps(lifeDay(DateTime.now()), 5400);

    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'draft-1',
              name: 'draft_growth_fragment',
              arguments: {
                'title': '湖边微风',
                'body': '今天想起去湖边散步的那天。',
                'forXiaotong': true,
              },
            ),
            (
              id: 'weekly-1',
              name: 'propose_weekly_review',
              arguments: {'days': 7},
            ),
          ],
        ),
        (content: '已为你准备好两份草稿，确认后才会保存。', toolCalls: const []),
        (content: '第一份草稿已保存。', toolCalls: const []),
        (content: '第二份草稿已保存。', toolCalls: const []),
      ]),
    );

    final thread = await runtime.generalThread();
    final userId = await runtime.send(thread.id, '帮我起草一条随记和本周回顾');
    await runtime.answer(userId);

    final assistant = (await runtime.messages(thread.id)).last;
    expect(assistant.artifacts.map((item) => item['kind']), [
      'draft_preview',
      'weekly_review_preview',
    ]);

    final pending = await runtime.toolConfirmations(pendingOnly: true);
    expect(pending, hasLength(2));
    // 确认前不写入 drafts，更不会写入 entries
    expect(await repository.listDrafts(), isEmpty);
    final entryCountBefore = (await repository.database.query(
      'entries',
    )).length;

    for (final item in pending) {
      await runtime.confirmTool(item.id);
    }
    expect(await repository.listDrafts(), hasLength(2));
    expect(
      (await repository.database.query('entries')).length,
      entryCountBefore,
    );

    // 事务撤销：两条草稿均被删除且确认状态变为 reverted
    for (final item in pending) {
      await runtime.undoToolConfirmation(item.id);
    }
    expect(await repository.listDrafts(), isEmpty);
    final all = await runtime.toolConfirmations();
    expect(all.every((item) => item.status == 'reverted'), isTrue);
  });

  test('AgentTaskRunner 支持执行跨模块只读工具，且 FallbackAgentProvider 切换写入审计', () async {
    final life = LifeStore.of(repository);
    await life.saveWeight(lifeDay(DateTime.now()), 63.8);

    final taskId = await agent.createTask(
      title: '回顾近一周体重',
      steps: const ['读取近 7 天生活数据'],
      input: const {'tool': 'query_life_metrics', 'days': 7},
    );
    final finished = await AgentTaskRunner(agent).run(taskId);
    expect(finished.status, AgentTaskStatus.succeeded);
    expect(finished.resultJson, contains('63.8'));

    final fallback = FallbackAgentProvider(
      approveFallback: (_) async => true,
      primary: _FailingProvider('MiniMax'),
      secondary: FakeAgentProvider([
        (content: '由 DeepSeek 接管回答', toolCalls: const []),
      ], name: 'DeepSeek'),
    );
    final runtime = AgentRuntime(repository, provider: fallback);
    final thread = await runtime.generalThread();
    final userId = await runtime.send(thread.id, '打个招呼');
    await runtime.answer(userId);

    final assistant = (await runtime.messages(thread.id)).last;
    expect(assistant.provider, 'DeepSeek');
    final requestAudit = (await runtime.audits(messageId: userId)).single;
    expect(requestAudit.provider, 'DeepSeek');
    expect(requestAudit.status, 'succeeded');
    expect(requestAudit.fallbackReason, contains('MiniMax'));
  });
}

class _CapturingProvider implements AgentProvider {
  _CapturingProvider(this._handler);

  final AgentProviderResponse Function(List<Map<String, Object?>> messages)
  _handler;

  @override
  bool get configured => true;

  @override
  String get name => 'capturing';

  @override
  int get inputCharacterLimit => 24000;

  @override
  int get outputTokenLimit => 1024;

  @override
  int get toolResultCharacterLimit => 8000;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async => _handler(messages);

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    yield (delta: null, response: _handler(messages));
  }
}

class _FailingProvider implements AgentProvider {
  _FailingProvider(this.name);

  @override
  final String name;

  @override
  bool get configured => true;

  @override
  int get inputCharacterLimit => 24000;

  @override
  int get outputTokenLimit => 1024;

  @override
  int get toolResultCharacterLimit => 8000;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async => throw AgentProviderFailure('$name 暂时超时');

  @override
  Stream<AgentProviderStreamEvent> stream({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async* {
    throw AgentProviderFailure('$name 暂时超时');
  }
}

extension on RecordRepository {
  Future<int> agentMemoryCount() async =>
      (await database.query('companion_memories')).length;
}
