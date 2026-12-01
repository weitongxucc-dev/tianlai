import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_importer.dart';
import 'package:tianlai/album/album_stories.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record_repository.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
final _bluePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgCF0FAAFYAQDfZmccAAAAAElFTkSuQmCC',
);

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-album-pending-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test('日期完整与缺日期的两张合成照片都落盘，缺日期进入统一待整理数据', () async {
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    Future<MediaAttachment> source(String id, List<int> bytes) async {
      final file = await File(
        path.join(originals.path, '$id.png'),
      ).writeAsBytes(bytes);
      return MediaAttachment(
        id: 'picked-$id',
        kind: AttachmentKind.image,
        mime: 'image/png',
        bytes: bytes.length,
        sha256: 'picked-$id-sha',
        displayName: '$id.png',
        path: file.path,
        sourceUri: null,
        width: 1,
        height: 1,
        durationMs: 0,
      );
    }

    final datedSource = await source('dated', _png);
    final pendingSource = await source('pending', _bluePng);
    final importer = AlbumImporter(repository.album, repository.attachments);
    final outcome = await importer.importAll(
      [datedSource, pendingSource],
      capturedAt: albumPendingDate,
      dates: {'picked-dated': DateTime(2024, 5, 1)},
    );

    expect(outcome.imported, 2);
    expect(outcome.failed, 0);
    final photos = await repository.album.list();
    expect(photos, hasLength(2));
    expect(photos.where(isPendingAlbumPhoto), hasLength(1));
    expect(
      photos
          .singleWhere((photo) => photo.media.id == 'picked-dated')
          .capturedAt,
      DateTime(2024, 5, 1),
    );
    final pending = photos.singleWhere(
      (photo) => photo.media.id == 'picked-pending',
    );
    expect(pending.capturedAt, albumPendingDate);
    expect(await File(datedSource.path).readAsBytes(), _png);
    expect(await File(pendingSource.path).readAsBytes(), _bluePng);
    expect(await File(pending.media.path).readAsBytes(), _bluePng);

    final stories = AlbumStories(repository.database);
    await stories.save(
      title: '合成成长册',
      pages: [
        (photoId: photos.first.id, caption: '有日期照片'),
        (photoId: pending.id, caption: '待整理照片'),
      ],
    );
    final saved = (await stories.list()).single;
    expect(saved.title, '合成成长册');
    expect(saved.pages.map((page) => page.photoId).toSet(), {
      photos.first.id,
      pending.id,
    });
    expect((await stories.list()).single.pages, hasLength(2));
  });
}
