import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/album/album_screen.dart';
import 'package:tianlai/album/album_share_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android album groups explicit age and opens photo notes', (
    tester,
  ) async {
    final support = await getApplicationSupportDirectory();
    final suffix = DateTime.now().microsecondsSinceEpoch;
    final databasePath = path.join(
      support.path,
      'album-android-$suffix.sqlite',
    );
    var repository = await RecordRepository.open(databasePath);
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final file = File(path.join(originals.path, 'album-$suffix.png'))
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
          '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      );
    final media = await repository.attachments.registerCopied(
      id: 'album-android-media-$suffix',
      filePath: file.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '隔离相册照片',
      width: 32,
      height: 32,
      durationMs: 0,
    );
    final photo = await repository.album.addPhoto(
      mediaId: media.id,
      capturedAt: DateTime(2024, 3, 1),
    );
    await repository.album.configureBirthDate(DateTime(2022, 5, 1));
    await repository.save(
      RecordDraft(
        id: 'album-android-note-$suffix',
        scope: 'album-android-note-$suffix',
        kind: DraftKind.create,
        entryId: 'album-android-note-entry-$suffix',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        body: 'Android 相册文字补充',
        albumPhotoId: photo.id,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AlbumScreen(repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 岁'), findsOneWidget);
    expect(find.text('年龄来源：用户配置的出生日期 2022年5月1日'), findsOneWidget);
    await tester.tap(find.text('2024年3月1日'));
    await tester.pumpAndSettle();
    expect(find.text('照片下的补充'), findsOneWidget);
    expect(find.text('Android 相册文字补充'), findsOneWidget);
    expect(find.byKey(const Key('album-text-note')), findsOneWidget);
    expect(find.byKey(const Key('album-voice-note')), findsOneWidget);

    final shares = AlbumShareStore(repository);
    for (final ratio in AlbumShareRatio.values) {
      final result = await shares.create(
        photoId: photo.id,
        quote: '今天也要好好长大',
        signature: null,
        date: null,
        template: AlbumShareTemplate.clear,
        ratio: ratio,
      );
      final codec = await ui.instantiateImageCodec(
        await result.file.readAsBytes(),
      );
      final frame = await codec.getNextFrame();
      expect(
        (frame.image.width, frame.image.height),
        switch (ratio) {
          AlbumShareRatio.square => (2048, 2048),
          AlbumShareRatio.portrait => (1536, 2048),
          AlbumShareRatio.story => (1152, 2048),
        },
      );
      frame.image.dispose();
      codec.dispose();
    }
    expect(
      () => shares.create(
        photoId: photo.id,
        quote: List<String>.filled(200, '很').join(),
        signature: null,
        date: null,
        template: AlbumShareTemplate.clear,
        ratio: AlbumShareRatio.square,
      ),
      throwsA(isA<PlatformException>()),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await repository.close();
    await File(databasePath).delete();
    await file.delete();
  });
}
