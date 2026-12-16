import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_screen.dart';
import 'package:tianlai/life/life_related_photos.dart';
import 'package:tianlai/life/life_screen.dart';
import 'package:tianlai/life/life_sources.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai/ui/entry_composer.dart';

import 'life_screen_test.dart' show pumpUi, useTallViewport, waitFor;

void main() {
  sqfliteFfiInit();
  late RecordRepository repo;
  final first = DateTime(2026, 2, 28);
  final next = DateTime(2026, 3, 1);
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  setUp(() async {
    final folder = await Directory.systemTemp.createTemp('record-day60-');
    addTearDown(() async {
      try {
        await folder.delete(recursive: true);
      } on PathAccessException {
        // Windows may still hold a handle while finishing image decoding.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await folder.delete(recursive: true);
      }
    });
    repo = await RecordRepository.open(
      '${folder.path}/test.db',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    addTearDown(() {
      imageCache.clear();
      imageCache.clearLiveImages();
    });
  });

  Future<String> prepare() async {
    final originals = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    final file = await File('${originals.path}/leaf.png').writeAsBytes(png);
    final media = await repo.attachments.registerCopied(
      id: 'leaf',
      filePath: file.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '叶子.png',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    final photo = await repo.album.addPhoto(
      mediaId: media.id,
      capturedAt: first,
    );
    await repo.save(
      RecordDraft(
        id: 'start',
        scope: 'new',
        kind: DraftKind.create,
        entryId: 'root',
        targetId: null,
        baseRevision: null,
        occurredAt: first,
        body: '第一次去花园。',
        allowAi: false,
        forXiaotong: true,
      ),
    );
    final note = await repo.save(
      RecordDraft(
        id: 'add',
        scope: 'append:root',
        kind: DraftKind.append,
        entryId: 'note',
        targetId: 'root',
        baseRevision: null,
        occurredAt: first,
        body: '拍到了新叶。',
        attachmentIds: [media.id],
        allowAi: true,
        forXiaotong: true,
      ),
    );
    await repo.save(
      RecordDraft(
        id: 'correct',
        scope: 'edit:note',
        kind: DraftKind.edit,
        entryId: note.id,
        targetId: note.id,
        baseRevision: note.revision,
        occurredAt: next,
        body: note.body,
        allowAi: true,
        forXiaotong: true,
      ),
    );
    await repo.album.updateCapturedDate(photoId: photo.id, capturedAt: next);
    expect(await loadLifeRelatedPhotos(repo, first), isEmpty);
    expect((await repo.get('root')).occurredAt, first);
    return photo.id;
  }

  testWidgets('补照片并改日后，从生活回到原图和补充，继续记仍保存在原手札下', (tester) async {
    useTallViewport(tester);
    final photo = await tester.runAsync(prepare);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: LifeScreen(
          repository: repo,
          sources: LifeSources.notConnected,
          now: () => next,
        ),
      ),
    );
    Future<void> open(Finder button) async {
      await waitFor(tester, button);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await pumpUi(tester);
    }

    await open(find.byKey(ValueKey('life-photo-$photo')));
    await waitFor(tester, find.byKey(ValueKey('album-photo-preview:$photo')));
    Navigator.of(tester.element(find.byType(AlbumPhotoDetail))).pop();
    await tester.pumpAndSettle();
    await open(find.byKey(ValueKey('life-photo-records-$photo')));
    await waitFor(tester, find.text('叶子.png'));
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      'note',
    );
    expect(find.byType(EntryComposer), findsNothing);
    expect(
      tester.widget<EntryAiPanel>(find.byType(EntryAiPanel)).allowAi,
      isFalse,
    );
    await open(find.text('回到原手札继续记'));
    await waitFor(tester, find.byType(EntryComposer));
    expect(
      tester.widget<EntryComposer>(find.byType(EntryComposer)).parent!.id,
      'root',
    );
    await tester.enterText(find.byType(TextField), '后来开花了。');
    await open(find.byTooltip('发送补充'));
    await waitFor(tester, find.text('后来开花了。'));
    await tester.runAsync(() async {
      expect(await repo.additions('note'), isEmpty);
      expect(await repo.additions('root'), hasLength(2));
      final original = (await repo.attachments.forEntry('note')).single;
      expect(original.id, (await repo.album.get(photo!)).media.id);
      expect(await File(original.path).readAsBytes(), png);
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpUi(tester);
  });
}
