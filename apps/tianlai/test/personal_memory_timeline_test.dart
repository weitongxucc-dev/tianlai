import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  late CompanionMemoryStore store;
  late String file;

  Future<void> open() async {
    repo = await RecordRepository.open(
      file,
      factory: databaseFactoryFfiNoIsolate,
    );
    store = CompanionMemoryStore(repo.database);
  }

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'tianlai-timeline-',
    );
    addTearDown(() => directory.delete(recursive: true));
    file = path.join(directory.path, 'records.sqlite');
    await open();
    addTearDown(() => repo.close());
  });

  Future<MemorySource> source(String id, {String? parent}) async {
    await repo.save(
      RecordDraft(
        id: 'draft-$id',
        scope: 'timeline-$id',
        entryId: id,
        kind: parent == null ? DraftKind.create : DraftKind.append,
        targetId: parent,
        baseRevision: null,
        occurredAt: DateTime(2026, 1, 1),
        title: id,
        body: '合成记录 $id',
        allowAi: true,
      ),
    );
    return CompanionMemoryStore.sourceOn(repo.database, id);
  }

  Future<CompanionMemory> fact(
    String id,
    String text, {
    CompanionMemory? replaces,
  }) async {
    await store.confirm(await source(id), text, replaces: replaces);
    return (await store.list(entryId: id)).single;
  }

  Future<List<String>> recalled({bool history = false}) async =>
      (await store.list(
        forModel: true,
        includeHistory: history,
      )).map((m) => m.text).toList();

  test('只有明确替代才改变当前事实，历史能由任一端查回，指定记录不跨来源', () async {
    final old = await fact('old', '通勤坐地铁');
    final newer = await fact('new', '通勤骑单车');
    expect(await recalled(), unorderedEquals([old.text, newer.text]));
    expect(await store.isCurrent(old.id, old.revision), isTrue);
    await store.supersede(previous: old, current: newer);
    await repo.close();
    await open();
    expect(await store.isCurrent(old.id, old.revision), isFalse);
    expect(await store.isCurrent(newer.id, newer.revision), isTrue);
    expect((await store.origins()).keys, [newer.id]);
    expect(await recalled(), [newer.text]);
    expect(await store.forQuestion('通勤怎么走？'), [newer]);
    expect(await store.forQuestion('地铁'), isEmpty);
    expect(
      await store.forQuestion('继续', continuationSources: {'old'}),
      isEmpty,
    );
    for (final word in ['地铁', '单车']) {
      final history = await store.forQuestion(word, includeHistory: true);
      expect(history.singleWhere((m) => m.isCurrent), newer);
      final previous = history.singleWhere((m) => !m.isCurrent);
      expect(previous.supersededBy, newer.id);
      expect(previous.supersededAt, isNotNull);
      expect(previous.text, old.text);
      expect(previous.revision, greaterThan(old.revision));
      expect(await store.isCurrent(previous.id, previous.revision), isFalse);
    }
    final scoped = await store.forQuestion(
      '地铁',
      entryId: 'old',
      includeHistory: true,
    );
    expect(scoped.single.id, old.id);
    expect(
      await store.forQuestion('地铁', entryId: 'new', includeHistory: true),
      isEmpty,
    );
  });

  test('纠错只更新当前正文，旧引用失效，过时或同来源替代整笔回滚', () async {
    final old = await fact('old', '每周三练琴');
    final newer = await fact('new', '每周四练琴', replaces: old);
    await store.confirm(newer.source, '每周五练琴', original: newer);
    expect(await store.isCurrent(newer.id, newer.revision), isFalse);
    expect(await recalled(), ['每周五练琴']);
    expect(await recalled(history: true), unorderedEquals([old.text, '每周五练琴']));
    final current = (await store.list(forModel: true)).single;
    final past = (await store.list(entryId: 'old')).single;
    final another = await source('other');
    for (final action in <Future<void> Function()>[
      () => store.confirm(another, '过时快照', replaces: newer),
      () => store.confirm(current.source, '同一来源', replaces: current),
      () => store.confirm(another, '重复替代', replaces: past),
      () => store.confirm(old.source, '错误恢复', original: past),
      () => store.confirm(
        another,
        '已过期',
        replaces: current,
        expiresAt: DateTime(2000),
      ),
    ]) {
      await expectLater(action(), throwsA(isA<RecordConflict>()));
    }
    expect(await store.list(), hasLength(2));
    expect(await recalled(), [current.text]);
  });

  test('历史跨越五条上限时保留命中的旧说法和当前事实，不跨越撤权的中间来源', () async {
    final first = await fact('first', '读书会在榕树下见面');
    var last = first;
    for (var i = 1; i <= 6; i++) {
      last = await fact('place-$i', '读书会改到第 $i 号厅', replaces: last);
    }
    final history = await store.forQuestion('榕树', includeHistory: true);
    expect(history, hasLength(5));
    expect(history.map((m) => m.id), contains(first.id));
    expect(history.singleWhere((m) => m.isCurrent), last);

    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['place-1'],
    );
    final scoped = await store.forQuestion('榕树', includeHistory: true);
    expect(scoped.single.id, first.id);
    expect(scoped.single.isCurrent, isFalse);
  });

  for (final change in ['停用', '撤权', '删除', '过期', '来源修订']) {
    test('多次替代后$change最新记忆不会自动恢复前任', () async {
      final a = await fact('a', '周末跑步');
      final b = await fact('b', '周末骑车', replaces: a);
      final c = await fact('c', '周末游泳', replaces: b);
      expect(await recalled(), [c.text]);
      expect(await store.forQuestion('跑步', includeHistory: true), hasLength(3));
      switch (change) {
        case '停用':
          await store.stop(c);
        case '撤权':
          await repo.database.update(
            'entries',
            {'allow_ai': 0},
            where: 'id = ?',
            whereArgs: ['c'],
          );
        case '删除':
          await store.remove(c);
        case '过期':
          await store.confirm(
            c.source,
            c.text,
            original: c,
            expiresAt: DateTime(2000),
          );
        case '来源修订':
          await repo.database.update(
            'entries',
            {'revision': 2},
            where: 'id = ?',
            whereArgs: ['c'],
          );
      }
      expect(await store.isCurrent(c.id, c.revision), isFalse);
      expect(await recalled(), isEmpty);
      expect(await store.origins(), isEmpty);
      expect(await store.forQuestion('周末'), isEmpty);
      final history = await store.forQuestion('周末', includeHistory: true);
      expect(history.map((m) => m.id), unorderedEquals([a.id, b.id]));
      expect(history.any((m) => m.isCurrent), isFalse);
      expect(await recalled(history: true), unorderedEquals([a.text, b.text]));
    });
  }

  test('历史项也受停用和主记录授权约束，不影响独立的新来源', () async {
    await source('parent');
    final child = await source('child', parent: 'parent');
    await store.confirm(child, '晨练在山顶');
    final a = (await store.list()).single;
    final b = await fact('b', '晨练在河边', replaces: a);
    final c = await fact('c', '晨练在体育馆', replaces: b);
    await repo.database.update(
      'entries',
      {'allow_ai': 0},
      where: 'id = ?',
      whereArgs: ['parent'],
    );
    expect(await recalled(history: true), unorderedEquals([b.text, c.text]));
    await store.stop((await store.list(entryId: 'b')).single);
    expect(await recalled(history: true), [c.text]);
    expect(await store.forQuestion('晨练', includeHistory: true), [c]);
  });

  test('旧表升级可重入，原有确认记录及版本不变', () async {
    await source('legacy');
    await repo.database.transaction((txn) async {
      await txn.execute('''CREATE TEMP TABLE companion_memories (
        id TEXT PRIMARY KEY, source_id TEXT, source_revision INTEGER,
        parent_revision INTEGER, text TEXT, enabled INTEGER,
        revision INTEGER, updated_at INTEGER)''');
      await txn.execute("""INSERT INTO companion_memories VALUES
        ('memo','legacy',1,NULL,'藏书在西屋',1,4,100)""");
      await CompanionMemoryStore.upgradeTimeline(txn);
      await CompanionMemoryStore.upgradeTimeline(txn);
    });
    final memory = (await store.list(forModel: true)).single;
    expect(memory.id, 'memo');
    expect(memory.text, '藏书在西屋');
    expect(memory.revision, 4);
    expect(memory.isCurrent, isTrue);
    expect(memory.supersededAt, isNull);
    expect(memory.expiresAt, isNull);
  });
}
