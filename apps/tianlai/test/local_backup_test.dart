import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

RecordDraft recordDraft(
  String operation,
  String entry, {
  DraftKind kind = DraftKind.create,
  String? target,
  int? baseRevision,
  SongSnapshot? song,
  bool forXiaotong = true,
  bool allowAi = true,
  List<String> attachmentIds = const [],
  List<String> recordingIds = const [],
  String body = '备份闭环测试',
}) => RecordDraft(
  id: operation,
  scope: operation,
  kind: kind,
  entryId: entry,
  targetId: target,
  baseRevision: baseRevision,
  occurredAt: DateTime(2026, 11, 13),
  title: '备份记录',
  body: body,
  forXiaotong: forXiaotong,
  allowAi: allowAi,
  song: song,
  attachmentIds: attachmentIds,
  recordingIds: recordingIds,
);

Future<void> writeWav(File file) async {
  final header = ByteData(44);
  void ascii(int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      header.setUint8(offset + index, value.codeUnitAt(index));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 68, Endian.little);
  ascii(8, 'WAVEfmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 16000, Endian.little);
  header.setUint32(28, 32000, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, 32, Endian.little);
  await file.writeAsBytes([
    ...header.buffer.asUint8List(),
    ...List<int>.filled(32, 0),
  ]);
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-backup-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'source', 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test(
    'exports all record relations and restores idempotently into an isolated install',
    () async {
      const song = SongSnapshot(
        id: 'backup-song',
        title: '备份歌曲',
        artist: '合成作者',
      );
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      final imageFile = File(path.join(originals.path, 'image.png'))
        ..writeAsBytesSync([1, 2, 3, 4]);
      final videoFile = File(path.join(originals.path, 'video.mp4'))
        ..writeAsBytesSync([5, 6, 7, 8, 9]);
      final image = await repository.attachments.registerCopied(
        id: 'backup-image',
        filePath: imageFile.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: '照片.png',
        width: 12,
        height: 8,
        durationMs: 0,
      );
      final video = await repository.attachments.registerCopied(
        id: 'backup-video',
        filePath: videoFile.path,
        kind: AttachmentKind.video,
        mime: 'video/mp4',
        displayName: '视频.mp4',
        width: 1920,
        height: 1080,
        durationMs: 1250,
      );
      final link = await repository.attachments.addLink(
        'https://example.test/backup',
      );

      final audio = recordDraft(
        'audio-operation',
        'backup-entry',
        song: song,
        forXiaotong: false,
        allowAi: false,
        recordingIds: ['backup-recording'],
      );
      await repository.recordings.create('backup-recording', audio);
      await writeWav(
        File(
          path.join(
            repository.recordings.sessionPath('backup-recording'),
            'segment-000000.wav',
          ),
        ),
      );
      await repository.recordings.setStatus('backup-recording', 'ready');
      await repository.recordings.reconcile('backup-recording');
      await repository.save(
        audio.copyWithAttachments([image.id, video.id, link.id]),
      );
      await repository.save(
        recordDraft(
          'backup-addition-operation',
          'backup-addition',
          kind: DraftKind.append,
          target: 'backup-entry',
          attachmentIds: [link.id],
          body: '卡片补充也要恢复',
        ),
      );
      await repository.save(
        recordDraft(
          'backup-edit-operation',
          'backup-entry',
          kind: DraftKind.edit,
          target: 'backup-entry',
          baseRevision: 1,
          song: const SongSnapshot(
            id: 'changed-song',
            title: '编辑时不能改绑',
            artist: '测试',
          ),
          forXiaotong: false,
          allowAi: false,
          body: '第二版正文',
        ),
      );

      final package = File(path.join(temporary.path, 'backup.zip'));
      final exported = await LocalBackupStore(repository).exportTo(package);
      expect(exported.bytes, greaterThan(0));
      expect(await package.exists(), isTrue);

      final restored = await RecordRepository.open(
        path.join(temporary.path, 'restored', 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
      final importResult = await LocalBackupStore(restored).importFrom(package);
      expect(importResult.skipped, isFalse);
      final root = await restored.get('backup-entry');
      expect(root.body, '第二版正文');
      expect(root.song!.toJson(), song.toJson());
      expect(root.forXiaotong, isFalse);
      expect(root.allowAi, isFalse);
      expect((await restored.additions(root.id)).single.parentId, root.id);
      expect((await restored.history(root.id)).map((item) => item.body), [
        '第二版正文',
        '备份闭环测试',
      ]);
      expect(
        (await restored.attachments.forEntry(root.id)).map((item) => item.id),
        [image.id, video.id, link.id],
      );
      expect(
        (await restored.recordings.forEntry(
          root.id,
        )).single.segments.single.bytes,
        76,
      );
      expect(
        await File(
          (await restored.recordings.forEntry(
            root.id,
          )).single.segments.single.path,
        ).exists(),
        isTrue,
      );
      final second = await LocalBackupStore(restored).importFrom(package);
      expect(second.skipped, isTrue);
      expect(await restored.list(), hasLength(1));
      await restored.close();
    },
  );
}

extension on RecordDraft {
  RecordDraft copyWithAttachments(List<String> ids) => RecordDraft(
    id: id,
    scope: scope,
    kind: kind,
    entryId: entryId,
    targetId: targetId,
    baseRevision: baseRevision,
    occurredAt: occurredAt,
    title: title,
    body: body,
    forXiaotong: forXiaotong,
    allowAi: allowAi,
    song: song,
    recordingIds: recordingIds,
    attachmentIds: ids,
  );
}
