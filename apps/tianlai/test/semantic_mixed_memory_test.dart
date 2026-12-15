import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/agent/agent_task_runner.dart';
import 'package:tianlai/companion/semantic_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late CompanionMemoryStore store;

  setUp(() async {
    final folder = await Directory.systemTemp.createTemp('semantic-mixed-');
    addTearDown(() => folder.delete(recursive: true));
    repo = await RecordRepository.open(
      '${folder.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    store = CompanionMemoryStore(repo.database);
  });

  Future<CompanionMemory> save(
    String id,
    String body, {
    CompanionMemory? replaces,
    String? parent,
  }) async {
    await repo.save(
      RecordDraft(
        id: 'draft-$id',
        scope: 'mixed-$id',
        entryId: id,
        kind: parent == null ? DraftKind.create : DraftKind.append,
        targetId: parent,
        baseRevision: null,
        occurredAt: DateTime(2026, 6, 7),
        title: '合成材料',
        body: body,
        allowAi: true,
      ),
    );
    final source = await CompanionMemoryStore.sourceOn(repo.database, id);
    await store.confirm(source, body, replaces: replaces);
    return (await store.list(entryId: id)).single;
  }

  Future<void> revoke(String id) async {
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  test('逐字重复跨批次只算一个判断候选，独立冲突仍触发追问', () async {
    const east = '苔原手工社夜间活动的安全箱放在东区第一排。';
    const west = '苔原手工社夜间活动的安全箱放在西区第三排。';
    const question = '苔原手工社夜间活动的安全箱放在哪一排？';
    for (var i = 0; i < 17; i++) {
      await save('copy-$i', east);
    }
    await save('other', '旧汽车电瓶送到旁边城市回收。');
    final runtime = AgentRuntime(
      repo,
      memoryEncoder: (texts) async => [
        for (final text in texts)
          Float32List.fromList(switch (text) {
            west => [.6, .8],
            east || question => [1, 0],
            _ => [0, 1],
          }),
      ],
    );
    final search = runtime.memorySearch;
    final first = await search.find(question, chat: true);
    expect(first.single.memory.text, east);

    await save('independent', west);
    var ambiguous = false;
    expect(
      await search.find(
        question,
        chat: true,
        onAmbiguous: () => ambiguous = true,
      ),
      isEmpty,
    );
    expect(ambiguous, isTrue);
    expect(
      (await search.find(question, entryId: 'independent')).single.memory.text,
      west,
    );
    final thread = await runtime.generalThread();
    await runtime.answerLocally(await runtime.send(thread.id, question));
    final reply = (await runtime.messages(thread.id)).last;
    expect(reply.citations.map((c) => c.sourceId), contains('independent'));
    expect(reply.citations.length, 2);
    expect(reply.text, isNot(contains('第一排')));
    final task = await runtime.createTask(
      title: '整理活动',
      threadId: thread.id,
      steps: ['找相近的记忆'],
      stepInputs: [
        {'tool': 'list_active_memories', 'query': question},
      ],
    );
    final runner = AgentTaskRunner(runtime);
    await runner.run(task);
    final view = (await runner.review(thread.id, task)).single.data!;
    expect(view['possibleMatches'], isTrue);
    expect(
      (view['memories'] as List).map((m) => m['text']),
      unorderedEquals([east, west]),
    );
    await revoke('independent');
    final current = (await runner.review(thread.id, task)).single.data!;
    expect((current['memories'] as List).single['text'], east);
    expect(
      (await runtime.messages(thread.id)).last.citations.map((c) => c.sourceId),
      isNot(contains('independent')),
    );
    expect((await search.find(question, chat: true)).single.memory.text, east);
  });

  test('只按明确替代判断当前事实，撤权、父权限和停用不会复活旧项', () async {
    final old = await save('old', '夜市摊位记在入口东侧。');
    final current = await save('new', '夜市摊位记在入口西侧。', replaces: old);
    await save('parent', '摊位登记簿。');
    final private = await save('child', '夜市摊位记在入口北侧。', parent: 'parent');
    final encoded = <String>[];
    final search = SemanticMemorySearch(
      store,
      encode: (texts) async {
        encoded.addAll(texts);
        return [
          for (final _ in texts) Float32List.fromList([1, 0]),
        ];
      },
    );
    await revoke('parent');
    expect(
      (await search.find('那个摊位在哪？', chat: true)).single.memory.id,
      current.id,
    );
    await store.stop(current);
    expect(await search.find('那个摊位在哪？', chat: true), isEmpty);
    expect(encoded, isNot(contains(old.text)));
    expect(encoded, isNot(contains(private.text)));
  });

  final vectorPath = Platform.environment['TIANLAI_MIXED_MEMORY_VECTORS'];
  test(
    '真实 BGE 混合库回放核对重复、替代、近似冲突与无关词',
    () async {
      final corpus =
          jsonDecode(
                await File('tool/semantic/mixed_memory51.json').readAsString(),
              )
              as Map;
      final raw = jsonDecode(await File(vectorPath!).readAsString()) as Map;
      final vectors = {
        for (final entry in raw.entries)
          entry.key as String: Float32List.fromList(
            (entry.value as List).cast<double>(),
          ),
      };
      final byId = <String, CompanionMemory>{};
      final unauthorized = <String>{};
      for (final row in (corpus['docs'] as List).cast<Map>()) {
        final id = row['id'] as String;
        final replaces = row['replaces'] as String?;
        final fact = await save(
          id,
          row['text'] as String,
          replaces: byId[replaces],
        );
        byId[id] = fact;
        if (replaces != null) unauthorized.add(byId[replaces]!.text);
        if (row['revoked'] == true) {
          unauthorized.add(fact.text);
          await revoke(id);
        }
      }
      final search = SemanticMemorySearch(
        store,
        encode: (texts) async {
          expect(texts.any(unauthorized.contains), isFalse);
          return [for (final text in texts) vectors[text]!];
        },
      );
      for (final row in (corpus['questions'] as List).cast<Map>()) {
        final question = row['text'] as String;
        final kind = row['kind'] as String;
        final expected = (row['ids'] as List).cast<String>();
        final query = vectors[question]!;
        final baseline = <({String id, double score})>[];
        for (final entry in byId.entries) {
          if (unauthorized.contains(entry.value.text)) continue;
          final v = vectors[entry.value.text]!;
          var cosine = 0.0;
          for (var i = 0; i < query.length; i++) {
            cosine += query[i] * v[i]; // Encoder emits unit-normalized vectors.
          }
          baseline.add((id: entry.key, score: cosine));
        }
        baseline.sort((a, b) => b.score.compareTo(a.score));
        final before =
            baseline[0].score >= .60 &&
                baseline[0].score - baseline[1].score >= .10
            ? baseline[0].id
            : null;
        var ambiguous = false;
        final after = await search.find(
          question,
          chat: true,
          onAmbiguous: () => ambiguous = true,
        );
        final browse = (await search.find(
          question,
        )).map((hit) => hit.memory.source.id);
        debugPrint(
          '$kind baseline=$before current=${after.map((hit) => hit.memory.source.id).join(',')} review=$ambiguous browse=$browse',
        );
        if (kind == 'copy' || kind == 'timeline') {
          expect(expected, contains(after.single.memory.source.id));
        } else {
          expect(after, isEmpty, reason: kind);
        }
        if (kind == 'conflict') {
          expect(ambiguous, isTrue);
          expect(browse, containsAll(expected));
        }
      }
    },
    skip: vectorPath == null ? 'Set TIANLAI_MIXED_MEMORY_VECTORS.' : false,
  );
}
