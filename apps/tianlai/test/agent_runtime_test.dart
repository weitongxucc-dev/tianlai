import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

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

  test('schema 14 升级到 18 时创建工具、确认、审计、成长片段和陪伴表', () async {
    await repository.database.execute('DROP TABLE agent_tool_confirmations');
    await repository.database.execute('DROP TABLE agent_tool_calls');
    await repository.database.execute('PRAGMA user_version = 14');
    await repository.close();
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    agent = repository.agent;
    expect(await repository.database.getVersion(), 18);
    expect(
      await repository.database.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('agent_tool_calls', 'agent_tool_confirmations', 'agent_run_audits', 'growth_fragments', 'companion_deferred_leads')",
      ),
      hasLength(5),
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
    final runtime = AgentRuntime(
      repository,
      provider: FakeAgentProvider([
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
      ]),
    );
    final thread = await runtime.generalThread();
    final messageId = await runtime.send(thread.id, '创建一个任务');
    await runtime.answer(messageId);
    final confirmation = (await runtime.toolConfirmations(
      pendingOnly: true,
    )).single;
    await runtime.confirmTool(confirmation.id);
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
}

extension on RecordRepository {
  Future<int> agentMemoryCount() async =>
      (await database.query('companion_memories')).length;
}
