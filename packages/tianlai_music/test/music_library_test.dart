import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';

import 'support/synthetic_audio.dart';

void main() {
  late Directory root;
  late Directory sourceDirectory;
  late MusicLibrary library;
  Future<Duration> probe(File file) async => const Duration(seconds: 2);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai_music_test_');
    sourceDirectory = await Directory('${root.path}/测试 原件').create();
    library = MusicLibrary(Directory('${root.path}/persistent'));
    await library.open();
  });
  tearDown(() async => root.delete(recursive: true));

  test('empty library has no demo tracks or default test audio', () {
    expect(library.snapshot.songs, isEmpty);
    expect(library.snapshot.queue, isEmpty);
    expect(library.snapshot.currentIndex, -1);
  });

  test(
    'imports a Chinese path as complete independent copy and survives original removal',
    () async {
      final source = await writeSyntheticWave(sourceDirectory, '自制 合成测试音');
      final original = await source.readAsBytes();
      final result = await library.importFile(source, probe: probe);
      expect(result.disposition, ImportDisposition.added);
      expect(result.song.reference.title, '自制 合成测试音');
      expect(result.song.reference.id, sha256.convert(original).toString());
      expect(await library.fileFor(result.song).readAsBytes(), original);
      await source.delete();
      await library.verify(result.song);
      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await reopened.open();
      expect(
        reopened.snapshot.songs.single.reference.id,
        result.song.reference.id,
      );
      expect(reopened.snapshot.queue, [result.song.reference.id]);
    },
  );

  test(
    'imports audio whose picker name has no extension by reading its header',
    () async {
      final source = await writeSyntheticWave(sourceDirectory, '无扩展名来源');
      final picked = File('${sourceDirectory.path}/天空之城')
        ..writeAsBytesSync(source.readAsBytesSync());
      final result = await library.importFile(picked, probe: probe);
      expect(result.disposition, ImportDisposition.added);
      expect(result.song.fileName, endsWith('.wav'));
      expect(
        await library.fileFor(result.song).readAsBytes(),
        await source.readAsBytes(),
      );
    },
  );

  test(
    'deduplicates identical bytes across names and concurrent imports, preserves different versions',
    () async {
      final first = await writeSyntheticWave(sourceDirectory, '同名');
      final renamed = await first.copy('${sourceDirectory.path}/另一个名字.wav');
      final results = await Future.wait([
        library.importFile(first, probe: probe),
        library.importFile(renamed, probe: probe),
      ]);
      expect(results.map((result) => result.disposition), [
        ImportDisposition.added,
        ImportDisposition.duplicate,
      ]);
      await writeSyntheticWave(sourceDirectory, '同名', frequency: 880);
      await library.importFile(first, probe: probe);
      expect(library.snapshot.songs.length, 2);
      expect(library.snapshot.songs.map((song) => song.reference.title), [
        '同名',
        '同名',
      ]);
      expect(
        await Directory('${library.directory.path}/audio').list().length,
        2,
      );
    },
  );

  test(
    'truncated WAV and empty file never register, never modify the original',
    () async {
      final source = await writeSyntheticWave(sourceDirectory, '被截断');
      final bytes = (await source.readAsBytes()).sublist(0, 300);
      await source.writeAsBytes(bytes);
      await expectLater(
        library.importFile(source, probe: probe),
        throwsA(
          isA<MusicFailure>().having(
            (error) => error.message,
            'message',
            contains('不完整'),
          ),
        ),
      );
      expect(await source.readAsBytes(), bytes);
      final empty = await File('${sourceDirectory.path}/空.mp3').create();
      await expectLater(
        library.importFile(empty, probe: probe),
        throwsA(isA<MusicFailure>()),
      );
      expect(library.snapshot.songs, isEmpty);
      expect(
        await Directory('${library.directory.path}/audio').list().length,
        0,
      );
    },
  );

  test(
    'decoder rejection leaves no ready item or copied partial file',
    () async {
      final source = await File(
        '${sourceDirectory.path}/假装是音乐.mp3',
      ).writeAsString('not audio');
      await expectLater(
        library.importFile(
          source,
          probe: (_) async {
            throw const MusicFailure('测试解码器拒绝');
          },
        ),
        throwsA(isA<MusicFailure>()),
      );
      expect(library.snapshot.songs, isEmpty);
      expect(
        await Directory('${library.directory.path}/audio').list().length,
        0,
      );
      expect(await source.readAsString(), 'not audio');
    },
  );

  test(
    'missing and corrupted managed files fail honestly; reimport repairs same identity and lyrics',
    () async {
      final source = await writeSyntheticWave(sourceDirectory, '可修复');
      final imported = await library.importFile(source, probe: probe);
      final lyrics = await File(
        '${sourceDirectory.path}/歌词.lrc',
      ).writeAsString('[00:01]一句歌词');
      await library.importLyrics(imported.song.reference.id, lyrics);
      await library.fileFor(imported.song).delete();
      await expectLater(
        library.verify(imported.song),
        throwsA(isA<MusicFailure>()),
      );
      final repaired = await library.importFile(source, probe: probe);
      expect(repaired.disposition, ImportDisposition.repaired);
      expect(repaired.song.reference.id, imported.song.reference.id);
      expect(repaired.song.lyrics, '[00:01]一句歌词');
      await library.fileFor(imported.song).writeAsString('corrupted');
      await expectLater(
        library.verify(imported.song),
        throwsA(isA<MusicFailure>()),
      );
      await library.importFile(source, probe: probe);
      await library.verify(imported.song);
      expect(library.snapshot.songs.length, 1);
    },
  );

  test(
    'persisted queue order, selected song, repeat and position restore without losing LRC',
    () async {
      final first = await library.importFile(
        await writeSyntheticWave(sourceDirectory, '第一首'),
        probe: probe,
      );
      final second = await library.importFile(
        await writeSyntheticWave(sourceDirectory, '第二首', frequency: 660),
        probe: probe,
      );
      final lyrics = await File(
        '${sourceDirectory.path}/第一首.lrc',
      ).writeAsString('[00:01]原文\n[00:01]译文');
      await library.importLyrics(first.song.reference.id, lyrics);
      await library.saveTransport(
        queue: [second.song.reference.id, first.song.reference.id],
        currentIndex: 1,
        position: const Duration(milliseconds: 1234),
        repeat: true,
      );
      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await reopened.open();
      expect(reopened.snapshot.queue, [
        second.song.reference.id,
        first.song.reference.id,
      ]);
      expect(reopened.snapshot.currentIndex, 1);
      expect(reopened.snapshot.position.inMilliseconds, 1234);
      expect(reopened.snapshot.repeat, isTrue);
      expect(reopened.snapshot.songs.first.lyrics, contains('译文'));
    },
  );

  test('bad LRC does not overwrite existing synchronized lyrics', () async {
    final song = (await library.importFile(
      await writeSyntheticWave(sourceDirectory, '歌曲'),
      probe: probe,
    )).song;
    final lyrics = await File(
      '${sourceDirectory.path}/歌词.lrc',
    ).writeAsString('[00:01]保留');
    await library.importLyrics(song.reference.id, lyrics);
    await lyrics.writeAsString('普通文字，没有时间');
    await expectLater(
      library.importLyrics(song.reference.id, lyrics),
      throwsA(isA<MusicFailure>()),
    );
    expect(library.snapshot.songs.single.lyrics, '[00:01]保留');
  });

  test(
    'broken index and path traversal are rejected without overwriting evidence',
    () async {
      final index = File('${library.directory.path}/library.json');
      await index.writeAsString('{broken');
      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await expectLater(reopened.open(), throwsA(isA<MusicFailure>()));
      expect(await index.readAsString(), '{broken');
      final valid = (await library.importFile(
        await writeSyntheticWave(sourceDirectory, '歌曲'),
        probe: probe,
      )).song;
      final json = library.snapshot.toJson();
      json['songs'] = [
        {...valid.toJson(), 'fileName': '../private.wav'},
      ];
      final invalid = jsonEncode(json);
      await index.writeAsString(invalid);
      await expectLater(
        MusicLibrary(Directory('${root.path}/persistent')).open(),
        throwsA(isA<MusicFailure>()),
      );
      expect(await index.readAsString(), invalid);
    },
  );

  test(
    'failed atomic index save does not mutate in-memory library or erase source',
    () async {
      final source = await writeSyntheticWave(sourceDirectory, '落盘失败');
      await Directory(
        '${library.directory.path}/library.json.pending',
      ).create();
      await expectLater(
        library.importFile(source, probe: probe),
        throwsA(isA<MusicFailure>()),
      );
      expect(library.snapshot.songs, isEmpty);
      expect(await source.exists(), isTrue);
    },
  );

  test(
    'import rejects unsupported, empty and oversized files with readable reasons',
    () async {
      final unsupported = File('${sourceDirectory.path}/歌曲.wma')
        ..writeAsBytesSync(List<int>.filled(64, 0));
      await expectLater(
        library.importFile(unsupported, probe: probe),
        throwsA(
          isA<MusicFailure>().having(
            (error) => error.message,
            'message',
            contains('格式暂不支持'),
          ),
        ),
      );

      final empty = File('${sourceDirectory.path}/空.wav')
        ..writeAsBytesSync(const []);
      await expectLater(
        library.importFile(empty, probe: probe),
        throwsA(
          isA<MusicFailure>().having(
            (error) => error.message,
            'message',
            contains('文件为空'),
          ),
        ),
      );

      final big = await writeSyntheticWave(
        sourceDirectory,
        '很长的合成音',
        milliseconds: 200000,
      );
      await expectLater(
        library.importFile(big, probe: probe, maxBytes: 1024 * 1024),
        throwsA(
          isA<MusicFailure>().having(
            (error) => error.message,
            'message',
            contains('超过 1 MB'),
          ),
        ),
      );
      expect(library.snapshot.songs, isEmpty);
    },
  );

  test(
    'editing metadata persists in the index and leaves the audio copy intact',
    () async {
      final source = await writeSyntheticWave(sourceDirectory, '标签前的名字');
      final imported = await library.importFile(source, probe: probe);
      final updated = await library.updateMetadata(
        imported.song.reference.id,
        title: '  新歌名  ',
        artist: '新歌手',
        album: '新专辑',
      );

      expect(updated.reference.title, '新歌名');
      expect(updated.reference.artist, '新歌手');
      expect(updated.album, '新专辑');
      expect(updated.reference.id, imported.song.reference.id);
      expect(
        await library.fileFor(updated).readAsBytes(),
        await source.readAsBytes(),
      );

      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await reopened.open();
      expect(reopened.snapshot.songs.single.reference.title, '新歌名');
      expect(reopened.snapshot.songs.single.album, '新专辑');

      // 空歌名回退到原值，不写入空标题。
      final kept = await reopened.updateMetadata(
        imported.song.reference.id,
        title: '   ',
      );
      expect(kept.reference.title, '新歌名');
    },
  );

  test(
    'removing a song deletes only the managed copy and cleans queue, playlist and recent',
    () async {
      final first = await library.importFile(
        await writeSyntheticWave(sourceDirectory, '要删的歌'),
        probe: probe,
      );
      final second = await library.importFile(
        await writeSyntheticWave(sourceDirectory, '留下的歌', frequency: 880),
        probe: probe,
      );
      await library.recordPlayed(first.song.reference.id);
      await library.recordPlayed(second.song.reference.id);
      await library.savePlaylist(
        MusicPlaylist(
          id: 'mix-1',
          name: '混合',
          songIds: [first.song.reference.id, second.song.reference.id],
        ),
      );

      final managed = await library.fileFor(first.song).readAsBytes();
      final sourceFile = File('${sourceDirectory.path}/要删的歌.wav');
      final warning = await library.removeSong(first.song.reference.id);

      expect(warning, isNull);
      expect(library.snapshot.songs.map((song) => song.reference.title), [
        '留下的歌',
      ]);
      expect(library.snapshot.queue, [second.song.reference.id]);
      expect(
        library.snapshot.playlists
            .firstWhere((playlist) => playlist.id == 'mix-1')
            .songIds,
        [second.song.reference.id],
      );
      expect(library.recent.map((entry) => entry.songId), [
        second.song.reference.id,
      ]);
      expect(await library.fileFor(first.song).exists(), isFalse);
      expect(await sourceFile.exists(), isTrue);
      expect(await sourceFile.readAsBytes(), managed);
    },
  );

  test('recent plays keep order, deduplicate and survive reopening', () async {
    final first = await library.importFile(
      await writeSyntheticWave(sourceDirectory, '第一首'),
      probe: probe,
    );
    final second = await library.importFile(
      await writeSyntheticWave(sourceDirectory, '第二首', frequency: 880),
      probe: probe,
    );
    await library.recordPlayed(first.song.reference.id);
    await library.recordPlayed(second.song.reference.id);
    await library.recordPlayed(first.song.reference.id);

    expect(library.recent.map((entry) => entry.songId), [
      first.song.reference.id,
      second.song.reference.id,
    ]);
    expect(library.recentSongs.map((song) => song.reference.title), [
      '第一首',
      '第二首',
    ]);

    final reopened = MusicLibrary(Directory('${root.path}/persistent'));
    await reopened.open();
    expect(reopened.recent.map((entry) => entry.songId), [
      first.song.reference.id,
      second.song.reference.id,
    ]);
    expect(reopened.recentFailure, isNull);
  });

  test('recent plays ignore unknown songs and cap the list', () async {
    await library.recordPlayed('missing-song');
    expect(library.recent, isEmpty);

    final played = <String>[];
    for (var index = 0; index < MusicLibrary.recentLimit + 3; index++) {
      final result = await library.importFile(
        await writeSyntheticWave(
          sourceDirectory,
          '曲目 $index',
          frequency: 200 + index,
        ),
        probe: probe,
      );
      played.add(result.song.reference.id);
      await library.recordPlayed(result.song.reference.id);
    }

    expect(library.recent.length, MusicLibrary.recentLimit);
    expect(library.recent.first.songId, played.last);
    expect(
      library.recent.map((entry) => entry.songId),
      played.reversed.take(MusicLibrary.recentLimit),
    );
  });

  test(
    'corrupt recent file is quarantined instead of silently dropped',
    () async {
      final recentFile = File('${library.directory.path}/recent.json');
      await recentFile.writeAsString('{broken');

      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await reopened.open();

      expect(reopened.recent, isEmpty);
      expect(reopened.recentFailure, contains('最近播放'));
      final quarantined = library.directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.contains('recent.json.corrupt-'))
          .toList();
      expect(quarantined, hasLength(1));
      expect(await quarantined.single.readAsString(), '{broken');
    },
  );
}
