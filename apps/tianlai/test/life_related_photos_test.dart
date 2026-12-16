import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_screen.dart';
import 'package:tianlai/album/album_store.dart';
import 'package:tianlai/life/life_day_screen.dart';
import 'package:tianlai/life/life_related_photos.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'life_screen_test.dart'
    show pumpUi, useTallViewport, waitFor, waitUntilGone;

void main() {
  sqfliteFfiInit();
  late RecordRepository repository;
  final day = DateTime(2026, 3, 8);
  final tomorrow = DateTime(2026, 3, 9);

  setUp(() async {
    final folder = await Directory.systemTemp.createTemp(
      'life-related-photos-',
    );
    addTearDown(() async {
      try {
        await folder.delete(recursive: true);
      } on PathAccessException {
        // The Windows image decoder may still hold a test photo briefly.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        try {
          await folder.delete(recursive: true);
        } on PathAccessException {
          // The synthetic folder remains in the system temp directory.
        }
      }
    });
    repository = await RecordRepository.open(
      '${folder.path}/records.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repository.close);
    addTearDown(() {
      imageCache.clear();
      imageCache.clearLiveImages();
    });
  });

  Future<AlbumPhoto> photo(String name, DateTime captured) async {
    final originals = await repository.attachments.originalsDirectory.create(
      recursive: true,
    );
    final file = await File('${originals.path}/$name.png').writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    final media = await repository.attachments.registerCopied(
      id: name,
      filePath: file.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '$name.png',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    return repository.album.addPhoto(mediaId: media.id, capturedAt: captured);
  }

  Future<void> note(
    String id, {
    String? mediaId,
    DateTime? occurred,
    bool private = false,
    String? parent,
  }) async {
    await repository.save(
      RecordDraft(
        id: 'draft-$id',
        scope: 'life-photos-$id',
        entryId: id,
        targetId: parent,
        kind: parent == null ? DraftKind.create : DraftKind.append,
        baseRevision: null,
        occurredAt: occurred ?? day,
        title: '合成手札',
        body: '普通的手札内容。',
        attachmentIds: [?mediaId],
        forXiaotong: !private,
        allowAi: false,
      ),
    );
  }

  Finder tile(AlbumPhoto photo) =>
      find.byKey(ValueKey('life-photo-${photo.id}'));

  test('只按拍摄日读取，关联来自当天手札的真附件并尊重父项隐私', () async {
    final linked = await photo('linked', DateTime(2026, 3, 8, 23, 59));
    final sameDay = await photo('same-day', day);
    final private = await photo('private', day);
    final otherDate = await photo('other-date', tomorrow);
    final earlier = await photo('earlier', DateTime(2026, 3, 7, 23, 59));

    await note('linked-note', mediaId: linked.media.id);
    await note(
      'past-note',
      mediaId: sameDay.media.id,
      occurred: earlier.capturedAt,
    );
    await note('private-root', private: true);
    await note(
      'private-child',
      mediaId: private.media.id,
      parent: 'private-root',
    );
    await note('other-date-note', mediaId: otherDate.media.id);

    final results = await loadLifeRelatedPhotos(
      repository,
      DateTime(2026, 3, 8, 21),
    );
    expect(
      results.map((row) => row.id),
      unorderedEquals([linked.id, sameDay.id, private.id]),
    );
    expect(
      {for (final row in results) row.id: row.linkedToDayRecord},
      {linked.id: true, sameDay.id: false, private.id: false},
    );
    expect(
      results.every((row) => row.available && row.capturedDay == day),
      isTrue,
    );
    expect(
      (await loadLifeRelatedPhotos(repository, tomorrow)).single.id,
      otherDate.id,
    );
    await repository.album.updateCapturedDate(
      photoId: linked.id,
      capturedAt: tomorrow,
    );
    expect(
      (await loadLifeRelatedPhotos(repository, day)).map((row) => row.id),
      isNot(contains(linked.id)),
    );
  });

  testWidgets('生活时间线回到同一张相册原件，返回后切换仅看手札隐藏照片', (tester) async {
    useTallViewport(tester);
    late AlbumPhoto sameDay;
    late AlbumPhoto linked;
    await tester.runAsync(() async {
      sameDay = await photo('unrelated', day);
      linked = await photo('attached', day);
      await note(
        'note',
        mediaId: linked.media.id,
        occurred: DateTime(2026, 3, 8, 8),
      );
      await photo('tomorrow', tomorrow);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: LifeScreen(
          repository: repository,
          sources: LifeSources.notConnected,
          now: () => DateTime(2026, 3, 8, 12),
        ),
      ),
    );
    await waitFor(tester, tile(sameDay));
    expect(find.text('同日相册照片'), findsOneWidget);
    expect(find.text('已关联当天手札'), findsOneWidget);
    expect(find.text('00:00'), findsNothing);

    await tester.ensureVisible(tile(sameDay));
    await tester.tap(tile(sameDay));
    await waitFor(tester, find.byType(AlbumPhotoDetail));
    expect(
      tester.widget<AlbumPhotoDetail>(find.byType(AlbumPhotoDetail)).photoId,
      sameDay.id,
    );
    Navigator.of(tester.element(find.byType(AlbumPhotoDetail))).pop();
    await pumpUi(tester);
    await waitFor(tester, tile(sameDay));

    await tester.tap(find.byTooltip('生活选项'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('仅看手札'),
        matching: find.byWidgetPredicate(
          (widget) => widget is CheckedPopupMenuItem,
        ),
      ),
    );
    await waitUntilGone(tester, tile(sameDay));
    expect(tile(linked), findsNothing);
    expect(find.text('合成手札'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
  });

  testWidgets('单日详情重查原件，文件移除后留在当天并给出缺失提示', (tester) async {
    useTallViewport(tester);
    late AlbumPhoto saved;
    await tester.runAsync(() async {
      saved = await photo('removable', day);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: LifeDayScreen(repository: repository, day: day),
      ),
    );
    await waitFor(tester, tile(saved));
    await tester.runAsync(() => File(saved.media.path).delete());
    await tester.ensureVisible(tile(saved));
    await tester.tap(tile(saved));
    await waitFor(tester, find.text('本机原件暂不可用'));
    expect(find.byType(AlbumPhotoDetail), findsNothing);
    expect(find.byType(LifeDayScreen), findsOneWidget);
    expect(tester.widget<ListTile>(tile(saved)).onTap, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
  });
}
