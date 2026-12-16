import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_screen.dart';
import 'package:tianlai_music/src/music_session.dart';
import 'package:tianlai_music/src/player_screen.dart';

import 'music_screen_test.dart' show ControlledPicker, FakePlatformFile;
import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

void main() {
  late Directory root;
  late MusicSession session;
  late FakePlayback playback;
  late ControlledPicker picker;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('music-ui69-');
    playback = FakePlayback();
    session = MusicSession(
      MusicLibrary(root),
      playback,
      probe: (_) async => const Duration(seconds: 2),
    );
    await session.open();
    await session.importFiles([
      await writeSyntheticWave(root, '合成甲'),
      await writeSyntheticWave(root, '合成乙', frequency: 660),
    ]);
    session.message = null;
    picker = ControlledPicker();
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);
  });
  tearDown(() async {
    session.dispose();
    playback.dispose();
    await root.delete(recursive: true);
  });

  Future<void> show(WidgetTester tester, {bool library = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: library
            ? Scaffold(
                body: MusicLibraryView(
                  session: session,
                  onCreateRecord: (_) {},
                  recordsBuilder: (_, _) => const SizedBox.shrink(),
                ),
              )
            : MusicPlayerScreen(
                session: session,
                onCreateRecord: (_) {},
                recordsBuilder: (_, _) => const SizedBox.shrink(),
              ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> settleIo(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (!session.busy && !tester.binding.hasScheduledFrame) break;
    }
    expect(session.busy, isFalse);
    expect(tester.takeException(), isNull);
  }

  PlatformException pickerError() => PlatformException(
    code: 'E_PICK',
    message: 'PlatformException /synthetic/private/song',
  );

  testWidgets('窄屏大字号下选择歌词失败不显示设备原文，重选后可读歌词', (tester) async {
    await show(tester);
    await tester.drag(find.byType(PageView), const Offset(-290, 0));
    await tester.pumpAndSettle();
    picker.failure = pickerError();
    await tester.tap(find.text('添加歌词'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('/synthetic'), findsNothing);
    expect(find.textContaining('没能选取歌词'), findsOneWidget);
    final lrc = File('${root.path}/lyric.lrc')
      ..writeAsStringSync('[00:00.00]合成歌词');
    picker
      ..failure = null
      ..singleResult = FakePlatformFile(name: 'lyric.lrc', filePath: lrc.path);
    await tester.tap(find.text('添加歌词'));
    await settleIo(tester);
    expect(session.failure, isNull);
    expect(find.text('合成歌词'), findsWidgets);
    expect(find.text('更换歌词').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('窄屏大字号下队列可选择末曲、清空并返回', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    expect(find.text('合成乙').hitTestable(), findsOneWidget);
    await tester.tap(find.text('合成乙'));
    await settleIo(tester);
    expect(playback.index, 1);
    await tester.tap(find.text('清空'));
    await settleIo(tester);
    expect(find.text('队列为空'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byTooltip('收起播放器').hitTestable(), findsOneWidget);
  });

  testWidgets('曲库封面选择失败后仍可再次打开，不泄露设备错误', (tester) async {
    await tester.runAsync(() async {
      final id = session.songs.first.reference.id;
      await session.updateMetadata(id, artist: '合成歌手');
      await session.library.recordPlayed(id);
      session.message = null;
    });
    await show(tester, library: true);
    Future<void> cover() async {
      final menus = find.byTooltip('歌曲操作');
      for (var i = 0; i < 12 && menus.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -120));
        await tester.pumpAndSettle();
      }
      final menu = menus.first;
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('更换封面'));
      await tester.pumpAndSettle();
    }

    picker.failure = pickerError();
    await cover();
    expect(find.textContaining('/synthetic'), findsNothing);
    expect(session.failure, contains('封面'));
    picker.failure = null;
    await cover();
    expect(session.failure, isNull);
    expect(find.text('已取消选择封面'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.drag(find.byType(ListView).first, const Offset(0, -480));
    await tester.pumpAndSettle();
    final recent = find.byWidgetPredicate(
      (w) => w is ListView && w.scrollDirection == Axis.horizontal,
    );
    final artist = find.descendant(of: recent, matching: find.text('合成歌手'));
    expect(artist, findsOneWidget);
    expect(
      tester.getRect(artist).bottom,
      lessThanOrEqualTo(tester.getRect(recent).bottom),
    );
    expect(tester.takeException(), isNull);
  });
}
