import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/memory_ranker.dart';
import 'package:tianlai/records/record_repository.dart';

import 'companion_test_support.dart';

void main() {
  sqfliteFfiInit();
  final terms = CompanionMemoryStore.retrievalTerms;

  test('BM25 按文档频率和长度排序，同分沿用输入顺序，零命中不兜底', () {
    final ranker = MemoryRanker([
      {'common', 'a'},
      {'common', 'b'},
      {'rare', 'c'},
      {'common', 'b', 'x'},
    ]);
    expect(ranker.bm25({'common', 'rare'}), [2, 0, 1, 3]);
    expect(ranker.bm25({}), isEmpty);
    expect(ranker.bm25({'missing'}), isEmpty);
    expect(MemoryRanker([{}, {}]).bm25({'nothing'}), isEmpty);
    expect(MemoryRanker([]).bm25(terms('漏斗')), isEmpty);
    expect(MemoryRanker(List.filled(10, terms('北站'))).bm25(terms('北站')), [
      0,
      1,
      2,
      3,
      4,
    ]);
  });

  test('倒数排名融合按同一快照的位置合并，共同命中优先，最多五条', () {
    expect(MemoryRanker.fuse([3, 2, 4, 5, 6], [1, 2, 0]), [2, 1, 3, 0, 4]);
    expect(MemoryRanker.fuse([], []), isEmpty);
    expect(MemoryRanker.fuse([8, 2], []), [8, 2]);
  });

  test('两个库使用相同来源与记忆 ID，撤权、停用、过期和历史不参与新的当前排名', () async {
    final dir = await Directory.systemTemp.createTemp('rank-isolation-');
    addTearDown(() => dir.delete(recursive: true));
    Future<RecordRepository> library(String name, String text) async {
      final repo = await RecordRepository.open(
        path.join(dir.path, '$name.db'),
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(repo.close);
      final db = repo.database;
      for (final id in [
        'parent',
        'child',
        'previous',
        'stopped',
        'expired',
        'pending',
      ]) {
        await insertRecord(
          repo,
          id: id,
          createdAt: DateTime(2026),
          parentId: id == 'child' ? 'parent' : null,
        );
      }
      final store = CompanionMemoryStore(db);
      Future<MemorySource> source(String id) =>
          CompanionMemoryStore.sourceOn(db, id);
      await store.confirm(await source('previous'), '车票收在旧皮包');
      final previous = (await store.list()).single;
      await store.confirm(await source('stopped'), '车票收在抽屉');
      await store.stop((await store.list(entryId: 'stopped')).single);
      await store.confirm(
        await source('expired'),
        '车票收在衣兜',
        expiresAt: DateTime(2001),
      );
      await repo.agent.proposeMemory(sourceId: 'pending', text: '车票收在书中');
      await db.transaction((txn) async {
        await CompanionMemoryStore.confirmOn(
          database: txn,
          source: await CompanionMemoryStore.sourceOn(txn, 'child'),
          text: text,
          newId: 'same-id',
          replaces: previous,
        );
      });
      return repo;
    }

    final a = await library('a', '车票收在帆布袋');
    final b = await library('b', '车票收在行李箱');
    Future<List<String>> retrieve(
      RecordRepository repo, {
      String? entryId,
    }) async {
      final store = CompanionMemoryStore(repo.database);
      final docs = await store.list(forModel: true, entryId: entryId);
      final ids = MemoryRanker(
        docs.map((m) => terms(m.text)).toList(),
      ).bm25(terms('车票收在哪里？'));
      return [for (final i in ids) docs[i].text];
    }

    expect(await retrieve(a), ['车票收在帆布袋']);
    expect(await retrieve(b), ['车票收在行李箱']);
    expect(await retrieve(a, entryId: 'previous'), isEmpty);
    await a.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id=?',
      whereArgs: ['parent'],
    );
    expect(await retrieve(a), isEmpty);
    expect(await retrieve(b), ['车票收在行李箱']);
    final store = CompanionMemoryStore(b.database);
    final before = (await store.list(forModel: true)).single;
    await store.confirm(before.source, '车票收在侧袋', original: before);
    expect(await store.isCurrent(before.id, before.revision), isFalse);
    expect(await retrieve(b), ['车票收在侧袋']);
    await b.database.update(
      'entries',
      {'revision': 2},
      where: 'id=?',
      whereArgs: ['child'],
    );
    expect(await retrieve(b), isEmpty);
  });
}
