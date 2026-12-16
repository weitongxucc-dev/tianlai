import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

class _Capture extends FakeAgentProvider {
  _Capture(super.responses);
  final requests = <List<Map<String, Object?>>>[];

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) {
    requests.add(List.of(messages));
    return super.complete(
      messages: messages,
      tools: tools,
      cancellation: cancellation,
      onRetry: onRetry,
    );
  }
}

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late CompanionMemoryStore store;
  late String thread;
  const old = '配件收在青瓷罐里';
  const correction = '配件改放藤编箱';
  const unrelated = '午餐订了藕粉';

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('tl-memory64-');
    repo = await RecordRepository.open(
      '${temp.path}/db',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(() async {
      await repo.close();
      await temp.delete(recursive: true);
    });
    store = CompanionMemoryStore(repo.database);
    for (final (id, body, fact) in [
      ('loom', '织布课结束时整理了小物件。', old),
      ('lunch', '去小食堂吃饭。', unrelated),
    ]) {
      await repo.save(
        RecordDraft(
          id: 'seed-$id',
          scope: 'daily64-$id',
          entryId: id,
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 12, 13),
          title: id,
          body: body,
          allowAi: true,
        ),
      );
      await store.confirm(
        await CompanionMemoryStore.sourceOn(repo.database, id),
        fact,
      );
    }
    thread = (await repo.agent.generalThread()).id;
  });

  Future<_Capture> ask(
    String question,
    List<AgentProviderResponse> responses,
  ) async {
    final model = _Capture(responses);
    await repo.agent.answer(
      await repo.agent.send(thread, question),
      overrideProvider: model,
    );
    return model;
  }

  Future<void> cite() async {
    await ask('看看织布课那篇', [
      (
        content: null,
        toolCalls: [
          (id: 'find', name: 'search_records', arguments: {'query': '织布课'}),
        ],
      ),
      (content: '课后整理了小物件。', toolCalls: []),
    ]);
  }

  Future<_Capture> recall(String answer) => ask('和那篇相关的东西，后来搁在哪儿了？', [
    (
      content: null,
      toolCalls: [(id: 'check', name: 'list_active_memories', arguments: {})],
    ),
    (content: answer, toolCalls: []),
  ]);

  List facts(_Capture model) =>
      jsonDecode(model.requests.last.last['content'] as String) as List;

  test('自然续问由模型决定查记忆，只读上轮引用来源，纠正和停用后不再发送旧答案', () async {
    await cite();
    final model = await recall(old);
    expect(jsonEncode(model.requests.first), isNot(contains(old)));
    expect(facts(model).map((m) => m['text']), [old]);
    expect(jsonEncode(model.requests), isNot(contains(unrelated)));
    final memory = (await store.list()).singleWhere(
      (m) => m.source.id == 'loom',
    );
    await store.confirm(memory.source, correction, original: memory);
    await cite();
    final updated = await recall(correction);
    expect(jsonEncode(updated.requests), isNot(contains(old)));
    expect(facts(updated).single['text'], correction);
    await store.stop(
      (await store.list()).singleWhere((m) => m.source.id == 'loom'),
    );
    await cite();
    final stopped = await recall('没有查到。');
    expect(facts(stopped), isEmpty);
    expect(jsonEncode(stopped.requests), isNot(contains(correction)));
  });

  test('换话题不自动发同源记忆，空查询不能跳过新话题、跨会话或沿用过期手札', () async {
    await cite();
    final chat = await ask('为什么会有彩虹？', [(content: '阳光遇到水滴。', toolCalls: [])]);
    expect(jsonEncode(chat.requests), isNot(contains(old)));
    expect(facts(await recall('不确定。')), isEmpty);
    await cite();
    final previous = thread;
    thread = (await repo.agent.createThread(kind: AgentThreadKind.general)).id;
    expect(facts(await recall('不确定。')), isEmpty);
    thread = previous;
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['loom'],
    );
    final revoked = await recall('不确定。');
    expect(facts(revoked), isEmpty);
    expect(jsonEncode(revoked.requests), isNot(contains('课后整理了小物件')));
  });

  test('上轮引用后手札改版，即使新版本已有可用记忆也不沿用旧引用', () async {
    await cite();
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'loom');
    await repo.save(
      RecordDraft(
        id: 'edit-loom',
        scope: 'edit-loom',
        entryId: 'loom',
        kind: DraftKind.edit,
        targetId: 'loom',
        baseRevision: source.revision,
        occurredAt: DateTime(2026, 12, 14),
        title: '新手札',
        body: '已重新收纳。',
        allowAi: true,
      ),
    );
    await store.confirm(
      await CompanionMemoryStore.sourceOn(repo.database, 'loom'),
      correction,
    );
    expect(
      (await store.list(forModel: true, entryId: 'loom')).single.text,
      correction,
    );
    final result = await recall('没有查到。');
    expect(facts(result), isEmpty);
    expect(jsonEncode(result.requests), isNot(contains(correction)));
  });
}
