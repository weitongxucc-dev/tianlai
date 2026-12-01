import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_session.dart';
import 'package:tianlai_music/src/song.dart';

import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory sourceDirectory;
  late MusicLibrary library;
  Future<Duration> probe(File file) async => const Duration(seconds: 2);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai_playlist_test_');
    sourceDirectory = await Directory('${root.path}/sources').create();
    library = MusicLibrary(Directory('${root.path}/persistent'));
    await library.open();
  });
  tearDown(() async => root.delete(recursive: true));

  Future<LocalSong> addSong(String title, {int frequency = 440}) async {
    final result = await library.importFile(
      await writeSyntheticWave(sourceDirectory, title, frequency: frequency),
      probe: probe,
    );
    return result.song;
  }

  test('playlist create and rename trim names and reject duplicates', () async {
    final created = await library.createPlaylist('  夜路  ');
    expect(created.name, '夜路');
    expect(created.songIds, isEmpty);
    expect(created.id, startsWith('playlist-'));

    await expectLater(
      library.createPlaylist('夜路'),
      throwsA(
        isA<MusicFailure>().having(
          (error) => error.message,
          'message',
          contains('同名'),
        ),
      ),
    );
    await expectLater(
      library.createPlaylist('全部歌曲'),
      throwsA(isA<MusicFailure>()),
    );
    await expectLater(
      library.createPlaylist('   '),
      throwsA(isA<MusicFailure>()),
    );

    final renamed = await library.renamePlaylist(created.id, ' 深夜 ');
    expect(renamed.name, '深夜');
    await expectLater(
      library.renamePlaylist(created.id, '全部歌曲'),
      throwsA(isA<MusicFailure>()),
    );
    await expectLater(
      library.renamePlaylist('missing', '别的名字'),
      throwsA(isA<MusicFailure>()),
    );

    final second = await library.createPlaylist('清晨');
    await expectLater(
      library.renamePlaylist(second.id, '深夜'),
      throwsA(isA<MusicFailure>()),
    );

    final index =
        jsonDecode(
              await File(
                '${library.directory.path}/library.json',
              ).readAsString(),
            )
            as Map<String, dynamic>;
    expect(index['version'], 2);

    final reopened = MusicLibrary(Directory('${root.path}/persistent'));
    await reopened.open();
    expect(reopened.customPlaylists.map((playlist) => playlist.name), [
      '深夜',
      '清晨',
    ]);
  });

  test('playlist songs keep add order, support reorder and removal', () async {
    final first = await addSong('第一首');
    final second = await addSong('第二首', frequency: 550);
    final third = await addSong('第三首', frequency: 660);
    final playlist = await library.createPlaylist('混合');

    await library.addSongToPlaylist(playlist.id, third.reference.id);
    await library.addSongToPlaylist(playlist.id, first.reference.id);
    await library.addSongToPlaylist(playlist.id, second.reference.id);
    expect(library.playlistById(playlist.id)!.songIds, [
      third.reference.id,
      first.reference.id,
      second.reference.id,
    ]);
    await expectLater(
      library.addSongToPlaylist(playlist.id, second.reference.id),
      throwsA(isA<MusicFailure>()),
    );
    await expectLater(
      library.addSongToPlaylist(playlist.id, 'missing-song'),
      throwsA(isA<MusicFailure>()),
    );

    final reordered = await library.reorderPlaylist(playlist.id, 0, 3);
    expect(reordered.songIds, [
      first.reference.id,
      second.reference.id,
      third.reference.id,
    ]);
    await expectLater(
      library.reorderPlaylist(playlist.id, 0, 9),
      throwsA(isA<MusicFailure>()),
    );

    final removed = await library.removeSongFromPlaylist(
      playlist.id,
      second.reference.id,
    );
    expect(removed.songIds, [first.reference.id, third.reference.id]);
    expect(library.snapshot.songs, hasLength(3));
    for (final song in [first, second, third]) {
      expect(await library.fileFor(song).exists(), isTrue);
    }

    final reopened = MusicLibrary(Directory('${root.path}/persistent'));
    await reopened.open();
    expect(reopened.playlistById(playlist.id)!.songIds, [
      first.reference.id,
      third.reference.id,
    ]);
  });

  test(
    'deleting a playlist removes only relations and keeps playback queue',
    () async {
      final first = await addSong('保留一');
      final second = await addSong('保留二', frequency: 550);
      final keep = await library.createPlaylist('保留');
      final remove = await library.createPlaylist('删掉');
      for (final id in [keep.id, remove.id]) {
        await library.addSongToPlaylist(id, first.reference.id);
        await library.addSongToPlaylist(id, second.reference.id);
      }
      await library.activatePlaylist(remove.id);
      final queueBefore = library.snapshot.queue.toList();

      await library.deletePlaylist(remove.id);

      expect(library.playlistById(remove.id), isNull);
      expect(library.playlistById(keep.id)!.songIds, [
        first.reference.id,
        second.reference.id,
      ]);
      expect(library.snapshot.songs, hasLength(2));
      expect(await library.fileFor(first).exists(), isTrue);
      expect(await library.fileFor(second).exists(), isTrue);
      // 正在播放的队列不被删除歌单打断。
      expect(library.snapshot.queue, queueBefore);
      expect(library.snapshot.activePlaylistId, 'all');

      await expectLater(
        library.deletePlaylist('all'),
        throwsA(isA<MusicFailure>()),
      );
      await expectLater(
        library.deletePlaylist('missing'),
        throwsA(isA<MusicFailure>()),
      );
    },
  );

  test(
    'playlist preserves missing or invalid audio positions on reopen for relocation',
    () async {
      final missing = await addSong('已丢失');
      final invalid = await addSong('被截断', frequency: 550);
      final intact = await addSong('还在', frequency: 660);
      final playlist = await library.createPlaylist('待整理');
      await library.addSongToPlaylist(playlist.id, missing.reference.id);
      await library.addSongToPlaylist(playlist.id, invalid.reference.id);
      await library.addSongToPlaylist(playlist.id, intact.reference.id);
      await library.fileFor(missing).delete();
      await library.fileFor(invalid).writeAsBytes(const [0, 1, 2]);

      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await reopened.open();
      expect(reopened.snapshot.songs, hasLength(3));
      expect(reopened.playlistById(playlist.id)!.songIds, [
        missing.reference.id,
        invalid.reference.id,
        intact.reference.id,
      ]);
      expect(
        (await reopened.songsNeedingRelocation()).map(
          (song) => song.reference.id,
        ),
        [missing.reference.id, invalid.reference.id],
      );
      expect(reopened.playlistFailure, isNull);

      final stored =
          jsonDecode(
                await File(
                  '${reopened.directory.path}/library.json',
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final storedPlaylist = (stored['playlists'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((value) => value['id'] == playlist.id);
      expect(storedPlaylist['songIds'], [
        missing.reference.id,
        invalid.reference.id,
        intact.reference.id,
      ]);
    },
  );

  test(
    'stale playlist references and active id in a v2 index do not block opening',
    () async {
      final song = await addSong('仍在曲库');
      final indexFile = File('${library.directory.path}/library.json');
      final json =
          jsonDecode(await indexFile.readAsString()) as Map<String, dynamic>;
      json['playlists'] = [
        ...(json['playlists'] as List),
        {
          'id': 'legacy',
          'name': '旧歌单',
          'songIds': [song.reference.id, 'missing-song'],
        },
      ];
      json['activePlaylistId'] = 'gone-playlist';
      await indexFile.writeAsString(jsonEncode(json));

      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await reopened.open();
      expect(reopened.snapshot.activePlaylistId, 'all');
      expect(reopened.playlistById('legacy')!.songIds, [song.reference.id]);
      expect(reopened.snapshot.songs.single.reference.id, song.reference.id);
    },
  );

  test(
    'playlist playback uses playlist order while queue actions stay compatible',
    () async {
      final playback = FakePlayback();
      final session = MusicSession(
        MusicLibrary(Directory('${root.path}/persistent')),
        playback,
        probe: probe,
      );
      await session.open();
      try {
        await session.importFiles([
          await writeSyntheticWave(sourceDirectory, '顺序一'),
          await writeSyntheticWave(sourceDirectory, '顺序二', frequency: 550),
          await writeSyntheticWave(sourceDirectory, '顺序三', frequency: 660),
        ]);
        final playlist = await session.createPlaylist('播放顺序');
        expect(playlist, isNotNull);
        final songs = session.songs;
        await session.addSongToPlaylist(playlist!.id, songs[2].reference.id);
        await session.addSongToPlaylist(playlist.id, songs[0].reference.id);
        await session.addSongToPlaylist(playlist.id, songs[1].reference.id);

        await session.selectPlaylist(playlist.id, play: true);

        expect(playback.tracks.map((track) => track.song.reference.title), [
          '顺序三',
          '顺序一',
          '顺序二',
        ]);
        expect(playback.index, 0);
        expect(playback.playing, isTrue);
        expect(session.queueSongs.map((song) => song.reference.title), [
          '顺序三',
          '顺序一',
          '顺序二',
        ]);

        await session.selectPlaylist(playlist.id, startIndex: 1);
        expect(playback.index, 1);
        expect(session.current!.reference.title, '顺序一');

        // 队列排序只改当前播放队列，不回写歌单顺序。
        await session.reorderQueue(0, 3);
        expect(session.queueSongs.map((song) => song.reference.title), [
          '顺序一',
          '顺序二',
          '顺序三',
        ]);
        expect(session.playlistById(playlist.id)!.songIds, [
          songs[2].reference.id,
          songs[0].reference.id,
          songs[1].reference.id,
        ]);

        // 单曲选择沿用原行为。
        await session.select(2, play: true);
        expect(playback.playing, isTrue);
        expect(session.current!.reference.title, '顺序三');
      } finally {
        session.dispose();
        playback.dispose();
      }
    },
  );

  test(
    'session rejects duplicate playlist names without replacing the original',
    () async {
      final playback = FakePlayback();
      final session = MusicSession(
        MusicLibrary(Directory('${root.path}/persistent')),
        playback,
        probe: probe,
      );
      await session.open();
      try {
        final created = await session.createPlaylist('唯一');
        expect(created, isNotNull);
        final duplicate = await session.createPlaylist(' 唯一 ');
        expect(duplicate, isNull);
        expect(session.failure, contains('同名'));
        expect(session.customPlaylists, hasLength(1));
        expect(session.customPlaylists.single.name, '唯一');
      } finally {
        session.dispose();
        playback.dispose();
      }
    },
  );
}
