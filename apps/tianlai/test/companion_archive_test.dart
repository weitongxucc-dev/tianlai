import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/album/album_screen.dart';
import 'package:tianlai/companion/companion_screen.dart';
import 'package:tianlai/export/backup_device.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/personal_profile.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

import 'companion_test_support.dart';

const _archiveTitle = '备份与找回记录';
const _backupChannel = MethodChannel('app.yanzhen.tianlai/backup');
final _search = find.byKey(const Key('companion-search'));

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 120; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(condition(), isTrue);
}

Future<void> _find(WidgetTester tester, Finder finder) async {
  await _waitFor(tester, () => finder.evaluate().isNotEmpty);
  expect(finder, findsOneWidget);
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _openArchive(WidgetTester tester) async {
  await tester.tap(find.byTooltip('陪伴设置'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text('查找与备份'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.text(_archiveTitle), findsOneWidget);
}

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late RecordRepository repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'tianlai-companion-archive-',
    );
    repository = await RecordRepository.open(
      path.join(directory.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    imageCache.clear();
    imageCache.clearLiveImages();
    await repository.close();
    for (var attempt = 0; ; attempt++) {
      try {
        await directory.delete(recursive: true);
        break;
      } on FileSystemException catch (error) {
        if (attempt >= 10 || error.osError?.errorCode != 32) rethrow;
        // Windows 的图片解码线程可能还持有测试 PNG 的句柄。
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Future<void> home(
    WidgetTester tester, {
    RecordRepository? source,
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: CompanionScreen(
          repository: source ?? repository,
          now: () => DateTime(2026, 11, 29),
        ),
      ),
    );
    await _find(tester, _search);
  }

  testWidgets('1.4 的 390dp 小桐预览明确标识身份与隐私并能退出到作者入口', (tester) async {
    final date = DateTime(2026, 11, 29);
    await tester.runAsync(() async {
      await repository.saveProfile(PersonalProfile(readerName: '小桐'));
      await insertRecord(
        repository,
        id: 'reader-public',
        createdAt: date,
        title: '留给小桐的公开记录',
      );
      await insertRecord(
        repository,
        id: 'reader-private',
        createdAt: date,
        title: '仅作者可见的私密记录',
        forXiaotong: false,
      );
      await insertRecord(
        repository,
        id: 'reader-parent-hidden',
        createdAt: date,
        parentId: 'reader-private',
        title: '私密主记录下的公开补充',
      );
      await insertRecord(
        repository,
        id: 'reader-child-hidden',
        createdAt: date,
        parentId: 'reader-public',
        title: '公开主记录下的私密补充',
        forXiaotong: false,
      );
      await insertRecord(
        repository,
        id: 'reader-child-public',
        createdAt: date,
        parentId: 'reader-public',
        title: '留给小桐的公开补充',
      );
    });
    await home(tester, scale: 2);
    await _openArchive(tester);
    final preview = find.text('留给小桐预览');
    await tester.scrollUntilVisible(
      preview,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await _find(tester, preview.hitTestable());
    await tester.tap(preview);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await _find(tester, find.text('小桐阅读视角预览'));
    final notice = find.text('私密内容已隐藏');
    expect(notice, findsOneWidget);
    final overlay = tester
        .element(notice)
        .findAncestorWidgetOfExactType<AnnotatedRegion<SystemUiOverlayStyle>>();
    expect(overlay?.value.statusBarIconBrightness, Brightness.dark);
    await _find(tester, find.text('留给小桐的公开记录'));
    final dates = find.text('2026年11月29日');
    expect(dates, findsNWidgets(2));
    for (final element in dates.evaluate()) {
      expect((element.widget as Text).style?.fontFamily, 'MiSans');
    }
    expect(find.text('留给小桐的公开补充'), findsOneWidget);
    expect(find.text('仅作者可见的私密记录'), findsNothing);
    expect(find.text('私密主记录下的公开补充'), findsNothing);
    expect(find.text('公开主记录下的私密补充'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);

    final exit = find.widgetWithText(TextButton, '退出预览');
    expect(exit.hitTestable(), findsOneWidget);
    expect(tester.getSize(exit).height, greaterThanOrEqualTo(48));
    await tester.tap(exit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(_archiveTitle), findsOneWidget);
    expect(find.text('小桐阅读视角预览'), findsNothing);
    await _back(tester);
    await _find(tester, _search);
    expect(find.byTooltip('陪伴设置'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('陪伴搜索覆盖历史记录及照片，定位详情后返回继续查找', (tester) async {
    final old = DateTime(2024, 5, 18, 8);
    late String photoId;
    await tester.runAsync(() async {
      await insertRecord(
        repository,
        id: 'old-record',
        title: '渡口纪事',
        createdAt: old,
        body: '那天去河边。',
        allowAi: false,
      );
      await insertRecord(
        repository,
        id: 'record-note',
        parentId: 'old-record',
        createdAt: old,
        body: '蓝色纸船经过桥洞。',
      );
      final photo = await insertPhoto(
        repository,
        id: 'old-photo',
        capturedAt: old,
      );
      photoId = photo.id;
      await insertRecord(
        repository,
        id: 'photo-note',
        albumPhotoId: photoId,
        createdAt: old,
        body: '蓝色纸船的近照。',
      );
      await insertRecord(
        repository,
        id: 'other-record',
        title: '近期无关记录',
        createdAt: DateTime(2026, 11, 29),
        body: '窗边有一盆兰花。',
      );
    });
    await home(tester);
    final record = find.byKey(const ValueKey('companion-record:old-record'));
    final photo = find.byKey(ValueKey('companion-photo:$photoId'));
    expect(record, findsNothing);
    expect(photo, findsNothing);
    final inProgress = find.text('进行中');
    await tester.scrollUntilVisible(
      inProgress,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await _find(tester, inProgress.hitTestable());
    await tester.tap(inProgress);
    await _find(tester, find.text('没有进行中的任务'));
    await tester.enterText(_search, '蓝色纸船');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _find(tester, record);
    expect(find.text('补充中提到「蓝色纸船」'), findsOneWidget);
    expect(find.text('已排除 AI'), findsOneWidget);
    expect(find.text('近期无关记录'), findsNothing);

    await tester.ensureVisible(record);
    await tester.tap(record);
    await _find(tester, find.byType(RecordDetail));
    expect(
      tester.widget<RecordDetail>(find.byType(RecordDetail)).entryId,
      'old-record',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _back(tester);
    await _find(tester, _search);
    expect(tester.widget<TextField>(_search).controller?.text, '蓝色纸船');
    await tester.scrollUntilVisible(
      photo,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    final match = find.descendant(
      of: photo,
      matching: find.text('补充：蓝色纸船的近照。'),
    );
    await tester.ensureVisible(match);
    await _find(tester, match.hitTestable());
    await tester.tap(match);
    await _find(tester, find.byType(AlbumPhotoDetail));
    expect(
      tester.widget<AlbumPhotoDetail>(find.byType(AlbumPhotoDetail)).photoId,
      photoId,
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _back(tester);
    await _find(tester, _search);
    expect(tester.widget<TextField>(_search).controller?.text, '蓝色纸船');

    final recordRange = find.byKey(const Key('companion-record-range-menu'));
    await tester.ensureVisible(recordRange);
    await _find(tester, recordRange.hitTestable());
    await tester.tap(recordRange);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('companion-record-range-today')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await _find(tester, find.text('这个时间范围没有匹配的记录'));
    final broaden = find.text('搜索全部时间');
    await tester.ensureVisible(broaden);
    await _find(tester, broaden.hitTestable());
    await tester.tap(broaden);
    await _find(tester, record);

    await tester.enterText(_search, '完全没有对应的内容');
    await _find(tester, find.text('没有找到相关记录'));
    await tester.scrollUntilVisible(
      find.text('没有找到相关照片'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    final clear = find.byKey(const Key('companion-clear-search'));
    await tester.ensureVisible(clear);
    await tester.pump();
    await tester.tap(clear);
    await _find(tester, find.text('没有进行中的任务'));
    expect(tester.widget<TextField>(_search).controller?.text, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('缺失原图时明确告知原因，找回后可再导出，系统报错不暴露路径', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var saves = 0;
    messenger.setMockMethodCallHandler(_backupChannel, (call) async {
      expect(call.method, 'saveFile');
      saves++;
      throw PlatformException(code: 'save_failed', message: directory.path);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_backupChannel, null));
    final image = File(
      path.join(repository.attachments.originalsDirectory.path, 'lake.png'),
    );
    await tester.runAsync(() async {
      await insertPhoto(
        repository,
        id: 'lake',
        capturedAt: DateTime(2026, 1, 1),
      );
      await image.delete();
    });
    await home(tester);
    await _openArchive(tester);
    Future<void> save() async {
      await tester.tap(find.text('保存一份副本'));
      await _find(tester, find.text('要带走哪些内容？'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, '导出'));
    }

    await save();
    await _find(tester, find.textContaining('有原件找不到了'));
    expect(saves, 0);
    expect(find.textContaining(directory.path), findsNothing);
    ScaffoldMessenger.of(
      tester.element(find.text('保存一份副本')),
    ).removeCurrentSnackBar();
    await tester.runAsync(() => image.writeAsBytes(tinyPng));
    await _find(tester, find.text('已登记媒体原件 ${tinyPng.length} B'));
    await tester.pump(const Duration(milliseconds: 400));
    await save();
    await _find(tester, find.textContaining('没能保存副本'));
    expect(saves, 1);
    expect(find.textContaining('save_failed'), findsNothing);
    expect(find.textContaining(directory.path), findsNothing);
    expect(find.textContaining('已导出本机资料'), findsNothing);
    expect(await tester.runAsync(image.readAsBytes), tinyPng);
  });

  testWidgets('取消系统保存不会提示已导出，也不保留临时副本', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? staged;
    messenger.setMockMethodCallHandler(_backupChannel, (call) async {
      expect(call.method, 'saveFile');
      staged = call.arguments['path'] as String;
      expect(await File(staged!).exists(), isTrue);
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_backupChannel, null));
    await home(tester);
    await _openArchive(tester);
    await tester.tap(find.text('保存一份副本'));
    await _find(tester, find.text('要带走哪些内容？'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(FilledButton, '导出'));
    await _find(tester, find.text('已取消保存，没有导出副本。'));
    expect(find.textContaining('已导出本机资料'), findsNothing);
    expect(find.textContaining(directory.path), findsNothing);
    expect(await tester.runAsync(() => File(staged!).exists()), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预检异常也会释放选中的临时副本', (tester) async {
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_backupChannel, (call) async {
      calls.add(call.method);
      if (call.method == 'pickImport') return 'temporary.zip';
      expect(call.arguments['path'], 'temporary.zip');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_backupChannel, null));
    await expectLater(
      BackupDevice.withPickedImport((file) async {
        expect(file, 'temporary.zip');
        throw const FormatException('文件不完整');
      }),
      throwsFormatException,
    );
    expect(calls, ['pickImport', 'releaseImport']);
  });

  testWidgets('归档页可返回搜索，实包预检取消后可再选、恢复和识别重复', (tester) async {
    late String exportedPath;
    String? selected;
    final bridgeCalls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_backupChannel, (call) async {
      bridgeCalls.add(call.method);
      switch (call.method) {
        case 'saveFile':
          final staged = File(call.arguments['path'] as String);
          exportedPath = path.join(directory.path, 'saved-copy.zip');
          await staged.copy(exportedPath);
          expect(call.arguments['mime'], 'application/zip');
          expect(call.arguments['name'], endsWith('.zip'));
          return true;
        case 'pickImport':
          final copy = await File(
            selected!,
          ).copy(path.join(directory.path, 'staged-copy.zip'));
          return copy.path;
        case 'releaseImport':
          final copy = File(call.arguments['path'] as String);
          expect(copy.path, path.join(directory.path, 'staged-copy.zip'));
          await copy.delete();
          return null;
        default:
          throw UnsupportedError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_backupChannel, null));

    await tester.runAsync(() async {
      await repository.save(
        RecordDraft(
          id: 'archive-note-create',
          scope: 'archive-test',
          entryId: 'archive-note',
          kind: DraftKind.create,
          targetId: null,
          baseRevision: null,
          occurredAt: DateTime(2024, 5, 18),
          title: '木桥观察',
          body: '一段隔离资料。',
        ),
      );
      await insertPhoto(
        repository,
        id: 'archive-photo',
        capturedAt: DateTime(2024, 5, 18),
      );
    });
    await home(tester);
    await _openArchive(tester);
    await _find(tester, find.text('文字记录与补充 1 条'));
    expect(find.text('已登记媒体原件 ${tinyPng.length} B'), findsOneWidget);
    await tester.tap(find.text('本机查找'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _find(tester, _search);
    expect(tester.widget<TextField>(_search).focusNode?.hasFocus, isTrue);
    await tester.enterText(_search, '木桥');
    await _find(
      tester,
      find.byKey(const ValueKey('companion-record:archive-note')),
    );

    await _openArchive(tester);
    await tester.tap(find.text('保存一份副本'));
    await _find(tester, find.text('要带走哪些内容？'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(FilledButton, '导出'));
    await _waitFor(tester, () => bridgeCalls.contains('saveFile'));
    await _find(tester, find.textContaining('已导出本机资料'));
    expect(
      await tester.runAsync(() => File(exportedPath).length()),
      greaterThan(0),
    );
    selected = exportedPath;
    await _back(tester);
    await _find(tester, _search);
    expect(tester.widget<TextField>(_search).controller?.text, '木桥');

    final other = (await tester.runAsync(() async {
      final target = await Directory(
        path.join(directory.path, 'target'),
      ).create();
      return RecordRepository.open(
        path.join(target.path, 'records.sqlite'),
        factory: databaseFactoryFfiNoIsolate,
      );
    }))!;
    try {
      // 先移除原路由树，避免复用绑定旧仓储的状态。
      await tester.pumpWidget(const SizedBox.shrink());
      await home(tester, source: other, scale: 2);
      await _openArchive(tester);
      await _find(tester, find.text('文字记录与补充 0 条'));
      final restore = find.text('从副本找回');
      await tester.scrollUntilVisible(
        restore,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pump();
      await tester.tap(restore);
      await _find(tester, find.text('并入这台手机？'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('预计新增记录及补充 1 条，相册照片 1 张'), findsOneWidget);
      expect(find.text('确认恢复'), findsOneWidget);
      expect(await tester.runAsync(other.list), isEmpty);
      expect(await tester.runAsync(other.album.count), 0);
      expect(
        await tester.runAsync(
          () => Directory(
            path.join(other.supportDirectory.path, 'media-originals'),
          ).exists(),
        ),
        isFalse,
      );
      final cancel = find.text('取消');
      await tester.tap(cancel);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('并入这台手机？'), findsNothing);
      expect(
        await tester.runAsync(() => other.database.query('backup_imports')),
        isEmpty,
      );
      await _back(tester);
      await _find(tester, _search);
      await _waitFor(tester, () => bridgeCalls.contains('releaseImport'));
      expect(bridgeCalls, ['saveFile', 'pickImport', 'releaseImport']);
      expect(await tester.runAsync(() => File(exportedPath).exists()), isTrue);
      expect(
        await tester.runAsync(
          () => File(path.join(directory.path, 'staged-copy.zip')).exists(),
        ),
        isFalse,
      );
      await _openArchive(tester);
      await tester.scrollUntilVisible(
        restore,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pump();
      await tester.tap(restore);
      await _find(tester, find.text('并入这台手机？'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('确认恢复'));
      await _find(tester, find.text('本机资料已恢复。'));
      await _waitFor(tester, () => bridgeCalls.length == 5);
      ScaffoldMessenger.of(tester.element(restore)).removeCurrentSnackBar();
      await _find(tester, find.text('文字记录与补充 1 条'));
      await tester.ensureVisible(restore);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(restore);
      await _waitFor(tester, () => bridgeCalls.length >= 6);
      await _find(tester, find.text('这份备份已经恢复过了，手机里的内容没有变化。'));
      await _waitFor(tester, () => bridgeCalls.length == 7);
      expect(bridgeCalls, [
        'saveFile',
        for (var i = 0; i < 3; i++) ...['pickImport', 'releaseImport'],
      ]);
      expect(await tester.runAsync(other.list), hasLength(1));
      expect(await tester.runAsync(other.album.count), 1);
      expect(
        await tester.runAsync(() => other.database.query('backup_imports')),
        hasLength(1),
      );
      expect(await tester.runAsync(() => File(exportedPath).exists()), isTrue);
      expect(
        await tester.runAsync(
          () => File(path.join(directory.path, 'staged-copy.zip')).exists(),
        ),
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await tester.runAsync(other.close);
    }
  });
}
