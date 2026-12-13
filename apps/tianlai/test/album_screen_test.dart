import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_screen.dart';
import 'package:tianlai/album/album_stories.dart';
import 'package:tianlai/album/album_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/media/recording_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

/// 1×1 PNG，让 Image.file 有可解码的内容。
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

final Uint8List _bluePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgCF0FAAFYAQDfZmccAAAAAElFTkSuQmCC',
);

Widget wrap(RecordRepository repository, {String? photoId}) => MaterialApp(
  theme: buildTheme(),
  locale: const Locale('zh', 'CN'),
  supportedLocales: const [Locale('zh', 'CN')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: photoId == null
      ? AlbumScreen(repository: repository)
      : AlbumPhotoDetail(repository: repository, photoId: photoId),
);

void useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> pumpUi(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsWidgets);
}

Future<void> waitUntilGone(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(finder, findsNothing);
}

Map<String, Object?> photoMap(String id, String filePath) => {
  'id': id,
  'kind': 'image',
  'mime': 'image/png',
  'bytes': _png.length,
  'sha256': 'ignored',
  'displayName': '$id.png',
  'path': filePath,
  'width': 1,
  'height': 1,
  'durationMs': 0,
};

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  late Directory originals;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-album-screen-');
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
    imageCache.clear();
    imageCache.clearLiveImages();
    try {
      await temporary.delete(recursive: true);
    } on FileSystemException {
      // Windows 上图片解码可能短暂持有文件句柄；临时目录不参与断言。
    }
  });

  Future<({AlbumPhoto first, AlbumPhoto second})> addTwoPhotos() async {
    Future<AlbumPhoto> add(
      String id,
      Uint8List bytes,
      DateTime capturedAt,
    ) async {
      final file = await File(
        path.join(originals.path, '$id.png'),
      ).writeAsBytes(bytes);
      final media = await repository.attachments.registerCopied(
        id: id,
        filePath: file.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: '$id.png',
        width: 1,
        height: 1,
        durationMs: 0,
      );
      return repository.album.addPhoto(
        mediaId: media.id,
        capturedAt: capturedAt,
      );
    }

    return (
      first: await add('slide-first', _png, DateTime(2024, 5, 1)),
      second: await add('slide-second', _bluePng, DateTime(2024, 3, 1)),
    );
  }

  testWidgets('快速切图忽略迟到的详情，返回后恢复各自的未发送留言', (tester) async {
    useTallViewport(tester);
    final photos = (await tester.runAsync(() async {
      final photos = await addTwoPhotos();
      for (final (photo, body, link) in [
        (photos.first, '第一张已保存留言', '第一张关联记录'),
        (photos.second, '第二张已保存留言', '第二张关联记录'),
      ]) {
        await repository.save(
          _fixtureEntry(id: 'note-$body', body: body, photoId: photo.id),
        );
        await repository.save(
          _fixtureEntry(id: 'link-$link', body: link, mediaId: photo.media.id),
        );
      }
      return photos;
    }))!;
    final controlled = _ControlledAlbumRepository(repository);
    final lateSecond = Completer<void>();
    controlled.album.readPauses[photos.second.id] = lateSecond;
    final first = _preview(photos.first);
    final second = _preview(photos.second);
    final input = find.byType(TextField);

    await tester.pumpWidget(wrap(controlled, photoId: photos.first.id));
    await waitFor(tester, find.text('第一张已保存留言'));
    await waitFor(tester, find.bySemanticsLabel('第 2 张照片'));
    expect(find.text('第一张关联记录'), findsOneWidget);
    await tester.enterText(input, '第一张未发送');
    await tester.drag(first, const Offset(-250, 0));
    await tester.pump();
    expect(second, findsOneWidget);
    expect(first, findsNothing);
    expect(find.text('第一张已保存留言'), findsNothing);
    expect(find.text('第一张关联记录'), findsNothing);
    expect(find.text('拍摄于 2024年5月1日'), findsNothing);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('make-quote-card')))
          .onPressed,
      isNull,
    );
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.enterText(input, '第二张未发送');

    await tester.drag(second, const Offset(250, 0));
    await waitFor(tester, find.text('第一张已保存留言'));
    expect(tester.widget<TextField>(input).controller!.text, '第一张未发送');
    expect(controlled.album.photoReads, [
      photos.first.id,
      photos.second.id,
      photos.first.id,
    ]);
    lateSecond.complete();
    for (
      var attempt = 0;
      attempt < 12 &&
          !controlled.album.finishedLinkReads.contains(photos.second.id);
      attempt++
    ) {
      await pumpUi(tester);
    }
    expect(controlled.noteReads, [
      photos.first.id,
      photos.first.id,
      photos.second.id,
    ]);
    expect(controlled.album.finishedLinkReads, contains(photos.second.id));
    expect(first, findsOneWidget);
    expect(find.text('第一张已保存留言'), findsOneWidget);
    expect(find.text('第二张已保存留言'), findsNothing);
    expect(find.text('第二张关联记录'), findsNothing);

    await tester.tap(find.bySemanticsLabel('第 2 张照片'));
    await waitFor(tester, find.text('第二张已保存留言'));
    expect(find.text('第二张关联记录'), findsOneWidget);
    expect(find.text('第一张关联记录'), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, '第二张未发送');
    expect(tester.takeException(), isNull);
  });

  testWidgets('切图时发送只写入发起照片，其他照片的草稿可继续编辑和发送', (tester) async {
    useTallViewport(tester);
    final photos = (await tester.runAsync(addTwoPhotos))!;
    final controlled = _ControlledAlbumRepository(repository);
    final saveFirst = Completer<void>();
    controlled.savePauses[photos.first.id] = saveFirst;
    final first = _preview(photos.first);
    final second = _preview(photos.second);
    final input = find.byType(TextField);
    final send = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == '发送补充',
    );

    await tester.pumpWidget(wrap(controlled, photoId: photos.first.id));
    await waitFor(tester, find.text('拍摄于 2024年5月1日'));
    await waitFor(tester, find.bySemanticsLabel('第 2 张照片'));
    await tester.enterText(input, '给第一张的留言');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    expect(controlled.submissions.single.albumPhotoId, photos.first.id);
    expect(tester.widget<IconButton>(send).onPressed, isNull);

    await tester.drag(first, const Offset(-250, 0));
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(tester.widget<TextField>(input).enabled, isTrue);
    await tester.enterText(input, '给第二张的留言');
    await tester.drag(second, const Offset(250, 0));
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, '给第一张的留言');
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    await tester.drag(first, const Offset(-250, 0));
    await waitFor(tester, find.text('拍摄于 2024年3月1日'));
    final readsBeforeSave = controlled.album.photoReads.toList();
    saveFirst.complete();
    for (var attempt = 0; attempt < 12 && controlled.saved.isEmpty; attempt++) {
      await pumpUi(tester);
    }
    expect(controlled.saved.single.albumPhotoId, photos.first.id);
    expect(controlled.album.photoReads, readsBeforeSave);
    expect(find.text('给第一张的留言'), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, '给第二张的留言');

    final saveSecond = Completer<void>();
    controlled.savePauses[photos.second.id] = saveSecond;
    await tester.tap(send);
    await tester.pump();
    saveSecond.completeError(const RecordConflict('合成保存失败'));
    await waitFor(tester, find.textContaining('合成保存失败'));
    expect(tester.widget<TextField>(input).controller!.text, '给第二张的留言');
    expect(controlled.saved, hasLength(1));

    await tester.tap(send);
    await waitFor(tester, find.text('照片下的补充'));
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(find.text('给第二张的留言'), findsOneWidget);
    await tester.drag(second, const Offset(250, 0));
    await waitFor(tester, find.text('给第一张的留言'));
    expect(find.text('给第二张的留言'), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(controlled.submissions.map((draft) => draft.albumPhotoId), [
      photos.first.id,
      photos.second.id,
      photos.second.id,
    ]);
    await tester.runAsync(() async {
      final firstNote = (await repository.albumNotes(photos.first.id)).single;
      final secondNote = (await repository.albumNotes(photos.second.id)).single;
      expect(
        (firstNote.albumPhotoId, firstNote.body),
        (photos.first.id, '给第一张的留言'),
      );
      expect(
        (secondNote.albumPhotoId, secondNote.body),
        (photos.second.id, '给第二张的留言'),
      );
      expect(await File(photos.first.media.path).readAsBytes(), _png);
      expect(await File(photos.second.media.path).readAsBytes(), _bluePng);
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('混合批次预检区分有日期、缺日期和重复，并允许整批恢复导入', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final existingFile = File(path.join(originals.path, 'existing.png'))
      ..writeAsBytesSync(_png);
    final existingMedia = await tester.runAsync(
      () => repository.attachments.registerCopied(
        id: 'existing-media',
        filePath: existingFile.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: 'existing.png',
        width: 1,
        height: 1,
        durationMs: 0,
      ),
    );
    await tester.runAsync(
      () => repository.album.addPhoto(
        mediaId: existingMedia!.id,
        capturedAt: DateTime(2024, 1, 1),
      ),
    );
    final dated = File(path.join(originals.path, 'dated.png'))
      ..writeAsBytesSync(_bluePng);
    final missing = File(path.join(originals.path, 'missing.png'))
      ..writeAsBytesSync(_png);
    const channel = MethodChannel('app.yanzhen.tianlai/attachments');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'pickMultiple') return null;
      return {
        'items': [
          {
            ...photoMap('dated', dated.path),
            'sha256': 'dated-hash',
            'capturedDate': '2024-05-01',
          },
          {...photoMap('missing', missing.path), 'sha256': 'missing-hash'},
          {
            ...photoMap('duplicate', existingFile.path),
            'sha256': existingMedia!.sha256,
          },
        ],
        'failed': 0,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final reviewItems = [
      MediaAttachment(
        id: 'dated',
        kind: AttachmentKind.image,
        mime: 'image/png',
        bytes: _bluePng.length,
        sha256: 'dated-hash',
        displayName: 'dated.png',
        path: dated.path,
        sourceUri: null,
        width: 1,
        height: 1,
        durationMs: 0,
      ),
      MediaAttachment(
        id: 'missing',
        kind: AttachmentKind.image,
        mime: 'image/png',
        bytes: _png.length,
        sha256: 'missing-hash',
        displayName: 'missing.png',
        path: missing.path,
        sourceUri: null,
        width: 1,
        height: 1,
        durationMs: 0,
      ),
      MediaAttachment(
        id: 'duplicate',
        kind: AttachmentKind.image,
        mime: 'image/png',
        bytes: _png.length,
        sha256: existingMedia!.sha256,
        displayName: 'duplicate.png',
        path: existingFile.path,
        sourceUri: null,
        width: 1,
        height: 1,
        durationMs: 0,
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('zh', 'CN')],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const Key('open-import-review'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AlbumImportReview(
                    items: reviewItems,
                    dates: {'dated': DateTime(2024, 5, 1)},
                    duplicateIds: {'duplicate'},
                  ),
                ),
              ),
              child: const Text('打开导入预检'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-import-review')));
    await tester.pump();
    await waitFor(tester, find.text('导入照片预检'));
    expect(find.textContaining('本批次 3 张'), findsOneWidget);
    expect(find.text('EXIF · 2024年5月1日 · 可归入相应日期'), findsOneWidget);
    expect(find.text('将进入待整理，不阻断本批次导入'), findsOneWidget);
    expect(find.text('相册中已有相同原图，默认不重复导入'), findsOneWidget);
    expect(find.text('重复 · 跳过'), findsNWidgets(2));
    expect(find.text('确认导入 2 张，跳过 1 张重复照片'), findsOneWidget);

    await tester.tap(find.text('确认导入 2 张，跳过 1 张重复照片'));
    await tester.pumpAndSettle();
    expect(find.text('导入照片预检'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('相册入口打开待整理与成长册工作区，显示草稿并保留编辑导出入口', (tester) async {
    useTallViewport(tester);
    final photos = (await tester.runAsync(addTwoPhotos))!;
    await tester.runAsync(
      () => repository.album.updateCapturedDate(
        photoId: photos.first.id,
        capturedAt: albumPendingDate,
      ),
    );
    final stories = AlbumStories(repository.database);
    await tester.runAsync(
      () => stories.save(
        title: '六岁的秋天',
        pages: [
          (photoId: photos.first.id, caption: '第一张合成照片'),
          (photoId: photos.second.id, caption: '第二张合成照片'),
        ],
      ),
    );
    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.byTooltip('成长故事'));
    await tester.tap(find.byTooltip('成长故事'));
    await waitFor(tester, find.text('待整理与成长册'));
    expect(find.text('待整理照片'), findsOneWidget);
    expect(find.text('成长册草稿'), findsOneWidget);
    expect(find.text('六岁的秋天'), findsOneWidget);
    expect(find.byTooltip('导出成长册'), findsOneWidget);
    await tester.tap(find.text('六岁的秋天'));
    await waitFor(tester, find.text('编辑故事'));
    expect(find.text('保存'), findsOneWidget);
    expect(find.text('选入照片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未配置出生日期时按已补充的拍摄年份浏览多张照片', (tester) async {
    useTallViewport(tester);
    final first = File(path.join(originals.path, 'first.png'))
      ..writeAsBytesSync(_png);
    final second = File(path.join(originals.path, 'second.png'))
      ..writeAsBytesSync(_bluePng);
    const channel = MethodChannel('app.yanzhen.tianlai/attachments');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pickMultiple') {
        return {
          'items': [
            photoMap('first', first.path),
            {...photoMap('second', second.path), 'sha256': 'second-hash'},
          ],
          'failed': 0,
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('还没有相片'));
    await tester.tap(find.text('添加照片'));
    await pumpUi(tester);
    await waitFor(tester, find.text('导入照片预检'));
    expect(find.text('缺少拍摄日期'), findsNWidgets(2));
    for (var n = 0; n < 2; n++) {
      await tester.tap(find.text('补日期').first);
      await pumpUi(tester);
      await tester.tap(find.text('确定'));
      await pumpUi(tester);
    }
    await tester.tap(find.text('确认导入 2 张'));
    await waitFor(tester, find.text('${DateTime.now().year} 年'));
    expect(find.text('待整理'), findsNothing);

    expect(find.text('2 张'), findsOneWidget);
    final photos = await tester.runAsync(() => repository.album.list());
    expect(photos!.length, 2);
    expect(photos.map((photo) => photo.media.id).toSet(), {'first', 'second'});
    for (final photo in photos) {
      expect(File(photo.media.path).existsSync(), isTrue);
    }

    await tester.tap(find.text(dateLabel(DateTime.now())).first);
    await waitFor(tester, find.text('修改拍摄日期'));
    // 未配置生日时照片详情不再重复一行状态，日期与修改入口已足够。
    expect(find.text('未配置出生日期'), findsNothing);
  });

  testWidgets('修改拍摄日期后详情和相册分组立即更新', (tester) async {
    useTallViewport(tester);
    final file = File(path.join(originals.path, 'redate.png'))
      ..writeAsBytesSync(_png);
    final media = await tester.runAsync(
      () => repository.attachments.registerCopied(
        id: 'redate',
        filePath: file.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: 'redate.png',
        width: 1,
        height: 1,
        durationMs: 0,
      ),
    );
    await tester.runAsync(
      () => repository.album.configureBirthDate(DateTime(2022, 5, 1)),
    );
    await tester.runAsync(
      () => repository.album.addPhoto(
        mediaId: media!.id,
        capturedAt: DateTime(2024, 3, 1),
      ),
    );

    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('1 岁'));
    await tester.tap(find.text('2024年3月1日'));
    await waitFor(tester, find.text('修改拍摄日期'));
    await pumpUi(tester);
    expect(find.text('拍摄于 2024年3月1日'), findsOneWidget);

    await tester.tap(find.text('修改拍摄日期'));
    await pumpUi(tester);
    final dialog = find.byType(DatePickerDialog);
    expect(dialog, findsOneWidget);
    await tester.tap(
      find.descendant(of: dialog, matching: find.byIcon(Icons.edit_outlined)),
    );
    await tester.pump();
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      '2023/3/1',
    );
    await tester.pump();
    await tester.tap(find.descendant(of: dialog, matching: find.text('确定')));
    await pumpUi(tester);
    await waitFor(tester, find.text('拍摄于 2023年3月1日'));

    expect(find.text('0 岁'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await waitUntilGone(tester, find.text('拍摄于 2023年3月1日'));
    await waitFor(tester, find.text('0 岁'));
    expect(find.text('1 岁'), findsNothing);
  });

  testWidgets('相册日期位于图像下方', (tester) async {
    useTallViewport(tester);
    final file = File(path.join(originals.path, 'caption.png'))
      ..writeAsBytesSync(_png);
    final media = await tester.runAsync(
      () => repository.attachments.registerCopied(
        id: 'caption',
        filePath: file.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: 'caption.png',
        width: 1,
        height: 1,
        durationMs: 0,
      ),
    );
    await tester.runAsync(
      () => repository.album.addPhoto(
        mediaId: media!.id,
        capturedAt: DateTime(2024, 3, 1),
      ),
    );

    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('2024年3月1日'));
    final tile = tester.getRect(
      find
          .ancestor(
            of: find.text('2024年3月1日'),
            matching: find.byType(TianlaiGlassCard),
          )
          .first,
    );
    final band = tester.getRect(find.byKey(const Key('album-photo-caption')));
    final caption = tester.getRect(find.text('2024年3月1日'));

    expect(
      band.top,
      greaterThanOrEqualTo(tester.getRect(find.byType(Image).first).bottom),
    );
    expect(band.bottom, moreOrLessEquals(tile.bottom));
    expect(band.height, lessThan(tile.height / 2));
    expect(tile.bottom - caption.bottom, lessThan(24));
  });

  testWidgets('制作金句卡关闭后输入框与控制器一起释放', (tester) async {
    useTallViewport(tester);
    final file = File(path.join(originals.path, 'quote.png'))
      ..writeAsBytesSync(_png);
    final media = await tester.runAsync(
      () => repository.attachments.registerCopied(
        id: 'quote',
        filePath: file.path,
        kind: AttachmentKind.image,
        mime: 'image/png',
        displayName: 'quote.png',
        width: 1,
        height: 1,
        durationMs: 0,
      ),
    );
    await tester.runAsync(
      () => repository.album.addPhoto(
        mediaId: media!.id,
        capturedAt: DateTime(2024, 3, 1),
      ),
    );

    await tester.pumpWidget(wrap(repository));
    await waitFor(tester, find.text('2024年3月1日'));
    await tester.tap(find.text('2024年3月1日'));
    await waitFor(tester, find.byKey(const Key('make-quote-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('make-quote-card')));
    await pumpUi(tester);
    expect(find.text('预览 PNG'), findsOneWidget);

    const renderChannel = MethodChannel('app.yanzhen.tianlai/album_share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? generated;
    messenger.setMockMethodCallHandler(renderChannel, (call) async {
      expect(call.arguments['ratio'], 'story');
      expect(call.arguments['template'], 'dark');
      expect(call.arguments['quote'], '一句话');
      generated = call.arguments['outputPath'] as String;
      File(generated!).writeAsBytesSync(_png);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(renderChannel, null));
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      '一句话',
    );
    await tester.tap(find.text('暗房胶片'));
    await tester.tap(find.text('9:16'));
    await tester.tap(find.text('预览 PNG'));
    await waitFor(tester, find.text('金句卡预览'));
    await pumpUi(tester);
    final preview = tester.widget<Image>(
      find.descendant(
        of: find.byType(AlertDialog).last,
        matching: find.byType(Image),
      ),
    );
    expect(
      (preview.image as MemoryImage).bytes,
      File(generated!).readAsBytesSync(),
    );
    await tester.tap(find.text('返回编辑'));
    await pumpUi(tester);
    expect(find.text('一句话'), findsOneWidget);
    expect(file.readAsBytesSync(), _png);
    await tester.tap(find.text('取消'));
    await pumpUi(tester);
    await waitUntilGone(tester, find.text('预览 PNG'));
    expect(find.text('修改拍摄日期'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Finder _preview(AlbumPhoto photo) =>
    find.byKey(ValueKey('album-photo-preview:${photo.id}'));

RecordDraft _fixtureEntry({
  required String id,
  required String body,
  String? photoId,
  String? mediaId,
}) => RecordDraft(
  id: id,
  scope: 'album-test:$id',
  kind: DraftKind.create,
  entryId: id,
  targetId: null,
  baseRevision: null,
  albumPhotoId: photoId,
  occurredAt: DateTime(2024, 5, 1),
  body: body,
  forXiaotong: false,
  allowAi: false,
  attachmentIds: [?mediaId],
);

/// 只拦住选定的读写，完成后仍使用真实 SQLite 仓库。
class _ControlledAlbumRepository implements RecordRepository {
  _ControlledAlbumRepository(this.backing)
    : album = _ControlledAlbum(backing.album);

  final RecordRepository backing;
  @override
  final _ControlledAlbum album;
  final noteReads = <String>[];
  final savePauses = <String, Completer<void>>{};
  final submissions = <RecordDraft>[];
  final saved = <RecordEntry>[];

  @override
  RecordingStore get recordings => backing.recordings;

  @override
  Future<List<RecordEntry>> albumNotes(String photoId) {
    noteReads.add(photoId);
    return backing.albumNotes(photoId);
  }

  @override
  Future<RecordEntry> save(RecordDraft draft) async {
    submissions.add(draft);
    await savePauses.remove(draft.albumPhotoId)?.future;
    final entry = await backing.save(draft);
    saved.add(entry);
    return entry;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ControlledAlbum extends AlbumStore {
  _ControlledAlbum(AlbumStore backing)
    : super(backing.database, backing.attachments);

  final readPauses = <String, Completer<void>>{};
  final photoReads = <String>[];
  final finishedLinkReads = <String>[];

  @override
  Future<AlbumPhoto> get(String id) async {
    photoReads.add(id);
    await readPauses.remove(id)?.future;
    return super.get(id);
  }

  @override
  Future<List<RecordEntry>> linkedEntries(String photoId) async {
    final links = await super.linkedEntries(photoId);
    finishedLinkReads.add(photoId);
    return links;
  }
}
