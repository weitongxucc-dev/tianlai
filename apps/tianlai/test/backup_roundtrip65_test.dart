import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

import 'local_backup_test.dart' show recordDraft, writeWav;

void main() {
  sqfliteFfiInit();
  late Directory temp;
  late RecordRepository repo;
  late File backup;

  Future<void> open(String folder) async {
    repo = await RecordRepository.open(
      path.join(temp.path, folder, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('backup-roundtrip65-');
    backup = File(path.join(temp.path, 'copy.zip'));
    await open('source');
  });
  tearDown(() async {
    await repo.close();
    await temp.delete(recursive: true);
  });

  Future<File> record(String id, RecordDraft draft) async {
    await repo.recordings.create(id, draft);
    final wav = File(
      path.join(repo.recordings.sessionPath(id), 'segment-000000.wav'),
    );
    await writeWav(wav);
    final bytes = await wav.readAsBytes();
    bytes.last = id.codeUnitAt(0);
    await wav.writeAsBytes(bytes);
    await repo.recordings.setStatus(id, 'ready');
    await repo.recordings.reconcile(id);
    return wav;
  }

  test('取消补充录音后保留同编号草稿的手写内容与照片，断开源目录后仍可保存和重开', () async {
    final root = recordDraft('main', 'pond', recordingIds: ['saved']);
    final wav = await record('saved', root);
    final sound = await wav.readAsBytes();
    await repo.save(root);
    final initial = RecordDraft(
      id: 'audio-removed',
      scope: 'audio:removed',
      entryId: 'leaf',
      kind: DraftKind.append,
      targetId: root.entryId,
      baseRevision: null,
      recordingIds: const ['removed'],
      occurredAt: DateTime(2026, 6, 22),
    );
    final cancelled = await record('removed', initial);
    final cancelledBytes = await cancelled.readAsBytes();
    final dir = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final photo = await File(path.join(dir.path, 'leaf.png')).writeAsBytes(png);
    await repo.attachments.registerCopied(
      id: 'photo',
      filePath: photo.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '新叶.png',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    final edited = initial
        .withContent(
          title: '',
          body: '这朵花今天开了',
          forXiaotong: false,
          allowAi: false,
          occurredAt: initial.occurredAt,
        )
        .withAttachments(['photo']);
    await repo.saveDraft(edited);
    await repo.recordings.setStatus('removed', 'discarded');
    await LocalBackupStore(repo).exportTo(backup);
    final archive = ZipDecoder().decodeBytes(await backup.readAsBytes());
    expect(
      archive.findFile('files/recordings/removed/segment-000000.wav'),
      isNull,
    );
    expect(archive.findFile('files/media-originals/leaf.png'), isNotNull);
    expect(await cancelled.readAsBytes(), cancelledBytes);
    expect((await repo.readDraft(edited.scope))!.recordingIds, ['removed']);
    await repo.close();
    await Directory(
      path.join(temp.path, 'source'),
    ).rename(path.join(temp.path, 'offline'));
    expect(await wav.exists(), isFalse);
    expect(await photo.exists(), isFalse);
    await open('restored');
    final importer = LocalBackupStore(repo);
    expect((await importer.importFrom(backup)).skipped, isFalse);
    expect((await importer.importFrom(backup)).skipped, isTrue);
    await repo.close();
    await open('restored');
    expect(await repo.recordings.pending(), isEmpty);
    expect(await repo.additions(root.entryId), isEmpty);
    final recovered = (await repo.listDrafts()).single;
    expect(recovered.scope, edited.scope);
    expect(recovered.body, edited.body);
    expect(recovered.recordingIds, isEmpty);
    expect(recovered.attachmentIds, ['photo']);
    await repo.save(recovered);
    await repo.close();
    await open('restored');
    final saved = (await repo.additions(root.entryId)).single;
    expect(
      (saved.id, saved.body, saved.occurredAt),
      ('leaf', edited.body, edited.occurredAt),
    );
    expect((saved.forXiaotong, saved.allowAi), (false, false));
    expect(await repo.recordings.forEntry(saved.id), isEmpty);
    final image = (await repo.attachments.forEntry(saved.id)).single;
    final audio = (await repo.recordings.forEntry(root.entryId)).single;
    for (final (file, expected) in [
      (image.path, png),
      (audio.segments.single.path, sound),
    ]) {
      expect(path.isWithin(path.join(temp.path, 'restored'), file), isTrue);
      expect(await File(file).readAsBytes(), expected);
    }
    expect(await repo.listDrafts(), isEmpty);
  });

  test('草稿引用的照片缺少原件登记时不生成看似完整的副本', () async {
    final draft = recordDraft('edit', 'leaf', attachmentIds: ['missing']);
    await repo.saveDraft(draft);
    await expectLater(
      LocalBackupStore(repo).exportTo(backup),
      throwsA(isA<RecordConflict>()),
    );
    expect(await backup.exists(), isFalse);
    expect((await repo.readDraft(draft.scope))!.attachmentIds, ['missing']);
  });
}
