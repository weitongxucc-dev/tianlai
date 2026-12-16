import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/sync/local_sync.dart';

import 'local_backup_test.dart' show recordDraft, writeWav;

void main() {
  sqfliteFfiInit();
  test('实际副本仅带走在用原件和可恢复草稿，取消录音及散落文件留在本机', () async {
    final temp = await Directory.systemTemp.createTemp('backup-privacy-');
    addTearDown(() => temp.delete(recursive: true));
    Future<RecordRepository> open(String name) async {
      final repo = await RecordRepository.open(
        path.join(temp.path, name, 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(repo.close);
      return repo;
    }

    final source = await open('source');
    final originals = await source.attachments.originalsDirectory.create(
      recursive: true,
    );
    for (final id in ['shared', 'editing', 'abandoned', 'loose']) {
      final file = await File(
        path.join(originals.path, '$id.png'),
      ).writeAsBytes(utf8.encode(id));
      if (id == 'loose') continue;
      await source.attachments.registerCopied(
        id: id,
        filePath: file.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: '$id.png',
        width: 2,
        height: 2,
        durationMs: 0,
      );
    }
    final recordings = source.recordings;
    for (final id in ['saved', 'interrupted', 'cancelled', 'detached']) {
      final draft = recordDraft(
        'op-$id',
        'entry-$id',
        recordingIds: [id],
        attachmentIds: switch (id) {
          'saved' => ['shared'],
          'cancelled' => ['shared', 'abandoned'],
          _ => [],
        },
      );
      await recordings.create(id, draft);
      final wav = File(
        path.join(recordings.sessionPath(id), 'segment-000000.wav'),
      );
      await writeWav(wav);
      final samples = await wav.readAsBytes();
      samples.last = id.codeUnitAt(0);
      await wav.writeAsBytes(samples);
      await recordings.setStatus(
        id,
        id == 'interrupted' ? 'interrupted' : 'ready',
      );
      await recordings.reconcile(id);
      if (id == 'saved') await source.save(draft);
      if (id == 'cancelled') await source.saveDraft(draft);
    }
    // An older installation may have kept the registration after detaching
    // the recording. The entry itself still exists.
    await source.database.update(
      'recording_drafts',
      {'committed_entry_id': 'entry-saved'},
      where: 'id = ?',
      whereArgs: ['detached'],
    );
    await recordings.setStatus('cancelled', 'discarded');
    final cancelled = File(
      (await recordings.segments('cancelled')).single.path,
    );
    final original = await cancelled.readAsBytes();
    final savedBytes = await File(
      (await recordings.segments('saved')).single.path,
    ).readAsBytes();
    await source.saveDraft(
      recordDraft(
        'edit',
        'editing-entry',
        attachmentIds: ['editing'],
        recordingIds: ['cancelled'],
      ),
    );
    await writeWav(
      File(path.join(recordings.sessionPath('saved'), 'segment-000001.wav')),
    );
    await LocalSyncStore.setMediaStateOn(
      source.database,
      mediaId: 'recording:cancelled',
      operationId: 'upload-cancelled',
      state: SyncMediaState.ready,
    );
    final target = File(path.join(temp.path, 'backup.zip'));
    await LocalBackupStore(source).exportTo(target);
    final archive = ZipDecoder().decodeBytes(await target.readAsBytes());
    final manifest =
        jsonDecode(utf8.decode(archive.findFile('manifest.json')!.content))
            as Map;
    final data = utf8.decode(archive.findFile('data.json')!.content);
    final tables = jsonDecode(data)['tables'] as Map;
    const files = [
      'data.json',
      'files/recordings/saved/segment-000000.wav',
      'files/recordings/interrupted/segment-000000.wav',
      'files/media-originals/shared.png',
      'files/media-originals/editing.png',
    ];
    expect(
      archive.files.map((f) => f.name),
      unorderedEquals(['manifest.json', ...files]),
    );
    expect(
      (manifest['files'] as List).map((f) => f['archivePath']),
      unorderedEquals(files),
    );
    expect(data, isNot(contains('cancelled')));
    expect(data, isNot(contains('detached')));
    expect(data, isNot(contains('abandoned')));
    expect(data, contains('recording:saved'));
    for (final (table, count) in [
      ('recording_drafts', 2),
      ('recording_segments', 2),
      ('media_originals', 4),
    ]) {
      expect(tables[table], hasLength(count));
      expect(manifest['rowCounts'][table], count);
    }
    final restored = await open('restored');
    await LocalBackupStore(restored).importFrom(target);
    final saved = (await restored.recordings.forEntry('entry-saved')).single;
    expect(await File(saved.segments.single.path).readAsBytes(), savedBytes);
    final pending = (await restored.recordings.pending()).single;
    expect(pending.id, 'interrupted');
    await restored.recordings.validateReady(pending.record);
    final edit = (await restored.readDraft('edit'))!;
    expect(edit.recordingIds, isEmpty);
    expect(edit.attachmentIds, ['editing']);
    await restored.attachments.validateReady(edit);
    expect(
      (await restored.attachments.forEntry('entry-saved')).single.id,
      'shared',
    );
    expect(
      await Directory(restored.recordings.sessionPath('cancelled')).exists(),
      isFalse,
    );
    expect(await cancelled.readAsBytes(), original);
    expect((await recordings.get('cancelled')).status, 'discarded');
    expect(await source.readDraft('op-cancelled'), isNotNull);
    expect((await source.readDraft('edit'))!.recordingIds, ['cancelled']);
  });
}
