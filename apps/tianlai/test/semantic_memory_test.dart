import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_contract.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/semantic_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

import 'fixtures/memory_paraphrases.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late CompanionMemoryStore store;
  Future<RecordRepository> open() async {
    final dir = await Directory.systemTemp.createTemp('recall-semantic-');
    addTearDown(() => dir.delete(recursive: true));
    final db = await RecordRepository.open(
      '${dir.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(db.close);
    return db;
  }

  Future<void> save(
    RecordRepository db,
    String key,
    String value, {
    bool confirmed = true,
  }) async {
    await db.save(
      RecordDraft(
        id: 'draft-$key',
        scope: 'test-$key',
        entryId: key,
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026, 12, 1),
        title: '手札$key',
        body: value,
        allowAi: true,
      ),
    );
    final id = await db.agent.proposeMemory(sourceId: key, text: value);
    if (confirmed) await db.agent.confirmMemory(id);
  }

  setUp(() async {
    repo = await open();
    store = CompanionMemoryStore(repo.database);
  });

  const fact = '搬家时把证件收进了蓝色旅行箱。';
  const other = '每周上两次游泳课。';
  const query = '身份证护照归拢到哪件行李里面了？';
  final encoded = <String>[];
  Future<List<Float32List>> simulate(List<String> texts) async {
    encoded.addAll(texts);
    return [
      for (final text in texts)
        Float32List.fromList(text == other ? [0, 1] : [1, 0]),
    ];
  }

  setUp(encoded.clear);

  test('新说法给出可能相关的原句和来源，落盘只记引用，停用后消失', () async {
    await save(repo, 'a', fact);
    await save(repo, 'b', other);
    await save(repo, 'c', '从未确认的内容', confirmed: false);
    final agent = AgentRuntime(repo, memoryEncoder: simulate);
    final thread = await agent.generalThread();
    final id = await agent.answerLocally(await agent.send(thread.id, query));
    final reply = (await agent.messages(thread.id)).last;
    expect(reply.text, contains('可能相关'));
    expect(reply.text, isNot(contains(fact)));
    expect(reply.citations.single.excerpt, fact);
    expect(reply.citations.single.sourceId, 'a');
    final persisted = (await repo.database.query(
      'agent_messages',
      where: 'id=?',
      whereArgs: [id],
    )).single;
    expect(persisted.toString(), isNot(contains(fact)));
    expect(encoded, isNot(contains('从未确认的内容')));
    await agent.memorySearch.find(query);
    expect(encoded.where((s) => s == fact), hasLength(1));
    await store.stop((await store.list()).firstWhere((m) => m.text == fact));
    expect((await agent.messages(thread.id)).last.text, isNot(contains(fact)));
    expect((await agent.messages(thread.id)).last.citations, isEmpty);
    expect(await agent.memorySearch.find(query), isEmpty);
  });

  test('没有可供核对的记忆时，普通聊天不出现补线索入口', () async {
    final agent = AgentRuntime(repo, memoryEncoder: simulate);
    final thread = await agent.generalThread();
    await agent.answerLocally(await agent.send(thread.id, '你好'));
    final data = jsonDecode((await agent.messages(thread.id)).last.contextJson);
    expect(data['canRefine'], isNull);
    expect(data['localRecall'], isNull);
  });

  test('补充内容不能单独改查另一件事，换话题后旧的补充入口失效', () async {
    await save(repo, 'camera', '相机放在窗台。');
    final agent = repo.agent;
    final thread = await agent.generalThread();
    Future<AgentMessage> ask(String input, {String? clueFor}) async {
      await agent.answerLocally(
        await agent.send(thread.id, input, clueFor: clueFor),
      );
      return (await agent.messages(thread.id)).last;
    }

    final first = await ask('还记得耳机放在哪里吗？');
    expect(jsonDecode(first.contextJson)['awaitClue'], true);
    final answer = await ask('相机放在哪里？', clueFor: first.id);
    expect(answer.citations, isEmpty);
    expect(answer.text, isNot(contains('窗台')));
    expect((await ask('窗台', clueFor: first.id)).citations, isEmpty);
  });

  test('语义线索结合上轮问题，保留两条来源，停用一条不影响另一条', () async {
    await save(repo, 'a', fact);
    await save(repo, 'b', '搬家时的另一只行李箱里有车票。');
    final agent = AgentRuntime(repo, memoryEncoder: simulate);
    final thread = await agent.generalThread();
    final id = await agent.answerLocally(await agent.send(thread.id, query));
    final first = (await agent.messages(thread.id)).last;
    expect(first.citations, isEmpty);
    expect(jsonDecode(first.contextJson)['canRefine'], true);
    await agent.answer(await agent.send(thread.id, '搬家', clueFor: id));
    final second = (await agent.messages(thread.id)).last;
    expect(encoded, contains('$query\n搬家'));
    expect(
      second.citations.map((c) => c.sourceId),
      unorderedEquals(['a', 'b']),
    );
    expect(second.text, isNot(contains('车票')));
    expect(jsonDecode(second.contextJson)['canRefine'], isNull);
    expect(second.contextJson, isNot(contains(fact)));
    await store.stop(
      (await store.list()).firstWhere((m) => m.source.id == 'a'),
    );
    expect(
      (await agent.messages(thread.id)).last.citations.single.sourceId,
      'b',
    );
  });

  test('原题、补充和合并问题一致且能区分时，只提示一条线索，仍需本人核对', () async {
    const similar = '搬家时把书放进了另一个箱子。';
    await save(repo, 'a', fact);
    await save(repo, 'b', similar);
    final agent = AgentRuntime(
      repo,
      memoryEncoder: (texts) async => [
        for (final text in texts)
          Float32List.fromList(
            text == similar
                ? [0.88, 0.475]
                : text == query
                ? [1, 0.15]
                : [1, 0],
          ),
      ],
    );
    final thread = await agent.generalThread();
    final id = await agent.answerLocally(await agent.send(thread.id, query));
    final first = (await agent.messages(thread.id)).last;
    expect(jsonDecode(first.contextJson)['canRefine'], true);
    await agent.answerLocally(
      await agent.send(thread.id, '换住处那天', clueFor: id),
    );
    final reply = (await agent.messages(thread.id)).last;
    expect(reply.citations.single.sourceId, 'a');
    expect(jsonDecode(reply.contextJson)['verifiedMemory'], isNull);
    expect(reply.text, isNot(contains(fact)));
  });

  test('推理中撤回来源后不展示，未授权文本不进入后续查询', () async {
    await save(repo, 'a', fact);
    final search = SemanticMemorySearch(
      store,
      encode: (texts) async {
        if (texts.single == query) {
          await repo.database.update(
            'entries',
            {'allow_ai': 0},
            where: 'id=?',
            whereArgs: ['a'],
          );
        }
        return simulate(texts);
      },
    );
    expect(await search.find(query), isEmpty);
    encoded.clear();
    expect(await search.find(query), isEmpty);
    expect(encoded, isEmpty);
  });

  test('同编号资料库与手札范围各自独立，模型缺失仍可用原查找', () async {
    final otherDb = await open();
    await save(repo, 'a', fact);
    await save(repo, 'b', other);
    await save(otherDb, 'a', other);
    final search = SemanticMemorySearch(store, encode: simulate);
    expect(await search.find(query, entryId: 'b'), isEmpty);
    expect(encoded, isNot(contains(fact)));
    expect((await search.find(query)).single.memory.text, fact);
    final second = SemanticMemorySearch(
      CompanionMemoryStore(otherDb.database),
      encode: simulate,
    );
    expect(await second.find(query), isEmpty);
    final unavailable = AgentRuntime(
      repo,
      memoryEncoder: (_) async => throw MissingPluginException(),
    );
    expect(await unavailable.memorySearch.find(query), isEmpty);
    final thread = await unavailable.generalThread();
    await unavailable.answerLocally(await unavailable.send(thread.id, '旅行箱'));
    expect(
      (await unavailable.messages(thread.id)).last.citations.single.sourceId,
      'a',
    );
  });

  test('同分只供浏览，不断言。取消输入停止后续批次', () async {
    await save(repo, 'a', fact);
    await save(repo, 'b', '去年搬家时证件放在收纳袋。');
    final search = SemanticMemorySearch(store, encode: simulate);
    expect(await search.find(query, chat: true), isEmpty);
    expect(await search.find(query), hasLength(2));
    encoded.clear();
    expect(await search.find(query, cancelled: () => true), isEmpty);
    expect(encoded, isEmpty);
  });

  final path = Platform.environment['TIANLAI_SEMANTIC_VECTORS'];
  if (path != null) {
    for (final heldOut in [false, true]) {
      test(
        '离线量化向量经应用入口复测，区分候选和直接回复 heldOut=$heldOut',
        () async {
          final raw = jsonDecode(await File(path).readAsString()) as Map;
          final vectors = {
            for (final e in raw.entries)
              e.key as String: Float32List.fromList(
                (e.value as List).cast<num>().map((n) => n.toDouble()).toList(),
              ),
          };
          final held =
              jsonDecode(
                    await File(
                      'test/fixtures/semantic_holdout.json',
                    ).readAsString(),
                  )
                  as List;
          final rows = heldOut
              ? [
                  for (final item in held)
                    (
                      item['fact'] as String,
                      item['question'] as String,
                      item['absent'] as String,
                    ),
                ]
              : memoryParaphrases.values.expand((items) => items).toList();
          final docs = [
            for (final row in rows) row.$1,
            if (!heldOut) ...memoryDistractors,
          ];
          for (final (i, doc) in docs.indexed) {
            await save(repo, 's$i', doc);
          }
          final agent = AgentRuntime(
            repo,
            memoryEncoder: (items) async => [
              for (final t in items) vectors[t]!,
            ],
          );
          for (final group
              in heldOut
                  ? ['held', 'near']
                  : ['direct', 'rewrite', 'unrelated']) {
            final questions = group == 'unrelated'
                ? unrelatedQuestions
                : [
                    for (final row in rows)
                      group == 'rewrite' || group == 'near' ? row.$3 : row.$2,
                  ];
            int found = 0,
                offered = 0,
                top = 0,
                correct = 0,
                wrong = 0,
                exact = 0,
                absent = 0;
            for (final (i, q) in questions.indexed) {
              final expected = group == 'unrelated' || group == 'near'
                  ? null
                  : 's$i';
              final results = await agent.memorySearch.find(q);
              if (results.isNotEmpty) {
                offered++;
                if (results.first.memory.source.id == expected) top++;
                if (results.any((m) => m.memory.source.id == expected)) found++;
              }
              final thread = await agent.createThread(
                kind: AgentThreadKind.general,
              );
              final rid = await agent.answerLocally(
                await agent.send(thread.id, q),
              );
              final response = await agent.messages(thread.id);
              final reply = response.firstWhere((item) => item.id == rid);
              final context = jsonDecode(reply.contextJson) as Map;
              if (context['verifiedMemory'] != null) exact++;
              if (context['relatedMemory'] != null) {
                expect(reply.text, contains('还不能确定答案'));
                expect(
                  reply.text,
                  isNot(contains(reply.citations.single.excerpt)),
                );
              }
              if (reply.citations.isNotEmpty) {
                if (reply.citations.first.sourceId == expected) {
                  correct++;
                } else {
                  wrong++;
                }
              } else {
                absent++;
              }
            }
            expect(correct + wrong + absent, questions.length);
            if (group == 'near' || group == 'unrelated') expect(exact, 0);
            if (group == 'rewrite') expect(found, greaterThanOrEqualTo(80));
            // ignore: avoid_print
            print(
              '$group n=${questions.length} searchDisplayed=$offered top1=$top top5=$found chatWithCorrectSource=$correct chatOtherSource=$wrong noSource=$absent verified=$exact',
            );
          }
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );
    }
  }
}
