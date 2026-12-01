import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_share_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';

class FakeShareRenderer implements AlbumShareRenderer {
  final calls = <({AlbumShareTemplate template, AlbumShareRatio ratio})>[];

  @override
  Future<void> render({
    required String sourcePath,
    required String outputPath,
    required String quote,
    required String? signature,
    required String? date,
    required AlbumShareTemplate template,
    required AlbumShareRatio ratio,
    bool waveform = false,
  }) async {
    calls.add((template: template, ratio: ratio));
    await File(
      outputPath,
    ).writeAsBytes(const [137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3, 4]);
  }
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-share-');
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
    'templates and ratios produce non-empty PNG and never change original',
    () async {
      final originals = await repository.attachments.originalsDirectory.create(
        recursive: true,
      );
      final original = File(path.join(originals.path, 'share.png'))
        ..writeAsBytesSync([9, 8, 7, 6]);
      final media = await repository.attachments.registerCopied(
        id: 'share-image',
        filePath: original.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: '分享照片',
        width: 1,
        height: 1,
        durationMs: 0,
      );
      final photo = await repository.album.addPhoto(
        mediaId: media.id,
        capturedAt: DateTime(2024, 1, 1),
      );
      final before = sha256.convert(await original.readAsBytes()).toString();
      final renderer = FakeShareRenderer();
      final store = AlbumShareStore(repository, renderer: renderer);
      for (final template in AlbumShareTemplate.values) {
        for (final ratio in AlbumShareRatio.values) {
          final result = await store.create(
            photoId: photo.id,
            quote: '今天也要好好长大',
            signature: '爸爸',
            date: '2024年1月1日',
            template: template,
            ratio: ratio,
          );
          expect(await result.file.length(), greaterThan(8));
          expect((await result.file.readAsBytes()).take(8).toList(), [
            137,
            80,
            78,
            71,
            13,
            10,
            26,
            10,
          ]);
          expect(result.ratio, ratio);
        }
      }
      expect(renderer.calls.length, 12);
      expect(
        renderer.calls.map((call) => call.ratio).toSet(),
        AlbumShareRatio.values.toSet(),
      );
      final after = sha256.convert(await original.readAsBytes()).toString();
      expect(after, before);
    },
  );

  test('empty quote is rejected before rendering', () async {
    final renderer = FakeShareRenderer();
    final store = AlbumShareStore(repository, renderer: renderer);
    expect(
      () => store.create(
        photoId: 'missing',
        quote: '  ',
        signature: null,
        date: null,
        template: AlbumShareTemplate.clear,
        ratio: AlbumShareRatio.square,
      ),
      throwsA(isA<RecordConflict>()),
    );
    expect(renderer.calls, isEmpty);
  });
}
