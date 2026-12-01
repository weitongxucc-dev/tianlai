import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_screen.dart';
import 'package:tianlai_music/src/music_session.dart';
import 'package:tianlai_music/src/playlist_screen.dart';

import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

void main() {
  late Directory root;
  late FakePlayback playback;
  late MusicSession session;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai_playlist_ui_test_');
    playback = FakePlayback();
    session = MusicSession(
      MusicLibrary(Directory('${root.path}/persistent')),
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

  Future<void> size(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget wrap(Widget child, {double textScale = 1, bool scaffold = true}) =>
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xffd93b33),
            brightness: Brightness.dark,
          ),
        ),
        builder: (context, inner) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: inner ?? const SizedBox.shrink(),
        ),
        home: scaffold ? Scaffold(body: child) : child,
      );

  Future<void> settleIo(WidgetTester tester) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
  }

  Future<void> importSamples(WidgetTester tester) async {
    await tester.runAsync(
      () async => session.importFiles([
        await writeSyntheticWave(root, '合成一'),
        await writeSyntheticWave(root, '合成二', frequency: 550),
        await writeSyntheticWave(root, '合成三', frequency: 660),
      ]),
    );
  }

  Future<MusicPlaylist> playlistWithSongs(
    WidgetTester tester,
    String name,
    List<int> songIndexes,
  ) async {
    late MusicPlaylist playlist;
    await tester.runAsync(() async {
      final created = await session.createPlaylist(name);
      playlist = created!;
      for (final index in songIndexes) {
        await session.addSongToPlaylist(
          playlist.id,
          session.songs[index].reference.id,
        );
      }
    });
    return playlist;
  }

  Widget library() => MusicLibraryView(
    session: session,
    onCreateRecord: (_) {},
    recordsBuilder: (context, song) => Text(song.title),
  );

  testWidgets(
    'my music hides the empty playlist block and creates a named one',
    (tester) async {
      await size(tester);
      await importSamples(tester);
      await tester.pumpWidget(wrap(library()));
      await tester.pump();

      expect(find.text('歌单'), findsNothing);
      expect(find.byTooltip('新建歌单'), findsOneWidget);

      await tester.tap(find.byTooltip('新建歌单'));
      await tester.pumpAndSettle();
      expect(find.text('新建歌单'), findsWidgets);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '  夜路  ',
      );
      await tester.tap(find.text('创建'));
      await settleIo(tester);

      expect(session.customPlaylists.single.name, '夜路');
      await tester.pump();
      expect(find.text('歌单'), findsOneWidget);
      expect(find.text('夜路'), findsOneWidget);

      await tester.tap(find.byTooltip('新建歌单'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '夜路',
      );
      await tester.tap(find.text('创建'));
      await tester.pump();

      expect(find.text('已有同名歌单'), findsOneWidget);
      expect(session.customPlaylists, hasLength(1));
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5)); // 清掉提示计时器
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('song menu creates a playlist or adds to an existing one', (
    tester,
  ) async {
    await size(tester);
    await importSamples(tester);
    await tester.pumpWidget(wrap(library()));
    await tester.pump();

    await tester.tap(find.byTooltip('歌曲操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入歌单'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('新建歌单'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('新建歌单'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '收藏',
    );
    await tester.tap(find.text('创建'));
    await settleIo(tester);

    final playlist = session.customPlaylists.single;
    expect(playlist.name, '收藏');
    expect(playlist.songIds, [session.songs.first.reference.id]);

    await tester.pump();
    // 歌单区把曲目推到了首屏以下；列表本来就可滚动，先滚到目标行再点。
    await tester.drag(find.byType(ListView).last,const Offset(0,-380));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('歌曲操作').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('歌曲操作').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入歌单'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final row = find.descendant(of: sheet, matching: find.text('收藏'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('1 首')),
      findsOneWidget,
    );
    await tester.tap(row);
    await settleIo(tester);
    expect(session.playlistById(playlist.id)!.songIds, hasLength(2));

    await tester.pump();
    await tester.tap(find.byTooltip('歌曲操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入歌单'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('已在歌单中'),
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5)); // 清掉提示计时器
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'playlist detail plays in order, removes, reorders, renames and deletes',
    (tester) async {
      await size(tester);
      await importSamples(tester);
      final playlist = await playlistWithSongs(tester, '顺序歌单', [2, 0, 1]);
      await tester.pumpWidget(wrap(library()));
      await tester.pump();

      await tester.tap(find.text('顺序歌单'));
      await tester.pumpAndSettle();
      await settleIo(tester);
      expect(find.byType(MusicPlaylistScreen), findsOneWidget);

      final id = playlist.id;
      final ids = [
        session.songs[2].reference.id,
        session.songs[0].reference.id,
        session.songs[1].reference.id,
      ];
      expect(
        tester.getTopLeft(find.byKey(ValueKey('$id-${ids[0]}'))).dy,
        lessThan(tester.getTopLeft(find.byKey(ValueKey('$id-${ids[1]}'))).dy),
      );
      expect(
        tester.getTopLeft(find.byKey(ValueKey('$id-${ids[1]}'))).dy,
        lessThan(tester.getTopLeft(find.byKey(ValueKey('$id-${ids[2]}'))).dy),
      );

      await tester.tap(find.widgetWithText(FilledButton, '播放'));
      await settleIo(tester);
      expect(session.busy, isFalse);
      expect(session.activePlaylistId, id);
      expect(playback.tracks.map((track) => track.song.reference.title), [
        '合成三',
        '合成一',
        '合成二',
      ]);
      expect(playback.playing, isTrue);
      expect(find.byTooltip('为这首歌记一笔'), findsOneWidget);
      await tester.tap(find.byTooltip('收起播放器'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('移出歌单').first);
      await settleIo(tester);
      expect(session.playlistById(id)!.songIds, hasLength(2));
      expect(session.songs, hasLength(3));

      final orderBeforeDrag = session.playlistById(id)!.songIds.toList();
      final handles = find.byIcon(Icons.drag_handle_rounded);
      final gesture = await tester.startGesture(tester.getCenter(handles.last));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, -80));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, -80));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pumpAndSettle();
      await settleIo(tester);
      expect(
        session.playlistById(id)!.songIds,
        orderBeforeDrag.reversed.toList(),
      );

      await tester.tap(find.byTooltip('歌单操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重命名'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '改名后的歌单',
      );
      await tester.tap(find.text('保存'));
      await settleIo(tester);
      expect(session.playlistById(id)!.name, '改名后的歌单');
      expect(find.text('改名后的歌单'), findsWidgets);

      await tester.tap(find.byTooltip('歌单操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除歌单'));
      await tester.pumpAndSettle();
      expect(find.textContaining('不删除歌曲文件'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await settleIo(tester);

      expect(session.customPlaylists, isEmpty);
      expect(session.songs, hasLength(3));
      expect(find.byType(MusicPlaylistScreen), findsNothing);
      expect(find.text('音乐'), findsWidgets);
      for (final song in session.songs) {
        expect(
          await tester.runAsync(() => session.library.fileFor(song).exists()),
          isTrue,
        );
      }
      await tester.pump(const Duration(seconds: 5)); // 清掉提示计时器
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty playlist detail is reachable at 2x text scale', (
    tester,
  ) async {
    await size(tester);
    await importSamples(tester);
    final playlist = await playlistWithSongs(tester, '空歌单', const []);
    expect(playlist.songIds, isEmpty);
    await tester.pumpWidget(wrap(library(), textScale: 2));
    await tester.pump();

    await tester.scrollUntilVisible(
      find.text('空歌单'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('空歌单'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      wrap(
        MusicPlaylistScreen(
          session: session,
          playlistId: playlist.id,
          onOpenPlayer: () {},
        ),
        textScale: 2,
        scaffold: false,
      ),
    );
    await tester.pump();
    await settleIo(tester);

    expect(find.text('歌单还是空的'), findsOneWidget);
    expect(find.byTooltip('歌单操作').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing audio file on add shows a visible failure and no row', (
    tester,
  ) async {
    await size(tester);
    await importSamples(tester);
    final playlist = await playlistWithSongs(tester, '待加入', const []);
    await tester.runAsync(
      () => session.library.fileFor(session.songs.first).delete(),
    );
    await tester.pumpWidget(wrap(library()));
    await tester.pump();

    await tester.drag(find.byType(ListView).last,const Offset(0,-360));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('歌曲操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入歌单'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('待加入')),
    );
    await settleIo(tester);

    expect(find.textContaining('歌曲文件已缺失'), findsWidgets);
    expect(session.playlistById(playlist.id)!.songIds, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
