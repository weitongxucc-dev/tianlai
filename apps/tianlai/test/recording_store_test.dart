import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/media/recording_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

Future<void> writeTestWav(
  String directory, {
  int ordinal = 0,
  int seconds = 1,
  bool staleHeader = false,
}) async {
  await Directory(directory).create(recursive: true);
  final payload = seconds * 32000;
  final bytes = Uint8List(44 + payload);
  final header = ByteData.sublistView(bytes);
  bytes.setRange(0, 4, ascii.encode('RIFF'));
  header.setUint32(4, staleHeader ? 36 : payload + 36, Endian.little);
  bytes.setRange(8, 16, ascii.encode('WAVEfmt '));
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 16000, Endian.little);
  header.setUint32(28, 32000, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  bytes.setRange(36, 40, ascii.encode('data'));
  header.setUint32(40, staleHeader ? 0 : payload, Endian.little);
  for (var offset = 44; offset < bytes.length; offset += 2) {
    header.setInt16(offset, (offset % 32 < 16 ? 4000 : -4000), Endian.little);
  }
  await File(
    path.join(directory, 'segment-${ordinal.toString().padLeft(6, '0')}.wav'),
  ).writeAsBytes(bytes, flush: true);
}

RecordDraft audioDraft(String id, {RecordEntry? parent, SongSnapshot? song}) =>
    RecordDraft(
      id: 'audio-$id',
      scope: 'audio:$id',
      kind: parent == null ? DraftKind.create : DraftKind.append,
      entryId: 'entry-$id',
      targetId: parent?.id,
      baseRevision: null,
      occurredAt: DateTime(2026, 11, 11),
      forXiaotong: parent?.forXiaotong ?? true,
      allowAi: parent?.allowAi ?? true,
      song: song ?? parent?.song,
      recordingIds: [id],
    );

