import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

RecordDraft draft(
  String operation,
  String entry, {
  String body = '今天在公园走了一会儿。',
  String? parent,
  int? baseRevision,
  bool forXiaotong = true,
  bool allowAi = true,
  SongSnapshot? song,
}) => RecordDraft(
  id: operation,
  scope: operation,
  kind: baseRevision != null
      ? DraftKind.edit
      : parent != null
      ? DraftKind.append
      : DraftKind.create,
  entryId: entry,
  targetId: parent ?? (baseRevision == null ? null : entry),
  baseRevision: baseRevision,
  occurredAt: DateTime(2026, 11, 10),
  body: body,
  forXiaotong: forXiaotong,
  allowAi: allowAi,
  song: song,
);

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late String databasePath;
  late RecordRepository repository;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-records-');
    databasePath = path.join(temporary.path, 'records.sqlite');
    repository = await RecordRepository.open(
      databasePath,
      factory: databaseFactoryFfi,
    );
  });
  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test(
    'creation and captured song persist after database close and reopen',
    () async {
      const song = SongSnapshot(
        id: 'song-one',
        title: '隔离测试曲',
        artist: '合成测试音频',
      );
      await repository.save(draft('create-one', 'record-one', song: song));
      await repository.close();
      repository = await RecordRepository.open(
        databasePath,
        factory: databaseFactoryFfi,
      );
      final restored = (await repository.list()).single;
      expect(restored.body, '今天在公园走了一会儿。');
      expect(restored.song!.toJson(), song.toJson());
      expect(restored.forXiaotong, isTrue);
      expect(restored.allowAi, isTrue);
      expect(restored.occurredAt, DateTime(2026, 11, 10));
      expect(restored.createdAt.isAfter(restored.occurredAt), isTrue);
    },
  );

  test(
    'replayed create and append keep one independent child and same parent',
    () async {
      final create = draft('create-one', 'record-one');
      final append = draft(
        'append-one',
        'addition-one',
        parent: 'record-one',
        body: '后来想起，树叶很好看。',
      );
      await repository.save(create);
      await repository.save(create);
      await repository.save(append);
      await repository.close();
      repository = await RecordRepository.open(
        databasePath,
        factory: databaseFactoryFfi,
      );
      await repository.save(append);
      final entries = await repository.list();
      expect(entries, hasLength(1));
      expect(entries.single.additionCount, 1);
      final child = (await repository.additions('record-one')).single;
      expect(child.id, 'addition-one');
      expect(child.parentId, 'record-one');
      expect((await repository.history(child.id)), hasLength(1));
      expect((await repository.list(search: '树叶')).single.id, 'record-one');
    },
  );

  test('same operation cannot be reused for changed payload', () async {
    await repository.save(draft('create-one', 'record-one'));
    await expectLater(
      repository.save(draft('create-one', 'record-one', body: '另一段内容')),
      throwsA(isA<RecordConflict>()),
    );
    expect((await repository.get('record-one')).body, '今天在公园走了一会儿。');
  });

  test(
    'editing and restoration append revisions while stale edit is rejected',
    () async {
      await repository.save(draft('create-one', 'record-one', body: '原始文字'));
      final edit = draft(
        'edit-one',
        'record-one',
        baseRevision: 1,
        body: '改后的文字',
      );
      await repository.save(edit);
      await repository.save(edit);
      final stale = draft(
        'edit-stale',
        'record-one',
        baseRevision: 1,
        body: '并发文字',
      );
      await repository.saveDraft(stale);
      await expectLater(repository.save(stale), throwsA(isA<RecordConflict>()));
      expect((await repository.readDraft(stale.scope))!.body, '并发文字');
      await repository.save(
        draft('restore-one', 'record-one', baseRevision: 2, body: '原始文字'),
      );
      final history = await repository.history('record-one');
      expect(history.map((entry) => entry.body), ['原始文字', '改后的文字', '原始文字']);
      expect(history.map((entry) => entry.number), [3, 2, 1]);
    },
  );

  test(
    'song identity and snapshot stay captured when content is edited',
    () async {
      const original = SongSnapshot(
        id: 'song-one',
        title: '记录开始时的曲名',
        artist: '原作者',
      );
      const next = SongSnapshot(
        id: 'song-two',
        title: '后来切换的歌',
        artist: '另一位作者',
      );
      await repository.save(draft('create-one', 'record-one', song: original));
      await repository.save(
        draft('edit-one', 'record-one', baseRevision: 1, song: next),
      );
      expect(
        (await repository.get('record-one')).song!.toJson(),
        original.toJson(),
      );
      expect(
        (await repository.list(songId: original.id)).single.id,
        'record-one',
      );
      expect(await repository.list(songId: next.id), isEmpty);
    },
  );

  test(
    'privacy and AI flags are independent and parent blocks exposure of additions',
    () async {
      await repository.save(
        draft('create-one', 'record-one', forXiaotong: false),
      );
      await repository.save(
        draft('append-one', 'addition-one', parent: 'record-one'),
      );
      expect(
        await repository.effectiveFutureVisibility('addition-one'),
        isFalse,
      );
      expect(await repository.effectiveAiPermission('addition-one'), isTrue);
      await repository.save(
        draft(
          'edit-one',
          'record-one',
          baseRevision: 1,
          forXiaotong: true,
          allowAi: false,
        ),
      );
      expect(
        await repository.effectiveFutureVisibility('addition-one'),
        isTrue,
      );
      expect(await repository.effectiveAiPermission('addition-one'), isFalse);
      await repository.close();
      repository = await RecordRepository.open(
        databasePath,
        factory: databaseFactoryFfi,
      );
      final entry = await repository.get('record-one');
      expect(entry.forXiaotong, isTrue);
      expect(entry.allowAi, isFalse);
    },
  );

  test(
    'draft survives reopen and is cleared atomically only with saved content',
    () async {
      final content = draft(
        'draft-one',
        'record-one',
        body: '还没完成的草稿',
        forXiaotong: false,
        allowAi: true,
        song: const SongSnapshot(id: 'captured', title: '草稿歌曲', artist: '测试'),
      );
      await repository.saveDraft(content);
      await repository.close();
      repository = await RecordRepository.open(
        databasePath,
        factory: databaseFactoryFfi,
      );
      final restored = (await repository.listDrafts()).single;
      expect(restored.toJson(), content.toJson());
      await repository.save(restored);
      expect(await repository.listDrafts(), isEmpty);
      expect((await repository.get('record-one')).body, '还没完成的草稿');
    },
  );

  test(
    'missing and nested parents fail without creating a child or receipt',
    () async {
      final orphan = draft('orphan', 'orphan-entry', parent: 'missing');
      await repository.saveDraft(orphan);
      await expectLater(
        repository.save(orphan),
        throwsA(isA<RecordConflict>()),
      );
      expect(await repository.list(), isEmpty);
      expect(await repository.readDraft(orphan.scope), isNotNull);
      await repository.save(draft('create-one', 'record-one'));
      await repository.save(
        draft('append-one', 'addition-one', parent: 'record-one'),
      );
      await expectLater(
        repository.save(
          draft('nested', 'nested-entry', parent: 'addition-one'),
        ),
        throwsA(isA<RecordConflict>()),
      );
      expect(await repository.additions('addition-one'), isEmpty);
    },
  );
}
