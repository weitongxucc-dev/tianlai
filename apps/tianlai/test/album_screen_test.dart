import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_screen.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

/// 1×1 PNG，让 Image.file 有可解码的内容。
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

Widget wrap(RecordRepository repository) => MaterialApp(
  theme: buildTheme(),
  locale: const Locale('zh', 'CN'),
  supportedLocales: const [Locale('zh', 'CN')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: AlbumScreen(repository: repository),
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

  testWidgets('未配置出生日期时一次导入多张照片并进入待整理', (tester) async {
    useTallViewport(tester);
    final first = File(path.join(originals.path, 'first.png'))
      ..writeAsBytesSync(_png);
    final second = File(path.join(originals.path, 'second.png'))
      ..writeAsBytesSync(_png);
    const channel = MethodChannel('app.yanzhen.tianlai/attachments');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pickMultiple') {
        return {
          'items': [
            photoMap('first', first.path),
            photoMap('second', second.path),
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
    await tester.tap(find.text('确定'));
    await waitFor(tester, find.text('待整理'));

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

  testWidgets('相册日期贴在照片底部而不是浮在中间', (tester) async {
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
          .ancestor(of: find.text('2024年3月1日'), matching: find.byType(InkWell))
          .first,
    );
    final band = tester.getRect(find.byKey(const Key('album-photo-caption')));
    final caption = tester.getRect(find.text('2024年3月1日'));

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
    expect(find.text('生成 PNG'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '一句话');
    await tester.tap(find.text('取消'));
    await pumpUi(tester);
    await waitUntilGone(tester, find.text('生成 PNG'));
    expect(find.text('修改拍摄日期'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
