import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_session.dart';

import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FakePlayback playback;
  late MusicSession session;
  late AudioProbe probe;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai_session_test_');
    playback = FakePlayback();
    probe = (_) async => const Duration(seconds: 2);
    session = MusicSession(
      MusicLibrary(Directory('${root.path}/persistent')),
      playback,
      probe: (file) => probe(file),
    );
    await session.open();
  });
  tearDown(() async {
    session.dispose();
    playback.dispose();
    await session.library.pendingWrites;
    await root.delete(recursive: true);
  });

  test(
    'restart restores selected queue and seek position but stays silent',
    () async {
      await session.importFiles([
        await writeSyntheticWave(root, '合成一'),
        await writeSyntheticWave(root, '合成二', frequency: 660),
      ]);
      await session.select(1, play: true);
      await session.seek(const Duration(milliseconds: 1500));
      await session.setRepeat();
      expect(playback.playing, isTrue);
      final nextPlayback = FakePlayback();
      final restarted = MusicSession(
        MusicLibrary(Directory('${root.path}/persistent')),
        nextPlayback,
      );
      await restarted.open();
      expect(nextPlayback.playing, isFalse);
      expect(nextPlayback.index, 1);
      expect(nextPlayback.position.inMilliseconds, 1500);
      expect(nextPlayback.repeat, isTrue);
      expect(restarted.current!.reference.id, session.current!.reference.id);
      restarted.dispose();
      nextPlayback.dispose();
    },
  );

  test(
    'lyrics offset is saved per song and restored with the current song',
    () async {
      await session.importFiles([
        await writeSyntheticWave(root, '偏移一'),
        await writeSyntheticWave(root, '偏移二', frequency: 660),
      ]);
      await session.setLyricsOffset(
        session.current!.reference.id,
        const Duration(milliseconds: 1500),
      );
      expect(session.current!.lyricsOffset, const Duration(milliseconds: 1500));
      expect(session.songs.last.lyricsOffset, Duration.zero);

      final nextPlayback = FakePlayback();
      final restarted = MusicSession(
        MusicLibrary(Directory('${root.path}/persistent')),
        nextPlayback,
      );
      await restarted.open();
      expect(
        restarted.current!.lyricsOffset,
        const Duration(milliseconds: 1500),
      );
      expect(restarted.songs.last.lyricsOffset, Duration.zero);
      restarted.dispose();
      nextPlayback.dispose();
    },
  );

  test(
    'batch import reports individual rejection without stopping current playback',
    () async {
      final first = await writeSyntheticWave(root, '原有合成音');
      await session.importFiles([first]);
      await session.toggle();
      await session.seek(const Duration(seconds: 1));
      final missing = File('${root.path}/不存在.wav');
      await session.importFiles([
        missing,
        first,
        await writeSyntheticWave(root, '新合成音', frequency: 880),
      ]);
      expect(playback.playing, isTrue);
      expect(playback.position, const Duration(seconds: 1));
      expect(session.current!.reference.title, '原有合成音');
      expect(session.message, contains('1 首 · 重复 1 首'));
      expect(
        session.lastImport
            .where((outcome) => !outcome.ok)
            .map((outcome) => '${outcome.fileName} ${outcome.failure}')
            .join(' '),
        contains('不存在.wav'),
      );
      expect(session.failure, isNull);
      expect(session.songs.length, 2);
    },
  );

  test('pause stays usable while another import is decoding', () async {
    await session.importFiles([await writeSyntheticWave(root, '正在播放')]);
    await session.toggle();
    final gate = Completer<Duration>();
    probe = (_) => gate.future;
    final pending = session.importFiles([
      await writeSyntheticWave(root, '另一次导入', frequency: 880),
    ]);
    while (!session.importing) {
      await Future<void>.delayed(Duration.zero);
    }
    await session.toggle();
    expect(playback.playing, isFalse);
    gate.complete(const Duration(seconds: 2));
    await pending;
  });

  test(
    'native append failure preserves saved songs and explicit selection reloads queue',
    () async {
      playback.rejectAppend = true;
      await session.importFiles([
        await writeSyntheticWave(root, '已保存待加载'),
        await writeSyntheticWave(root, '第二首待加载', frequency: 880),
      ]);
      expect(session.songs.length, 2);
      expect(
        session.lastImport
            .where((outcome) => !outcome.ok)
            .map((outcome) => outcome.failure)
            .join(' '),
        contains('已保存在本机'),
      );
      expect(session.library.snapshot.queue.length, 2);
      await session.select(0, play: true);
      expect(playback.tracks.length, 2);
      expect(playback.playing, isTrue);
      expect(session.current!.reference.title, '已保存待加载');
    },
  );

  test('追加失败后重排队列，重启仍恢复新顺序、当前歌曲和进度', () async {
    await session.importFiles([await writeSyntheticWave(root, '当前曲目')]);
    final currentId = session.current!.reference.id;
    playback.rejectAppend = true;
    await session.importFiles([
      await writeSyntheticWave(root, '新增曲目', frequency: 660),
    ]);
    expect(playback.tracks, hasLength(1));
    final addedId = session.queueSongs.last.reference.id;
    expect(addedId, isNot(currentId));

    await session.reorderQueue(1, 0);
    expect(playback.tracks.map((track) => track.song.reference.id), [
      addedId,
      currentId,
    ]);
    const position = Duration(milliseconds: 1250);
    await session.seek(position);

    final nextPlayback = FakePlayback();
    final restarted = MusicSession(
      MusicLibrary(Directory('${root.path}/persistent')),
      nextPlayback,
    );
    addTearDown(nextPlayback.dispose);
    addTearDown(restarted.dispose);
    await restarted.open();
    expect(restarted.queueSongs.map((song) => song.reference.id), [
      addedId,
      currentId,
    ]);
    expect(restarted.current!.reference.id, currentId);
    expect(nextPlayback.position, position);
    expect(nextPlayback.playing, isFalse);
  });

  test('missing managed file is surfaced and never reports playing', () async {
    await session.importFiles([await writeSyntheticWave(root, '随后缺失')]);
    await session.library.fileFor(session.current!).delete();
    await session.toggle();
    expect(playback.playing, isFalse);
    expect(playback.error, contains('缺失'));
    expect(session.songs.length, 1);
  });

  test(
    'queue supports reorder, remove and clear while preserving playback intent',
    () async {
      await session.importFiles([
        await writeSyntheticWave(root, '队列一'),
        await writeSyntheticWave(root, '队列二', frequency: 660),
        await writeSyntheticWave(root, '队列三', frequency: 880),
      ]);
      await session.select(1, play: true);
      final currentId = session.current!.reference.id;
      await session.reorderQueue(0, 3);
      expect(session.queueSongs.map((song) => song.reference.title), [
        '队列二',
        '队列三',
        '队列一',
      ]);
      expect(session.current!.reference.id, currentId);
      expect(playback.playing, isTrue);
      await session.removeFromQueue(0);
      expect(session.queueSongs.map((song) => song.reference.title), [
        '队列三',
        '队列一',
      ]);
      expect(playback.playing, isTrue);
      await session.clearQueue();
      expect(session.queueSongs, isEmpty);
      expect(playback.index, -1);
    },
  );

  test(
    'import into the library leaves a custom playback queue intact',
    () async {
      await session.importFiles([await writeSyntheticWave(root, '歌单歌曲')]);
      final song = session.songs.single;
      final playlist = (await session.createPlaylist('私人歌单'))!;
      await session.addSongToPlaylist(playlist.id, song.reference.id);
      await session.selectPlaylist(playlist.id, play: true);
      await session.seek(const Duration(seconds: 1));

      await session.importFiles([
        await writeSyntheticWave(root, '只进入曲库', frequency: 880),
      ]);
      expect(session.songs, hasLength(2));
      expect(session.activePlaylistId, playlist.id);
      expect(session.queueSongs, [song]);
      expect(playback.tracks.single.song, song);
      expect(playback.playing, isTrue);
      expect(playback.position, const Duration(seconds: 1));
    },
  );

  test('import reports per-file outcomes and determinate progress', () async {
    final existing = await writeSyntheticWave(root, '进度歌');
    final missing = File('${root.path}/不存在.wav');
    await session.importFiles([existing, existing, missing]);

    expect(session.importTotal, 3);
    expect(session.importDone, 3);
    expect(session.lastImport.map((outcome) => outcome.ok), [
      true,
      true,
      false,
    ]);
    expect(session.lastImport[1].duplicate, isTrue);
    expect(session.lastImport.last.fileName, '不存在.wav');
    expect(session.lastImport.last.failure, contains('不存在'));
    expect(session.songs, hasLength(1));
    expect(session.message, contains('失败 1 首'));

    session.clearImportReport();
    expect(session.lastImport, isEmpty);
  });

  test(
    'removing the current song stops playback and keeps the source file',
    () async {
      final first = await writeSyntheticWave(root, '删除当前');
      final second = await writeSyntheticWave(root, '保留下一首', frequency: 880);
      await session.importFiles([first, second]);
      final target = session.songs.first;
      await session.select(0, play: true);
      expect(playback.playing, isTrue);

      final warning = await session.removeSong(target);

      expect(warning, isNull);
      expect(playback.playing, isFalse);
      expect(session.songs.map((song) => song.reference.title), ['保留下一首']);
      expect(session.message, contains('已从曲库移除'));
      expect(await first.exists(), isTrue);
    },
  );

  test(
    'session checkpoints measured playback, without counting a seek',
    () async {
      await session.importFiles([await writeSyntheticWave(root, '可统计的播放')]);
      await session.toggle();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      playback.position = const Duration(milliseconds: 20);
      playback.notifyListeners();
      final now = DateTime.now();
      final measured = session.library.listenedThisWeek(now);
      expect(measured, isNotNull);
      expect(measured, lessThanOrEqualTo(const Duration(milliseconds: 20)));
      await session.seek(const Duration(milliseconds: 1200));
      await session.toggle();
      await session.library.pendingWrites;
      expect(session.library.listenedThisWeek(now), measured);

      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await reopened.open();
      expect(reopened.listenedThisWeek(now), measured);
    },
  );

  test('recent plays record only when playback actually starts', () async {
    await session.importFiles([
      await writeSyntheticWave(root, '最近一'),
      await writeSyntheticWave(root, '最近二', frequency: 660),
    ]);

    // 只选中不播放，不算听过。
    await session.select(1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(session.recentSongs, isEmpty);

    await session.toggle();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(session.recentSongs.map((song) => song.reference.title), ['最近二']);

    await session.select(0, play: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(session.recentSongs.map((song) => song.reference.title), [
      '最近一',
      '最近二',
    ]);

    // 重听旧歌只调整顺序，不重复插入。
    await session.select(1, play: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(session.recentSongs.map((song) => song.reference.title), [
      '最近二',
      '最近一',
    ]);
  });
}
