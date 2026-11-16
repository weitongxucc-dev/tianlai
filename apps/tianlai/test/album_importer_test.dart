import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_importer.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

MediaAttachment picked(String id, String filePath) => MediaAttachment(
  id: id,
  kind: AttachmentKind.image,
  mime: 'image/jpeg',
  bytes: 3,
  sha256: 'ignored',
  displayName: '$id.jpg',
  path: filePath,
  sourceUri: null,
  width: 10,
  height: 10,
  durationMs: 0,
);

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  late Directory originals;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-album-import-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test('批量导入共用拍摄日期，单张失败不影响其他照片', () async {
    final first = File(path.join(originals.path, 'first.jpg'))
      ..writeAsBytesSync([1, 2, 3]);
    final second = File(path.join(originals.path, 'second.jpg'))
      ..writeAsBytesSync([4, 5, 6]);
    final missingPath = path.join(originals.path, 'missing.jpg');

    final outcome =
        await AlbumImporter(
          repository.album,
          repository.attachments,
        ).importAll([
          picked('first', first.path),
          picked('missing', missingPath),
          picked('second', second.path),
        ], capturedAt: DateTime(2021, 6, 1));

    expect(outcome.imported, 2);
    expect(outcome.failed, 1);
    expect(outcome.failure, isA<RecordConflict>());

    final photos = await repository.album.list();
    expect(photos.length, 2);
    expect(
      photos.map((photo) => photo.capturedAt),
      everyElement(DateTime(2021, 6, 1)),
    );
    expect(photos.map((photo) => photo.media.id).toSet(), {'first', 'second'});
    for (final photo in photos) {
      expect(File(photo.media.path).existsSync(), isTrue);
    }
  });

  test('未配置出生日期时仍可导入、修改日期，配置后自动归组', () async {
    final file = File(path.join(originals.path, 'unsorted.jpg'))
      ..writeAsBytesSync([9, 9, 9]);
    final outcome =
        await AlbumImporter(repository.album, repository.attachments).importAll(
          [picked('unsorted', file.path)],
          capturedAt: DateTime(2023, 2, 1),
        );

    expect(outcome.imported, 1);
    expect(await repository.album.ageConfig(), isNull);
    final imported = (await repository.album.list()).single;
    expect(repository.album.groupLabel(imported, null), '无法按已配置年龄分组');

    final updated = await repository.album.updateCapturedDate(
      photoId: imported.id,
      capturedAt: DateTime(2024, 6, 1),
    );
    expect(updated.capturedAt, DateTime(2024, 6, 1));

    await repository.album.configureBirthDate(DateTime(2022, 5, 1));
    final config = await repository.album.ageConfig();
    expect(repository.album.groupLabel(updated, config), '2 岁');
  });
}
