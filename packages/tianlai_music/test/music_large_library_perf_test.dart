import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_screen.dart';
import 'package:tianlai_music/src/music_session.dart';
import 'package:tianlai_music/src/song.dart';

import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

/// 大库性能基线（widget 测试环境，不是真机帧率）。
///
/// 重跑命令：
/// ```
/// flutter test test/music_large_library_perf_test.dart --reporter expanded
/// ```
///
/// 只记录耗时，不做阈值断言：数值依赖机器与 Flutter 版本，用途是同一台机器
/// 上前后对比。首页数据由 `library.json` 直接写入 500 条索引（不复制 500 个
/// 音频），导入测量用 20 个约 1 MB 的合成 WAV（8000 Hz/16 bit，65 秒）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FakePlayback playback;
  late MusicSession session;

  String songId(int index) => index.toRadixString(16).padLeft(64, '0');

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai_perf_test_');
    final directory = Directory('${root.path}/persistent');
    final seed = MusicLibrary(directory);
    await seed.open();
    final songs = [
      for (var index = 0; index < 500; index++)
        LocalSong(
          reference: SongReference(
            id: songId(index),
            title: '模拟歌曲 $index',
            artist: '模拟艺人 ${index % 20}',
          ),
          fileName: '${songId(index)}.wav',
          bytes: 1000000,
          duration: Duration(seconds: 180 + index % 60),
        ),
    ];
    await File('${seed.directory.path}/library.json').writeAsString(
      jsonEncode(
        LibrarySnapshot(
          songs: songs,
          queue: songs.map((song) => song.reference.id).toList(),
          currentIndex: 0,
        ).toJson(),
      ),
    );
    final library = MusicLibrary(directory);
    await library.open();
    playback = FakePlayback();
    session = MusicSession(
      library,
      playback,
      probe: (_) async => const Duration(seconds: 2),
    );
    await session.open();
  });

  tearDown(() async {
    session.dispose();
    playback.dispose();
    for (var attempt = 0; ; attempt++) {
      try {
        if (await root.exists()) await root.delete(recursive: true);
        return;
      } on FileSystemException {
        if (attempt >= 4) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  testWidgets('500 首首页首帧与滚动耗时', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    expect(session.songs, hasLength(500));

    final firstFrame = Stopwatch()..start();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: MusicLibraryView(
            session: session,
            onCreateRecord: (_) {},
            recordsBuilder: (context, song) => Text(song.title),
          ),
        ),
      ),
    );
    await tester.pump();
    firstFrame.stop();

    // 曲目行必须惰性构建，避免 500 首曲目在首页首帧全部进入渲染树。
    expect(find.text('模拟歌曲 499'), findsNothing);

    final scroll = Stopwatch()..start();
    for (var step = 0; step < 10; step++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pump();
    }
    scroll.stop();

    debugPrint(
      'PERF library500 songs=${session.songs.length} '
      'firstFrameMs=${firstFrame.elapsedMilliseconds} '
      'scroll10Ms=${scroll.elapsedMilliseconds}',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入 20 个约 1 MB 文件耗时', (tester) async {
    final source = Directory('${root.path}/sources')
      ..createSync(recursive: true);
    final files = <File>[];
    for (var index = 0; index < 20; index++) {
      final file = await tester.runAsync(
        () => writeSyntheticWave(
          source,
          '中文件 $index',
          milliseconds: 65000,
          frequency: 200 + index,
        ),
      );
      files.add(file!);
    }
    final bytesEach = files.first.lengthSync();

    final watch = Stopwatch()..start();
    await tester.runAsync(() => session.importFiles(files));
    watch.stop();

    debugPrint(
      'PERF import20 totalMs=${watch.elapsedMilliseconds} '
      'perFileMs=${(watch.elapsedMilliseconds / 20).round()} '
      'bytesEach=$bytesEach',
    );
    expect(session.lastImport.where((outcome) => outcome.ok), hasLength(20));
    expect(session.songs, hasLength(520));
  });
}