/// 写出与首版完全同构的数据库：四张核心表、一组记录/修订/操作/草稿。
///
/// 真实首版库含个人数据，按 `.gitignore` 不入库；本机没有那份副本时用它，
/// 保证「首版库 → 当前版本」的升级路径在任何环境都能被验证。
Future<void> writeV1Fixture(String file) async {
  final database = await databaseFactoryFfi.openDatabase(
    file,
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (database, version) async {
        await database.execute('''CREATE TABLE entries (
          id TEXT PRIMARY KEY, parent_id TEXT REFERENCES entries(id),
          created_at INTEGER NOT NULL, occurred_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL, revision INTEGER NOT NULL,
          title TEXT NOT NULL, body TEXT NOT NULL,
          for_xiaotong INTEGER NOT NULL CHECK(for_xiaotong IN (0, 1)),
          allow_ai INTEGER NOT NULL CHECK(allow_ai IN (0, 1)),
          song_id TEXT, song_json TEXT
        )''');
        await database.execute(
          'CREATE INDEX entries_parent ON entries(parent_id, created_at)',
        );
        await database.execute('CREATE INDEX entries_song ON entries(song_id)');
        await database.execute('''CREATE TABLE revisions (
          entry_id TEXT NOT NULL REFERENCES entries(id), number INTEGER NOT NULL,
          title TEXT NOT NULL, body TEXT NOT NULL, saved_at INTEGER NOT NULL,
          for_xiaotong INTEGER NOT NULL, allow_ai INTEGER NOT NULL,
          occurred_at INTEGER NOT NULL, PRIMARY KEY(entry_id, number)
        )''');
        await database.execute('''CREATE TABLE operations (
          id TEXT PRIMARY KEY, payload TEXT NOT NULL,
          entry_id TEXT NOT NULL REFERENCES entries(id), revision INTEGER NOT NULL
        )''');
        await database.execute('''CREATE TABLE drafts (
          id TEXT PRIMARY KEY, scope TEXT UNIQUE NOT NULL, payload TEXT NOT NULL
        )''');
      },
    ),
  );
  final occurredAt = DateTime.utc(2025, 1, 2, 3, 4, 5);
  final stamp = occurredAt.millisecondsSinceEpoch;
  final receipt = RecordDraft(
    id: 'fixture-operation',
    scope: 'fixture-operation',
    kind: DraftKind.create,
    entryId: 'fixture-entry',
    targetId: null,
    baseRevision: null,
    occurredAt: occurredAt,
    title: '旧记录',
    body: '首版库里的文字',
  );
  await database.insert('entries', {
    'id': receipt.entryId,
    'parent_id': null,
    'created_at': stamp,
    'occurred_at': stamp,
    'updated_at': stamp,
    'revision': 1,
    'title': receipt.title,
    'body': receipt.body,
    'for_xiaotong': 1,
    'allow_ai': 1,
    'song_id': null,
    'song_json': null,
  });
  await database.insert('revisions', {
    'entry_id': receipt.entryId,
    'number': 1,
    'title': receipt.title,
    'body': receipt.body,
    'saved_at': stamp,
    'for_xiaotong': 1,
    'allow_ai': 1,
    'occurred_at': stamp,
  });
  await database.insert('operations', {
    'id': receipt.id,
    'payload': jsonEncode(receipt.toJson()),
    'entry_id': receipt.entryId,
    'revision': 1,
  });
  await database.insert('drafts', {
    'id': 'fixture-draft',
    'scope': 'fixture-draft',
    'payload': jsonEncode({'body': receipt.body}),
  });
  await database.close();
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'tianlai-recording-test-',
    );
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfi,
    );
  });
  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  Future<RecordingDraft> prepare(String id, {RecordEntry? parent}) async {
    await repository.recordings.create(id, audioDraft(id, parent: parent));
    await writeTestWav(repository.recordings.sessionPath(id));
    await repository.recordings.setStatus(id, 'ready');
    return repository.recordings.reconcile(id);
  }

  test('首版库升级保留全部原表、权限、关系与旧操作回执', () async {
    final source = File(
      '../../output/development/foundation/production-records.sqlite',
    );
    final target = path.join(temporary.path, 'v1.sqlite');
    if (await source.exists()) {
      await source.copy(target);
    } else {
      await writeV1Fixture(target);
    }
    final before = await databaseFactoryFfi.openDatabase(target);
    expect(await before.getVersion(), 1);
    final preserved = <String, List<Map<String, Object?>>>{};
    for (final table in ['entries', 'revisions', 'operations', 'drafts']) {
      preserved[table] = await before.query(table, orderBy: 'rowid');
    }
    await before.close();
    final migrated = await RecordRepository.open(
      target,
      factory: databaseFactoryFfi,
    );
    final after = await databaseFactoryFfi.openDatabase(target);
    expect(await after.getVersion(), RecordRepository.schemaVersion);
    for (final table in preserved.keys) {
      expect(
        await after.query(
          table,
          columns: preserved[table]!.isEmpty
              ? null
              : preserved[table]!.first.keys.toList(),
          orderBy: 'rowid',
        ),
        preserved[table],
        reason: table,
      );
    }
    expect(await after.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    final receipt = preserved['operations']!.first;
    final previous = RecordDraft.fromJson(
      jsonDecode(receipt['payload'] as String) as Map<String, dynamic>,
    );
    expect(jsonEncode(previous.toJson()), receipt['payload']);
    expect((await migrated.save(previous)).id, receipt['entry_id']);
    await migrated.close();
  });

  test('进程死亡后按实际字节修复片段，保留顺序并且不重录', () async {
    await repository.recordings.create('killed', audioDraft('killed'));
    await writeTestWav(
      repository.recordings.sessionPath('killed'),
      ordinal: 1,
      seconds: 2,
      staleHeader: true,
    );
    await writeTestWav(
      repository.recordings.sessionPath('killed'),
      ordinal: 0,
      seconds: 60,
    );
    await repository.close();
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfi,
    );
    await repository.recordings.recover();
    final recovered = (await repository.recordings.pending()).single;
    expect(recovered.status, 'interrupted');
    expect(recovered.durationMs, 62000);
    expect(recovered.segments.map((item) => item.ordinal), [0, 1]);
    final checked = await RecordingStore.inspectWav(
      File(recovered.segments.last.path),
    );
    expect(checked!.durationMs, 2000);
    await repository.recordings.recover();
    expect((await repository.recordings.get('killed')).segments.length, 2);
  });

  test('纯原音保存、重试幂等、编辑原文不移除原音', () async {
    final original = await prepare('main');
    final entry = await repository.save(original.record);
    expect(entry.body, isEmpty);
    expect(entry.displayTitle, '一段原音');
    expect((await repository.save(original.record)).id, entry.id);
    expect(await repository.recordings.pending(), isEmpty);
    expect((await repository.recordings.forEntry(entry.id)).length, 1);
    final edit = RecordDraft(
      id: 'edit',
      scope: 'edit',
      kind: DraftKind.edit,
      entryId: entry.id,
      targetId: entry.id,
      baseRevision: 1,
      occurredAt: entry.occurredAt,
      body: '后来补写的文字',
    );
    final changed = await repository.save(edit);
    expect(changed.revision, 2);
    expect(
      (await repository.recordings.forEntry(
        entry.id,
      )).single.segments.single.digest,
      original.segments.single.digest,
    );
  });

  test('损坏检查点和坏片段不阻断其他原音及文字记录', () async {
    final store = repository.recordings;
    await store.create('damaged', audioDraft('damaged'));
    final directory = store.sessionPath('damaged');
    await File(path.join(directory, 'state.json')).writeAsString('{broken');
    await File(
      path.join(directory, 'segment-000000.wav'),
    ).writeAsBytes(List.filled(80, 255));
    await writeTestWav(directory, ordinal: 1, seconds: 2, staleHeader: true);
    await store.recover();
    final recovered = await store.get('damaged');
    expect(recovered.status, 'interrupted');
    expect(recovered.message, contains('检查点损坏'));
    expect(recovered.message, contains('片段 0 未能整理'));
    expect(recovered.segments.map((item) => item.ordinal), [1]);
    expect(recovered.durationMs, 2000);
    final text = RecordDraft.fromJson({
      ...audioDraft('text').toJson(),
      'recordingIds': <String>[],
      'body': '恢复之后的文字',
    });
    expect((await repository.save(text)).body, '恢复之后的文字');
    expect((await repository.save(recovered.record)).displayTitle, '一段原音');
    expect(
      await File(path.join(directory, 'segment-000000.wav')).exists(),
      isTrue,
    );
  });

  test('追加的目标、歌曲和父卡权限限制保持；改绑被拒绝', () async {
    final parent = await repository.save(
      RecordDraft(
        id: 'root',
        scope: 'root',
        kind: DraftKind.create,
        entryId: 'parent',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime(2026),
        body: '父卡',
        forXiaotong: false,
        allowAi: false,
        song: const SongSnapshot(id: 'song', title: '合成测试音', artist: '隔离测试'),
      ),
    );
    final original = await prepare('addition', parent: parent);
    final child = await repository.save(original.record);
    expect(child.parentId, parent.id);
    expect(child.song!.id, 'song');
    expect(await repository.effectiveFutureVisibility(child.id), false);
    expect(await repository.effectiveAiPermission(child.id), false);
    final other = await prepare('other', parent: parent);
    final rebound = RecordDraft.fromJson({
      ...other.record.toJson(),
      'targetId': 'changed',
    });
    await expectLater(repository.save(rebound), throwsA(isA<RecordConflict>()));
    expect((await repository.recordings.pending()).single.id, 'other');
  });

  test('缺失或被改动的文件不能报保存成功', () async {
    final original = await prepare('corrupt');
    await File(original.segments.single.path).writeAsBytes([1, 2, 3]);
    await expectLater(
      repository.save(original.record),
      throwsA(isA<RecordConflict>()),
    );
    expect(await repository.list(), isEmpty);
    expect((await repository.recordings.pending()).length, 1);
  });
}
