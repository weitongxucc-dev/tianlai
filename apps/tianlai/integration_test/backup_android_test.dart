import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/export/local_backup.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

Future<void> writeSyntheticWav(File file) async {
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
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android export and isolated restore keep media and relations', (
    tester,
  ) async {
    final support = await getApplicationSupportDirectory();
    final suffix = DateTime.now().microsecondsSinceEpoch;
    final sourcePath = path.join(
      support.path,
      'backup-android-source-$suffix.sqlite',
    );
    final restoredPath = path.join(
      support.path,
      'backup-android-restored-$suffix.sqlite',
    );
    var source = await RecordRepository.open(sourcePath);
    final originals = await source.attachments.originalsDirectory.create(
      recursive: true,
    );
    final imageFile = File(path.join(originals.path, 'android-$suffix.png'))
      ..writeAsBytesSync([1, 2, 3, 4]);
    final videoFile = File(path.join(originals.path, 'android-$suffix.mp4'))
      ..writeAsBytesSync([5, 6, 7, 8]);
    final image = await source.attachments.registerCopied(
      id: 'android-backup-image-$suffix',
      filePath: imageFile.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: 'Android 合成图片',
      width: 10,
      height: 10,
      durationMs: 0,
    );
    final video = await source.attachments.registerCopied(
      id: 'android-backup-video-$suffix',
      filePath: videoFile.path,
      kind: AttachmentKind.video,
      mime: 'video/mp4',
      displayName: 'Android 合成视频',
      width: 320,
      height: 240,
      durationMs: 1000,
    );
    final link = await source.attachments.addLink(
      'https://example.test/android-backup',
    );
    final record = RecordDraft(
      id: 'android-backup-operation-$suffix',
      scope: 'android-backup-$suffix',
      kind: DraftKind.create,
      entryId: 'android-backup-entry-$suffix',
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime.now(),
      body: 'Android 隔离恢复',
      forXiaotong: false,
      allowAi: false,
      song: const SongSnapshot(id: 'android-song', title: '合成歌曲', artist: '测试'),
      attachmentIds: [image.id, video.id, link.id],
      recordingIds: ['android-backup-recording-$suffix'],
    );
    await source.recordings.create(record.recordingIds.single, record);
    final recordingFile = File(
      path.join(
        source.recordings.sessionPath(record.recordingIds.single),
        'segment-000000.wav',
      ),
    );
    await writeSyntheticWav(recordingFile);
    await source.recordings.setStatus(record.recordingIds.single, 'ready');
    await source.recordings.reconcile(record.recordingIds.single);
    await source.save(record);
    final package = File(path.join(support.path, 'backup-android-$suffix.zip'));
    await LocalBackupStore(source).exportTo(package);
    await source.close();

    var restored = await RecordRepository.open(restoredPath);
    final imported = await LocalBackupStore(restored).importFrom(package);
    expect(imported.skipped, isFalse);
    expect((await restored.list()).single.song!.id, 'android-song');
    expect((await restored.list()).single.forXiaotong, isFalse);
    expect((await restored.attachments.forEntry(record.entryId)).length, 3);
    expect(
      (await restored.recordings.forEntry(record.entryId)).single.segments,
      hasLength(1),
    );
    final repeated = await LocalBackupStore(restored).importFrom(package);
    expect(repeated.skipped, isTrue);
    expect(await restored.list(), hasLength(1));
    await restored.close();
    await File(sourcePath).delete();
    await File(restoredPath).delete();
    await package.delete();
    await imageFile.delete();
    await videoFile.delete();
    await tester.pump();
  });
}
