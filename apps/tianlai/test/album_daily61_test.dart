import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_screen.dart';
import 'package:tianlai/album/album_stories.dart';
import 'package:tianlai/album/album_store.dart';
import 'package:tianlai/album/growth_book_export.dart';
import 'package:tianlai/album/story_screen.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();
  TestWidgetsFlutterBinding.ensureInitialized();
  const render = MethodChannel('app.yanzhen.tianlai/album_share');
  const save = MethodChannel('app.yanzhen.tianlai/backup');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  late RecordRepository repo;
  late AlbumPhoto photo;
  late File original;

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('album-daily61-');
    addTearDown(() async {
      imageCache.clear();
      imageCache.clearLiveImages();
      // The Windows decoder can still hold the file just after disposal.
      for (var retry = 0; ; retry++) {
        try {
          await temp.delete(recursive: true);
          break;
        } on FileSystemException catch (error) {
          if (!Platform.isWindows ||
              error.osError?.errorCode != 32 ||
              retry >= 10) {
            rethrow;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });
    repo = await RecordRepository.open(
      '${temp.path}/album.sqlite',
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);
    final originals = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    original = await File('${originals.path}/photo.png').writeAsBytes(png);
    final media = await repo.attachments.registerCopied(
      id: 'synthetic',
      filePath: original.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '合成照片',
      width: 1,
      height: 1,
      durationMs: 0,
    );
    photo = await repo.album.addPhoto(
      mediaId: media.id,
      capturedAt: albumPendingDate,
    );
    await repo.album.configureBirthDate(DateTime(2020, 1, 1));
    await repo.save(
      RecordDraft(
        id: 'note',
        scope: 'album',
        entryId: 'caption',
        kind: DraftKind.create,
        targetId: null,
        baseRevision: null,
        albumPhotoId: photo.id,
        occurredAt: DateTime(2026, 2, 1),
        body: '早春的树叶。',
      ),
    );
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(render, null);
    messenger.setMockMethodCallHandler(save, null);
  });

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(ready(), isTrue);
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await waitFor(tester, () => target.evaluate().isNotEmpty);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('保存金句卡取消或拒绝后可原样重试，临时图片清理，原件与照片留言不变', (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final attempts = <File>[];
    final quotes = <String>[];
    messenger.setMockMethodCallHandler(render, (call) async {
      quotes.add(call.arguments['quote'] as String);
      File(call.arguments['outputPath'] as String).writeAsBytesSync(png);
      return null;
    });
    messenger.setMockMethodCallHandler(save, (call) async {
      final file = File(call.arguments['path'] as String);
      attempts.add(file);
      expect(file.readAsBytesSync(), png);
      if (attempts.length == 1) return false;
      if (attempts.length == 2) {
        throw PlatformException(
          code: 'backup',
          message: 'denied: ${file.path}',
        );
      }
      return true;
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AlbumPhotoDetail(repository: repo, photoId: photo.id),
      ),
    );
    await waitFor(tester, () => find.text('早春的树叶。').evaluate().isNotEmpty);
    expect(find.text('出生前'), findsNothing);
    await tap(tester, find.byKey(const Key('make-quote-card')));
    await waitFor(tester, () => find.text('早春的树叶').evaluate().isNotEmpty);
    expect(find.text('日期与年龄'), findsNothing);
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      '写给春天',
    );
    for (var i = 1; i <= 3; i++) {
      await tap(tester, find.text('预览 PNG'));
      await tap(tester, find.text('保存 PNG'));
      await waitFor(tester, () => attempts.length == i);
      if (i < 3) {
        expect(
          find.textContaining(i == 1 ? '已取消保存' : '未能保存金句卡'),
          findsOneWidget,
        );
        expect(find.textContaining('album-shares'), findsNothing);
        expect(find.text('写给春天'), findsOneWidget);
        expect(find.text('金句卡已保存到手机'), findsNothing);
      }
      await waitFor(tester, () => !attempts.last.existsSync());
    }
    expect(quotes, List.filled(3, '写给春天'));
    expect(find.text('金句卡已保存到手机'), findsOneWidget);
    expect(original.readAsBytesSync(), png);
    expect(
      (await tester.runAsync(() => repo.albumNotes(photo.id)))!.single.body,
      '早春的树叶。',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('成长册导出不写入待确认的占位日期，取消后保留说明、章节与原图', (tester) async {
    final stories = AlbumStories(repo.database);
    await tester.runAsync(
      () => stories.save(
        title: '早春',
        pages: [(photoId: photo.id, caption: '嫩叶')],
        chapters: {photo.id: '河边'},
      ),
    );
    final pages = <Map>[];
    File? exported;
    messenger.setMockMethodCallHandler(render, (call) async {
      pages.add((call.arguments['pages'] as List).single as Map);
      File(
        call.arguments['outputPath'] as String,
      ).writeAsStringSync('%PDF-1.4');
      return null;
    });
    messenger.setMockMethodCallHandler(save, (call) async {
      exported = File(call.arguments['path'] as String);
      return false;
    });
    await tester.runAsync(() async {
      final story = (await stories.list()).single;
      await GrowthBookExport(repo).pdf(story, repo.supportDirectory);
      expect(pages.single['date'], isEmpty);
      await repo.album.updateCapturedDate(
        photoId: photo.id,
        capturedAt: DateTime(2026, 1, 30),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: StoryScreen(repository: repo, openPhoto: (_, _) async {}),
      ),
    );
    await tap(tester, find.byTooltip('导出成长册'));
    await tap(tester, find.text('成长册 PDF'));
    await waitFor(tester, () => exported != null && !exported!.existsSync());
    expect(pages.map((page) => page['date']), ['', '2026年1月30日']);
    expect(pages.last['caption'], '嫩叶');
    expect(pages.last['chapter'], '河边');
    expect(find.textContaining('已取消导出'), findsOneWidget);
    expect(find.text('已保存到所选位置'), findsNothing);
    expect(
      (await tester.runAsync(stories.list))!.single.pages.single.photoId,
      photo.id,
    );
    expect(original.readAsBytesSync(), png);
    await tester.pumpWidget(const SizedBox());
  });
}
