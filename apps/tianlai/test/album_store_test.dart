import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/album/album_stories.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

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
    temporary = await Directory.systemTemp.createTemp('tianlai-album-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test(
    'age grouping is unavailable until configured and reuses photo originals',
    () async {
      expect(await repository.album.ageConfig(), isNull);
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      final imageFile = File(path.join(originals.path, 'album.jpg'))
        ..writeAsBytesSync([1, 2, 3]);
      final image = await repository.attachments.registerCopied(
        id: 'album-image',
        filePath: imageFile.path,
        kind: AttachmentKind.image,
        mime: 'image/jpeg',
        displayName: '童年照片.jpg',
        width: 100,
        height: 80,
        durationMs: 0,
      );
      final photo = await repository.album.addPhoto(
        mediaId: image.id,
        capturedAt: DateTime(2024, 3, 1),
      );
      final secondFile = File(path.join(originals.path, 'later.jpg'))
        ..writeAsBytesSync([2, 3, 4]);
      final secondImage = await repository.attachments.registerCopied(
        id: 'later-image',
        filePath: secondFile.path,
        kind: AttachmentKind.image,
        mime: 'image/jpeg',
        displayName: 'later.jpg',
        width: 80,
        height: 100,
        durationMs: 0,
      );
      final other = await repository.album.addPhoto(
        mediaId: secondImage.id,
        capturedAt: DateTime(2025, 3, 1),
      );
      final stories = AlbumStories(repository.database);
      await stories.save(
        title: '两年',
        pages: [
          (photoId: photo.id, caption: '第一年'),
          (photoId: other.id, caption: '第二年'),
        ],
      );
      final story = (await stories.list()).single;
      await stories.save(
        original: story,
        title: '年表',
        pages: story.pages.reversed.toList(),
      );
      final edited = (await stories.list()).single;
      expect(edited.pages.first, (photoId: other.id, caption: '第二年'));
      await expectLater(
        stories.dissolve(story),
        throwsA(isA<RecordConflict>()),
      );
      await stories.dissolve(edited);
      expect(await stories.list(), isEmpty);
      expect((await repository.album.list()).map((p) => p.id), [
        other.id,
        photo.id,
      ]);
      expect(await imageFile.exists(), isTrue);
      expect(repository.album.ageAt(photo.capturedAt, null), isNull);
      await repository.album.configureBirthDate(DateTime(2022, 5, 1));
      final config = await repository.album.ageConfig();
      expect(repository.album.ageAt(photo.capturedAt, config), 1);
      expect(repository.album.groupLabel(photo, config), '1 岁');
      expect((await repository.album.get(photo.id)).media.id, image.id);
    },
  );

  test(
    'album notes and voice notes keep photo relation and record permissions',
    () async {
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      final imageFile = File(path.join(originals.path, 'relation.jpg'))
        ..writeAsBytesSync([4, 5, 6]);
      final image = await repository.attachments.registerCopied(
        id: 'relation-image',
        filePath: imageFile.path,
        kind: AttachmentKind.image,
        mime: 'image/jpeg',
        displayName: '关系照片.jpg',
        width: 10,
        height: 10,
        durationMs: 0,
      );
      final photo = await repository.album.addPhoto(
        mediaId: image.id,
        capturedAt: DateTime(2020, 1, 1),
      );
      await repository.save(
        RecordDraft(
          id: 'linked-record-operation',
          scope: 'linked-record',
          kind: DraftKind.create,
          entryId: 'linked-record',
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime.now(),
          body: '关联照片的记录',
          forXiaotong: false,
          allowAi: false,
          attachmentIds: [image.id],
        ),
      );
      expect(
        (await repository.album.linkedEntries(photo.id)).single.forXiaotong,
        isFalse,
      );
      await repository.save(
        RecordDraft(
          id: 'album-note-operation',
          scope: 'album-note',
          kind: DraftKind.create,
          entryId: 'album-note',
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime.now(),
          body: '照片下的文字补充',
          albumPhotoId: photo.id,
          forXiaotong: true,
          allowAi: false,
        ),
      );
      final notes = await repository.albumNotes(photo.id);
      expect(notes.single.albumPhotoId, photo.id);
      expect((await repository.list()).map((entry) => entry.id), [
        'linked-record',
      ]);

      final voice = RecordDraft(
        id: 'album-voice-operation',
        scope: 'album-voice',
        kind: DraftKind.create,
        entryId: 'album-voice',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        albumPhotoId: photo.id,
        recordingIds: ['album-voice-recording'],
      );
      await repository.recordings.create('album-voice-recording', voice);
      await writeWav(
        File(
          path.join(
            repository.recordings.sessionPath('album-voice-recording'),
            'segment-000000.wav',
          ),
        ),
      );
      await repository.recordings.setStatus('album-voice-recording', 'ready');
      await repository.recordings.reconcile('album-voice-recording');
      await repository.save(voice);
      expect((await repository.albumNotes(photo.id)).length, 2);
    },
  );

  test('修改拍摄日期后按新年龄重新分组，非法日期保留原值', () async {
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final imageFile = File(path.join(originals.path, 'redate.jpg'))
      ..writeAsBytesSync([7, 8, 9]);
    final image = await repository.attachments.registerCopied(
      id: 'redate-image',
      filePath: imageFile.path,
      kind: AttachmentKind.image,
      mime: 'image/jpeg',
      displayName: '重新分组.jpg',
      width: 10,
      height: 10,
      durationMs: 0,
    );
    await repository.album.configureBirthDate(DateTime(2022, 5, 1));
    final photo = await repository.album.addPhoto(
      mediaId: image.id,
      capturedAt: DateTime(2024, 3, 1),
    );
    final config = await repository.album.ageConfig();
    expect(repository.album.groupLabel(photo, config), '1 岁');

    final updated = await repository.album.updateCapturedDate(
      photoId: photo.id,
      capturedAt: DateTime(2023, 3, 1),
    );
    expect(updated.capturedAt, DateTime(2023, 3, 1));
    expect(repository.album.groupLabel(updated, config), '0 岁');

    final today = DateTime.now();
    final tomorrow = DateTime(
      today.year,
      today.month,
      today.day,
    ).add(const Duration(days: 1));
    await expectLater(
      repository.album.updateCapturedDate(
        photoId: photo.id,
        capturedAt: tomorrow,
      ),
      throwsA(
        isA<RecordConflict>().having(
          (error) => error.message,
          'message',
          contains('不能晚于今天'),
        ),
      ),
    );
    await expectLater(
      repository.album.updateCapturedDate(
        photoId: photo.id,
        capturedAt: DateTime(1899, 12, 31),
      ),
      throwsA(
        isA<RecordConflict>().having(
          (error) => error.message,
          'message',
          contains('1900'),
        ),
      ),
    );

    final unchanged = await repository.album.get(photo.id);
    expect(unchanged.capturedAt, DateTime(2023, 3, 1));
  });
}
