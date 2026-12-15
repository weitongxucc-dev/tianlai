import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

import 'fixtures/personal_memory_cases.dart';

class _FirstTurnProvider extends FakeAgentProvider {
  _FirstTurnProvider() : super([]);

  final requests = <List<Map<String, Object?>>>[];

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    requests.add(List.of(messages));
    return (content: '收到。', toolCalls: const <AgentProviderToolCall>[]);
  }
}

void main() {
  sqfliteFfiInit();
  late RecordRepository repository;
  late AgentRuntime runtime;
  late _FirstTurnProvider provider;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('tianlai-recall-');
    addTearDown(() => directory.delete(recursive: true));
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repository.close);
    provider = _FirstTurnProvider();
    runtime = AgentRuntime(repository, provider: provider);
  });

  Future<String> seed(String id, String fact, {bool pending = false}) async {
    await repository.save(
      RecordDraft(
        id: 'draft-$id',
        scope: 'recall-$id',
        entryId: id,
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 1),
        title: id,
        body: fact,
        allowAi: true,
      ),
    );
    final proposal = await runtime.proposeMemory(sourceId: id, text: fact);
    if (!pending) await runtime.confirmMemory(proposal);
    return proposal;
  }

  Future<String> firstPrompt(String question) async {
    final thread = await runtime.createThread(kind: AgentThreadKind.general);
    provider.requests.clear();
    await runtime.answer(await runtime.send(thread.id, question));
    final messages = provider.requests.single;
    expect(messages.map((m) => m['role']), ['system', 'user']);
    expect(messages.last['content'], question);
    return messages.first['content'] as String;
  }

  test('M1 有同主题干扰时，30 问中至少 27 问的首轮前五条包含标准答案', () async {
    expect(personalMemoryCases, hasLength(30));
    expect(personalMemoryCases.map((c) => c.$1).toSet(), hasLength(30));
    final facts = [
      for (final (_, answer) in personalMemoryCases) answer,
      ...personalMemoryDistractors,
    ];
    expect(facts.toSet(), hasLength(facts.length));
    for (final (i, fact) in facts.indexed) {
      await seed('source-$i', fact);
      // 固定同分时的时间顺序，避免同毫秒写入时随机 ID 改变结果。
      await repository.database.update(
        'companion_memories',
        {'updated_at': 100 + i},
        where: 'source_id = ?',
        whereArgs: ['source-$i'],
      );
    }

    final misses = <String>[];
    for (final (question, answer) in personalMemoryCases) {
      final prompt = await firstPrompt(question);
      // 模型只看到记忆正文。按完整条目比对，不能用问题片段或其他来源凑命中。
      final memories = prompt
          .split('\n')
          .where((line) => line.startsWith('- '))
          .map((line) => line.substring(2))
          .toList();
      expect(memories.length, lessThanOrEqualTo(5), reason: question);
      if (!memories.contains(answer)) {
        misses.add('$question 期望「$answer」实际 $memories');
      }
    }
    final hits = personalMemoryCases.length - misses.length;
    debugPrint('M1 首轮前五条命中 $hits/30\n${misses.join('\n')}');
    expect(hits, greaterThanOrEqualTo(27), reason: misses.join('\n'));
  });

  test('撤权、停用、纠正和未确认不受召回分数容差影响', () async {
    // The location question stays on device. A separate organization
    // request exercises the actual outbound context with the same facts.
    const location = '陶艺课的工具放在哪里？';
    const question = '帮我整理一下陶艺课的工具收纳情况。';
    const revoked = '陶艺课的工具箱放在书柜。';
    const stopped = '陶艺课的工具袋放在门后。';
    const old = '陶艺课的工具架放在走廊。';
    const corrected = '陶艺课的工具架放在露台。';
    const pending = '陶艺课的工具包放在窗边。';
    await seed('private', revoked);
    final disabledId = await seed('disabled', stopped);
    await seed('corrected', old);
    final proposal = await seed('pending', pending, pending: true);

    Future<void> checkLocal() async {
      final thread = await runtime.createThread(kind: AgentThreadKind.general);
      provider.requests.clear();
      await runtime.answer(await runtime.send(thread.id, location));
      expect(provider.requests, isEmpty);
      final reply = (await runtime.messages(thread.id)).last;
      expect(reply.provider, 'local-v1');
      for (final hidden in [revoked, stopped, old, pending]) {
        expect(reply.text, isNot(contains(hidden)));
      }
    }

    await checkLocal();
    final before = await firstPrompt(question);
    for (final fact in [revoked, stopped, old]) {
      expect(before, contains(fact));
    }
    expect(before, isNot(contains(pending)));

    // 只改变授权，防止来源版本变化掩盖权限过滤失效。
    await repository.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['private'],
    );
    await runtime.withdrawMemory(disabledId);
    final store = CompanionMemoryStore(repository.database);
    final original = (await store.list(entryId: 'corrected')).single;
    await store.confirm(original.source, corrected, original: original);

    await checkLocal();
    final after = await firstPrompt(question);
    expect(after, contains(corrected));
    for (final fact in [revoked, stopped, old, pending]) {
      expect(after, isNot(contains(fact)));
    }
    await runtime.confirmMemory(proposal);
    expect(await firstPrompt(question), contains(pending));
  });
}
