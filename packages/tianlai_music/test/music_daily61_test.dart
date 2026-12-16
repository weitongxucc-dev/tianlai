import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/lyrics.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_session.dart';

import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory sources;
  late MusicSession session;
  late FakePlayback playback;

  Future<void> open() async {
    playback = FakePlayback();
    session = MusicSession(
      MusicLibrary(Directory('${root.path}/local')),
      playback,
      probe: (_) async => const Duration(seconds: 2),
    );
    await session.open();
  }

  Future<void> close() async {
    session.dispose();
    playback.dispose();
    await session.library.pendingWrites;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('music-daily61-');
    sources = await Directory('${root.path}/source').create();
    await open();
    await session.importFiles([
      await writeSyntheticWave(sources, '合成甲'),
      await writeSyntheticWave(sources, '合成乙', frequency: 610),
      await writeSyntheticWave(sources, '合成丙', frequency: 820),
    ]);
    expect(session.songs, hasLength(3));
  });

  tearDown(() async {
    await close();
    await root.delete(recursive: true);
  });

  test('移除其他歌曲后保留正在播放的曲目和进度，断开来源重开仍有完整音轨、收藏和歌词', () async {
    final target = session.songs[1];
    final id = target.reference.id;
    final original = await File('${sources.path}/合成乙.wav').readAsBytes();
    final lrc = await File(
      '${sources.path}/合成乙.lrc',
    ).writeAsString('[00:00.00]第一拍\n[00:01.00]第二拍');
    await session.addLyrics(id, lrc);
    await session.setLyricsOffset(id, const Duration(milliseconds: 200));
    await session.setFavorite(id, true);
    await session.setRepeat();
    await session.select(1, play: true);
    // 模拟在两次进度落盘之间自然播放到这里。
    const at = Duration(milliseconds: 1300);
    playback.position = at;
    playback.notifyListeners();
    await session.removeSong(session.songs.first);
    expect(session.failure, isNull);
    expect(session.current!.reference.id, id);
    expect(playback.playing, isTrue);
    expect(playback.position, at);
    expect(playback.index, 0);
    expect(await File('${sources.path}/合成甲.wav').exists(), isTrue);
    await close();
    await sources.rename('${root.path}/unmounted');
    await open();
    expect(playback.playing, isFalse);
    expect(playback.position, at);
    expect(playback.repeat, isTrue);
    expect(session.queueSongs.map((s) => s.reference.title), ['合成乙', '合成丙']);
    final restored = session.current!;
    expect(restored.reference.id, id);
    expect(session.library.isFavorite(id), isTrue);
    expect(restored.lyricsOffset, const Duration(milliseconds: 200));
    final lyrics = Lyrics.parse(restored.lyrics!);
    expect(lyrics.activeIndexAt(at, restored.lyricsOffset), 1);
    expect(await session.library.fileFor(restored).readAsBytes(), original);
    await session.toggle();
    expect(playback.error, isNull);
    expect(playback.playing, isTrue);
  });

  test('从歌单重复点播同一首非首曲，离线重开不会跳回第一首', () async {
    final playlist = (await session.createPlaylist('合成曲单'))!;
    final order = session.songs.reversed.map((s) => s.reference.id).toList();
    for (final id in order) {
      await session.addSongToPlaylist(playlist.id, id);
    }
    for (var i = 0; i < 2; i++) {
      await session.selectPlaylist(playlist.id, startIndex: 2, play: true);
      expect(session.current!.reference.id, order.last);
      expect(playback.playing, isTrue);
    }
    await close();
    await sources.rename('${root.path}/unmounted');
    await open();
    expect(session.activePlaylistId, playlist.id);
    expect(session.queueSongs.map((s) => s.reference.id), order);
    expect(playback.index, 2);
    expect(session.current!.reference.id, order.last);
    expect(playback.playing, isFalse);
  });
}
