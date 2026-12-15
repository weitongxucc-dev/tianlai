import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/memory_source_grounding.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

void main() {
  sqfliteFfiInit();

  late RecordRepository repo;
  setUp(() async {
    final folder = await Directory.systemTemp.createTemp('original-quote-');
    addTearDown(() => folder.delete(recursive: true));
    repo = await RecordRepository.open(
      '${folder.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
  });

  Future<RecordEntry> save(
    String id,
    String body, {
    String title = '合成笔记',
    String? parent,
  }) => repo.save(
    RecordDraft(
      id: 'draft-$id',
      scope: 'quote-$id',
      entryId: id,
      kind: parent == null ? DraftKind.create : DraftKind.append,
      targetId: parent,
      baseRevision: null,
      occurredAt: DateTime(2026, 8, 12),
      title: title,
      body: body,
      allowAi: true,
    ),
  );

  CompanionMemory withSource(
    MemorySource source,
    String quote, {
    bool enabled = true,
  }) => (
    id: 'memory',
    text: quote,
    source: source,
    usable: true,
    enabled: enabled,
    revision: 1,
    supersededBy: null,
    supersededAt: null,
    expiresAt: null,
  );

  Future<void> change(String id, Map<String, Object?> values) async {
    expect(
      await repo.database.update(
        'entries',
        values,
        where: 'id = ?',
        whereArgs: [id],
      ),
      1,
    );
  }

  test('原文确有连续完整引用时通过，保留文字的原始差异', () async {
    await save('main', '今天买了两本书。\n车费是24元。');
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'main');
    expect(
      await repo.database.transaction(
        (txn) => hasOriginalQuote(txn, withSource(source, '  两本书。\n车费是24元。  ')),
      ),
      isTrue,
    );
    for (final phrase in ['  \n', '车费是二十四元。', '两本书。车费是24元。', '车费是24元!']) {
      expect(
        await hasOriginalQuote(repo.database, withSource(source, phrase)),
        isFalse,
      );
    }
    expect(
      await hasOriginalQuote(
        repo.database,
        withSource(source, '车费是24元。', enabled: false),
      ),
      isFalse,
    );
  });

  test('标题、父记录和其他记录不能补齐正文引用', () async {
    await save('parent', '每周两次。');
    await save('child', '骑单车回家。', title: '我习惯', parent: 'parent');
    await save('other', '我习惯骑单车回家。');
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'child');
    expect(
      await hasOriginalQuote(repo.database, withSource(source, '骑单车回家。')),
      isTrue,
    );
    for (final phrase in ['我习惯', '我习惯骑单车回家。', '每周两次。', '每周两次。骑单车回家。']) {
      expect(
        await hasOriginalQuote(repo.database, withSource(source, phrase)),
        isFalse,
      );
    }
    final missing = (
      id: 'missing',
      revision: source.revision,
      parentRevision: source.parentRevision,
    );
    expect(
      await hasOriginalQuote(repo.database, withSource(missing, '骑单车回家。')),
      isFalse,
    );
  });

  test('正文未变时，父记录和当前记录仍各自检查版本和授权', () async {
    await save('parent', '周末活动。');
    await save('child', '自行车打气后就出发。', parent: 'parent');
    final source = await CompanionMemoryStore.sourceOn(repo.database, 'child');
    const quote = '自行车打气后就出发。';
    final memory = withSource(source, quote);
    expect(await hasOriginalQuote(repo.database, memory), isTrue);
    final wrongParent = (
      id: source.id,
      revision: source.revision,
      parentRevision: null,
    );
    expect(
      await hasOriginalQuote(repo.database, withSource(wrongParent, quote)),
      isFalse,
    );

    await change('parent', {'allow_ai': 0});
    expect(await hasOriginalQuote(repo.database, memory), isFalse);
    await change('parent', {
      'allow_ai': 1,
      'revision': source.parentRevision! + 1,
    });
    expect(await hasOriginalQuote(repo.database, memory), isFalse);
    await change('parent', {'revision': source.parentRevision});

    await change('child', {'allow_ai': 0});
    expect(await hasOriginalQuote(repo.database, memory), isFalse);
    await change('child', {'allow_ai': 1, 'revision': source.revision + 1});
    expect(await hasOriginalQuote(repo.database, memory), isFalse);
    final updated = await CompanionMemoryStore.sourceOn(repo.database, 'child');
    expect(
      await hasOriginalQuote(repo.database, withSource(updated, quote)),
      isTrue,
    );
  });
}
