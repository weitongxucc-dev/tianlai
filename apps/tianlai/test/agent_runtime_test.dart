import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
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

  test('任务步骤、暂停、恢复和取消都持久化', () async {
    final taskId = await agent.createTask(
      title: '整理周末记录',
      steps: ['查找记录', '生成草稿', '等待确认'],
      input: {'query': '周末'},
    );
    final first = await agent.claimNextStep(taskId);
    expect(first?.status, AgentTaskStepStatus.running);
    await agent.completeStep(taskId, first!.id, resultJson: '{"count":1}');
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
    await LocalBackupStore(repository).exportTo(package, includeMemories: true);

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
                'steps': ['查找记录', '生成草稿'],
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
    expect(messages.last.error, contains('fake-agent 暂时不可用'));
    expect(messages.last.citations.single.sourceId, 'fallback-source');
    final audits = await agent.audits(messageId: messageId);
    expect(audits, hasLength(2));
    expect(audits.first.status, 'failed');
    expect(audits.first.failureReason, contains('Fake Agent Provider'));
    expect(audits.last.provider, 'local-v1');
    expect(audits.last.fallbackReason, contains('fake-agent'));
    expect(audits.last.status, 'succeeded');
  });

  test('schema 14 升级到 19 时创建工具、确认、审计、治理、调度、连接器与陪伴表', () async {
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
    expect(await repository.database.getVersion(), RecordRepository.schemaVersion);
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
    await life.saveBloodPressure(today, systolic: 122, diastolic: 78, pulse: 68);
    await life.saveWeight(today, 64.5);
    await life.saveSteps(today, 6820);

    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([
        (
          content: null,
          toolCalls: [
            (
              id: 'life-1',
              name: 'query_life_metrics',
              arguments: {'days': 7},
            ),
          ],
        ),
        (content: '今天记录了血压 122/78 mmHg、体重 64.5 kg 和 6820 步。', toolCalls: const []),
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
    expect(systemPrompt, contains('绝不冒充女儿小桐'));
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
    final entryCountBefore = (await repository.database.query('entries')).length;

    for (final item in pending) {
      await runtime.confirmTool(item.id);
    }
    expect(await repository.listDrafts(), hasLength(2));
    expect((await repository.database.query('entries')).length, entryCountBefore);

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
      primary: _FailingProvider('MiniMax'),
      secondary: FakeAgentProvider(
        [(content: '由 DeepSeek 接管回答', toolCalls: const [])],
        name: 'DeepSeek',
      ),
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
