import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/agent/agent_runtime.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/semantic_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

class _CountingStore extends CompanionMemoryStore {
  _CountingStore(super.database);
  int loads = 0;
  int checks = 0;

  @override
  Future<List<CompanionMemory>> list({
    bool forModel = false,
    String? entryId,
    bool includeHistory = false,
  }) {
    loads++;
    return super.list(
      forModel: forModel,
      entryId: entryId,
      includeHistory: includeHistory,
    );
  }

  @override
  Future<Set<String>> currentRecallIds(List<CompanionMemory> candidates) {
    checks += candidates.length;
    return super.currentRecallIds(candidates);
  }
}

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late _CountingStore store;

  Future<RecordRepository> open() async {
    final dir = await Directory.systemTemp.createTemp('semantic-index-');
    addTearDown(() => dir.delete(recursive: true));
    final result = await RecordRepository.open(
      '${dir.path}/index.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(result.close);
    return result;
  }

  setUp(() async {
    repo = await open();
    store = _CountingStore(repo.database);
  });

  Future<void> source(RecordRepository repository, String id) =>
      repository.save(
        RecordDraft(
          id: 'draft-$id',
          scope: 'synthetic',
          entryId: id,
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2026, 1, 1),
          title: '合成来源 $id',
          body: '本机测试资料',
          allowAi: true,
        ),
      );

  Future<void> rows(
    RecordRepository repository,
    String id,
    int start,
    int count,
  ) async {
    final db = repository.database;
    final origin = await CompanionMemoryStore.sourceOn(db, id);
    final batch = db.batch();
    for (var i = start; i < start + count; i++) {
      batch.insert('companion_memories', {
        'id': 'memory-$i',
        'source_id': id,
        'source_revision': origin.revision,
        'text': '合成记忆 $i',
        'enabled': 1,
        'revision': 1,
        'updated_at': i,
      });
    }
    await batch.commit(noResult: true);
  }

  Float32List vector() => Float32List(512)..[0] = 1;
  const query = '查合成记忆';

  test('首批推理中撤权、修正和过期，后续批次不再处理旧正文', () async {
    await source(repo, 'a');
    await source(repo, 'b');
    await rows(repo, 'b', 0, 1);
    await rows(repo, 'a', 1, 19);
    final encoded = <String>[];
    final correct = (await store.list()).singleWhere((m) => m.id == 'memory-1');
    final expire = (await store.list()).singleWhere((m) => m.id == 'memory-2');
    var changed = false;
    final search = SemanticMemorySearch(
      store,
      encode: (texts) async {
        encoded.addAll(texts);
        if (!changed && texts.length == 16) {
          changed = true;
          await repo.database.update(
            'entries',
            {'allow_ai': 0},
            where: 'id = ?',
            whereArgs: ['b'],
          );
          await store.confirm(correct.source, '纠正后的内容', original: correct);
          await repo.database.update(
            'companion_memories',
            {'expires_at': DateTime(2000).millisecondsSinceEpoch},
            where: 'id = ?',
            whereArgs: [expire.id],
          );
        }
        return [for (final _ in texts) vector()];
      },
    );
    expect(await search.find(query), hasLength(5));
    expect(changed, isTrue);
    expect(encoded, isNot(contains('合成记忆 0')));
    expect(encoded, isNot(contains('合成记忆 1')));
    expect(encoded, isNot(contains('合成记忆 2')));
    await search.find(query);
    expect(encoded.where((text) => text == '纠正后的内容'), hasLength(1));
  });

  test('替换后重开与下一天到期，旧对话引用和当前召回均失效', () async {
    final directory = await Directory.systemTemp.createTemp('semantic-reopen-');
    addTearDown(() => directory.delete(recursive: true));
    final file = '${directory.path}/timeline.sqlite';
    Future<RecordRepository> reopen() =>
        RecordRepository.open(file, factory: databaseFactoryFfiNoIsolate);
    var archive = await reopen();
    addTearDown(() => archive.close());
    AgentRuntime runtime() => AgentRuntime(
      archive,
      memoryEncoder: (texts) async => [for (final _ in texts) vector()],
    );
    var memory = CompanionMemoryStore(archive.database);
    Future<CompanionMemory> confirm(
      String id,
      String text, {
      CompanionMemory? replaces,
    }) async {
      await source(archive, id);
      await memory.confirm(
        await CompanionMemoryStore.sourceOn(archive.database, id),
        text,
        replaces: replaces,
      );
      return (await memory.list(entryId: id)).single;
    }

    final old = await confirm('old', '接送用北边的门卡');
    var agent = runtime();
    final thread = await agent.generalThread();
    Future<String> answer() async =>
        agent.answerLocally(await agent.send(thread.id, '我离开之前需要带上什么？'));
    Future<List<String>> citations(String id) async =>
        (await agent.messages(thread.id))
            .singleWhere((m) => m.id == id)
            .citations
            .map((citation) => citation.excerpt)
            .toList();
    final oldReply = await answer();
    expect(await citations(oldReply), [old.text]);
    final replacement = await confirm('renewed', '接送改用南边的蓝卡', replaces: old);
    await archive.close();
    archive = await reopen();
    agent = runtime();
    memory = CompanionMemoryStore(archive.database);
    expect(await citations(oldReply), isEmpty);
    expect(
      (await agent.memorySearch.find(query)).single.memory.id,
      replacement.id,
    );
    final newReply = await answer();
    expect(await citations(newReply), [replacement.text]);

    // Move the stored expiry across the clock boundary without changing the
    // revision. This simulates the new day while the two replies stay saved.
    await archive.database.update(
      'companion_memories',
      {
        'expires_at': DateTime.now()
            .subtract(const Duration(days: 1))
            .millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [replacement.id],
    );
    await archive.close();
    archive = await reopen();
    agent = runtime();
    memory = CompanionMemoryStore(archive.database);
    expect(await citations(newReply), isEmpty);
    expect(await agent.memorySearch.find(query), isEmpty);
    expect(await memory.forQuestion('接送'), isEmpty);
    final history = await memory.forQuestion('接送', includeHistory: true);
    expect(history.single.id, old.id);
    expect(history.single.isCurrent, isFalse);
  });

  for (final count in [100, 1000, 10000]) {
    test('$count 条冷查、重查、新增和停用编码计数', () async {
      await source(repo, 'a');
      await rows(repo, 'a', 0, count);
      var docs = 0;
      var questions = 0;
      var batches = 0;
      final encoder = Stopwatch();
      final search = SemanticMemorySearch(
        store,
        encode: (texts) async {
          encoder.start();
          if (texts.singleOrNull == query) {
            questions++;
          } else {
            docs += texts.length;
            batches++;
          }
          final result = [for (final _ in texts) vector()];
          encoder.stop();
          return result;
        },
      );
      Future<void> measure(String phase, int added) async {
        final readBefore = store.loads;
        final checkBefore = store.checks;
        final encodedBefore = docs;
        final batchBefore = batches;
        final encoderBefore = encoder.elapsedMicroseconds;
        final clock = Stopwatch()..start();
        expect(await search.find(query), hasLength(5));
        clock.stop();
        expect(store.loads - readBefore, 1);
        expect(store.checks - checkBefore, 5 + added);
        expect(docs - encodedBefore, added);
        // ignore: avoid_print
        print(
          'n=$count $phase docs=$added batches=${batches - batchBefore} '
          'total_ms=${clock.elapsedMilliseconds} '
          'synthetic_encoder_us=${encoder.elapsedMicroseconds - encoderBefore}',
        );
      }

      await measure('cold', count);
      await measure('repeat', 0);
      await rows(repo, 'a', count, 1);
      await measure('added', 1);
      final row = (await store.list()).first;
      await store.stop(row);
      await measure('revoked', 0);
      await repo.database.update(
        'companion_memories',
        {'enabled': 1, 'revision': row.revision},
        where: 'id = ?',
        whereArgs: [row.id],
      );
      await measure('restored', 1);
      expect(questions, 5);
    });
  }

  test('并发首查共用编码，手札范围和同编号资料库各自独立', () async {
    await source(repo, 'a');
    await source(repo, 'b');
    await rows(repo, 'a', 0, 18);
    await rows(repo, 'b', 18, 1);
    final firstBatch = Completer<void>();
    final release = Completer<void>();
    final encoded = <String>[];
    final questions = <String>[];
    final search = SemanticMemorySearch(
      store,
      encode: (texts) async {
        if (texts.first.startsWith('合成记忆 ')) {
          encoded.addAll(texts);
          if (!firstBatch.isCompleted) {
            firstBatch.complete();
            await release.future;
          }
        } else {
          questions.add(texts.single);
        }
        return [for (final _ in texts) vector()];
      },
    );
    final a = search.find(query, entryId: 'a');
    final b = search.find('另一条问题', entryId: 'a');
    final sameQuestion = search.find(query, entryId: 'a');
    await firstBatch.future;
    expect(store.loads, 1);
    release.complete();
    final hits = (await Future.wait([
      a,
      b,
      sameQuestion,
    ])).expand((items) => items);
    expect(hits, hasLength(15));
    expect(hits.every((hit) => hit.memory.source.id == 'a'), isTrue);
    expect(encoded, hasLength(18));
    expect(encoded.toSet(), hasLength(18));
    expect(questions, unorderedEquals([query, '另一条问题']));

    final otherRepo = await open();
    await source(otherRepo, 'a');
    await rows(otherRepo, 'a', 0, 1);
    var otherEncoded = 0;
    final other = SemanticMemorySearch(
      _CountingStore(otherRepo.database),
      encode: (texts) async {
        otherEncoded += texts.length;
        return [for (final _ in texts) vector()];
      },
    );
    expect(await other.find(query, entryId: 'a'), hasLength(1));
    expect(otherEncoded, 2);
  });

  test('同编号同版本更换正文重算，推理中撤权淘汰旧向量', () async {
    await source(repo, 'a');
    await rows(repo, 'a', 0, 1);
    final docs = <String>[];
    var revoke = false;
    final search = SemanticMemorySearch(
      store,
      encode: (texts) async {
        if (texts.singleOrNull != query) {
          docs.addAll(texts);
        } else if (revoke) {
          await repo.database.update(
            'entries',
            {'allow_ai': 0},
            where: 'id = ?',
            whereArgs: ['a'],
          );
        }
        return [for (final _ in texts) vector()];
      },
    );
    expect(await search.find(query), hasLength(1));
    await repo.database.update('companion_memories', {'text': '还原后的正文'});
    expect((await search.find(query)).single.memory.text, '还原后的正文');
    expect(docs, ['合成记忆 0', '还原后的正文']);
    revoke = true;
    expect(await search.find(query), isEmpty);
    revoke = false;
    await repo.database.update(
      'entries',
      {'allow_ai': 1},
      where: 'id = ?',
      whereArgs: ['a'],
    );
    expect(await search.find(query), hasLength(1));
    expect(docs, ['合成记忆 0', '还原后的正文', '还原后的正文']);
  });
}
