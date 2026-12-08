import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/album/album_stories.dart';
import 'package:tianlai/album/growth_book_export.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/media/attachment_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai_music/tianlai_music.dart';

// PCM silence keeps the real Android player active without sounding the speaker.
Future<File> writeSilentTrack(Directory directory) async {
  const sampleRate = 8000;
  const bytes = sampleRate * 2 * 60;
  final wav = ByteData(44 + bytes);
  void tag(int offset, String value) =>
      wav.buffer.asUint8List().setAll(offset, value.codeUnits);
  tag(0, 'RIFF');
  wav.setUint32(4, 36 + bytes, Endian.little);
  tag(8, 'WAVEfmt ');
  wav.setUint32(16, 16, Endian.little);
  wav.setUint16(20, 1, Endian.little);
  wav.setUint16(22, 1, Endian.little);
  wav.setUint32(24, sampleRate, Endian.little);
  wav.setUint32(28, sampleRate * 2, Endian.little);
  wav.setUint16(32, 2, Endian.little);
  wav.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  wav.setUint32(40, bytes, Endian.little);
  return File(
    path.join(directory.path, '导航测试.wav'),
  ).writeAsBytes(wav.buffer.asUint8List());
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('记录与相册可独立点击，音乐失败后在当前页面重试', (tester) async {
    final root = await (await getTemporaryDirectory()).createTemp(
      'navigation-',
    );
    final repo = await RecordRepository.open(
      path.join(root.path, 'records.sqlite'),
    );
    const body = '设备测试第一段\n设备测试第二段';
    await repo.save(
      RecordDraft(
        id: 'write',
        scope: 'new',
        kind: DraftKind.create,
        entryId: 'test-entry',
        targetId: null,
        baseRevision: null,
        occurredAt: DateTime.now(),
        body: body,
      ),
    );
    final photoDir = await repo.attachments.originalsDirectory.create(
      recursive: true,
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(const Color(0xff50716a), BlendMode.src);
    canvas.drawCircle(
      const Offset(60, 40),
      24,
      Paint()..color = const Color(0xfff5d1a7),
    );
    final picture = recorder.endRecording();
    final plate = await picture.toImage(240, 144);
    final bytes = (await plate.toByteData(format: ui.ImageByteFormat.png))!;
    final file = await File(path.join(photoDir.path, 'landscape.png'))
        .writeAsBytes(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
    plate.dispose();
    picture.dispose();
    final media = await repo.attachments.registerCopied(
      id: 'landscape',
      filePath: file.path,
      kind: AttachmentKind.image,
      mime: 'image/png',
      displayName: '横向测试图.png',
      width: 240,
      height: 144,
      durationMs: 0,
    );
    final bookPhoto = await repo.album.addPhoto(
      mediaId: media.id,
      capturedAt: DateTime(2024, 3, 1),
    );
    final stories = AlbumStories(repo.database);
    await stories.save(
      title: '设备测试成长册',
      pages: [(photoId: bookPhoto.id, caption: '一页测试说明')],
      chapters: {bookPhoto.id: '第一章'},
    );
    final pdf = await GrowthBookExport(
      repo,
    ).pdf((await stories.list()).single, root);
    expect(
      String.fromCharCodes(
        await pdf.openRead(0, 5).expand((chunk) => chunk).toList(),
      ),
      '%PDF-',
    );
    await LifeStore(
      repo.database,
      repo.attachments,
    ).saveBloodPressure(DateTime.now(), systolic: 198, diastolic: 116);
    var attempts = 0;
    Future<void> startPlayback() async {
      if (++attempts == 1) throw StateError('测试音频服务暂不可用');
      await initializeMusicPlayback();
    }

    Future<void> waitFor(Finder target) async {
      final timeout = DateTime.now().add(const Duration(seconds: 20));
      while (target.evaluate().isEmpty && DateTime.now().isBefore(timeout)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (target.evaluate().isEmpty) {
        final visibleText = find
            .byType(Text)
            .evaluate()
            .map((element) => element.widget)
            .whereType<Text>()
            .map((text) => text.data)
            .whereType<String>()
            .where((text) => text.trim().isNotEmpty)
            .toSet();
        debugPrint('waitFor timeout: ${visibleText.join(' | ')}');
      }
      expect(target, findsWidgets);
    }

    Future<void> settle() async {
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (tester.binding.hasScheduledFrame &&
          DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump();
    }

    final frame = GlobalKey();
    final scale = ValueNotifier<double>(1);
    final captures = await Directory(
      path.join(root.path, 'review-screens'),
    ).create();
    Future<void> capture(String name) async {
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File(path.join(captures.path, '$name.png')).writeAsBytes(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          flush: true,
        );
      } finally {
        image.dispose();
      }
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => ValueListenableBuilder<double>(
            valueListenable: scale,
            child: child,
            builder: (context, value, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(value)),
              child: child!,
            ),
          ),
          home: TianlaiHome(
            repository: repo,
            storageDirectory: root,
            initializePlayback: startPlayback,
          ),
        ),
      ),
    );
    await waitFor(find.byKey(const Key('companion-search')));
    await capture('01-companion');
    final lifeTab = find.text('生活').hitTestable().last;
    final memoryTab = find.text('记忆').hitTestable().last;
    final myTab = find.text('我的').hitTestable().last;
    for (final tab in [lifeTab, memoryTab]) {
      final target = find
          .ancestor(of: tab, matching: find.byType(InkWell))
          .first;
      expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
    }
    await tester.tap(myTab);
    await settle();
    await tester.tap(find.text('全部手札记录'));
    await settle();
    await waitFor(find.text(body));
    expect(find.text('设备测试第一段'), findsNothing);
    await capture('02-records-100');
    for (final value in [1.3, 2.0]) {
      scale.value = value;
      await settle();
      final inlineDate = find.byWidgetPredicate(
        (w) =>
            w is Text &&
            RegExp(r' · [0-9]{2}:[0-9]{2}$').hasMatch(w.data ?? ''),
      );
      expect(inlineDate, findsOneWidget);
      expect(
        tester.getBottomLeft(inlineDate).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text(body)).dy),
      );
      await capture('records-${(100 * value).round()}');
    }
    scale.value = 1;
    await settle();
    await tester.pageBack();
    await settle();
    await tester.tap(find.text('小桐相册'));
    await settle();
    expect(find.text(body), findsNothing);
    await waitFor(find.text('2024年3月1日'));
    await capture('03-album');
    await tester.pageBack();
    await settle();
    await tester.tap(find.text('生活').hitTestable().last);
    await settle();
    await waitFor(find.text('198/116'));
    await capture('04-life');
    scale.value = 2;
    await settle();
    await tester.ensureVisible(find.text('198/116'));
    await capture('life-200');
    scale.value = 1;
    await settle();
    await tester.tap(myTab);
    await settle();
    await tester.tap(find.text('小桐相册'));
    await settle();
    await waitFor(find.text('2024年3月1日'));
    await capture('album-landscape');
    await tester.tap(find.text('2024年3月1日'));
    await waitFor(find.byKey(const Key('make-quote-card')));
    await settle();
    await tester.tap(find.byKey(const Key('make-quote-card')));
    await settle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog).last,
            matching: find.byType(TextField),
          )
          .first,
      '测试图注',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
    await tester.ensureVisible(find.text('暗房胶片'));
    await tester.tap(find.text('暗房胶片'));
    await tester.ensureVisible(find.text('9:16'));
    await tester.tap(find.text('9:16'));
    await tester.ensureVisible(find.text('预览 PNG'));
    await settle();
    await tester.tap(find.text('预览 PNG'));
    await waitFor(find.text('金句卡预览'));
    await capture('album-quote-preview');
    await tester.tap(find.text('返回编辑'));
    await settle();
    await tester.tap(find.text('取消'));
    await settle();
    await tester.binding.handlePopRoute();
    await settle();
    await tester.binding.handlePopRoute();
    await settle();

    await tester.tap(find.byTooltip('音乐'));
    await waitFor(find.text('重新读取'));
    await capture('05-music-error-injected');
    await tester.tap(find.text('重新读取'));
    await waitFor(find.byType(MusicScreen));
    await waitFor(find.text('导入').hitTestable());
    await capture('06-library-empty');
    expect(attempts, 2);
    await tester.binding.handlePopRoute();
    await settle();
    await tester.tap(myTab);
    await settle();
    final session = tester
        .widget<TianlaiMusicAction>(find.byType(TianlaiMusicAction))
        .session!;
    await session.importFiles([await writeSilentTrack(root)]);
    expect(session.songs, hasLength(1));
    await session.select(0, play: true);
    final playingButton = find.byTooltip(
      '正在播放：${session.songs.single.reference.title}',
    );
    await waitFor(playingButton);
    await tester.tap(playingButton);
    await waitFor(find.byType(MusicPlayerScreen));
    await session.toggle();
    expect(session.playback.playing, isFalse);
    await tester.pump(const Duration(milliseconds: 500));
    final slider = find.byType(Slider);
    final rect = tester.getRect(slider);
    final gesture = await tester.startGesture(
      Offset(rect.left + 26, rect.center.dy),
    );
    await gesture.moveTo(Offset(rect.left + rect.width * .6, rect.center.dy));
    await gesture.up();
    final seekDeadline = DateTime.now().add(const Duration(seconds: 6));
    while (session.playback.position.inSeconds < 25 &&
        DateTime.now().isBefore(seekDeadline)) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(session.playback.position.inSeconds, inInclusiveRange(25, 45));
    await capture('07-player-after-seek');
    await tester.binding.handlePopRoute();
    await settle();
    await tester.tap(find.byTooltip('音乐'));
    await waitFor(find.text('导入').hitTestable());
    await tester.pumpWidget(const SizedBox.shrink());
    scale.dispose();
    await repo.close();
  });
}
