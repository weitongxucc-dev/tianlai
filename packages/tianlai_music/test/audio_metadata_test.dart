import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/audio_format.dart';
import 'package:tianlai_music/src/audio_metadata.dart';
import 'package:tianlai_music/src/music_library.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai_music_metadata_');
  });

  tearDown(() => root.delete(recursive: true));

  test('reads ID3 title artist album track disc and front cover', () async {
    final file = File('${root.path}/标签.mp3');
    await file.writeAsBytes(_id3File());
    final metadata = await readAudioMetadata(file, '.mp3');
    expect(metadata.title, '合成曲目');
    expect(metadata.artist, '合成艺人');
    expect(metadata.album, '合成专辑');
    expect(metadata.trackNumber, 2);
    expect(metadata.discNumber, 1);
    expect(metadata.cover?.extension, 'jpg');
    expect(metadata.cover?.bytes, [0xff, 0xd8, 0xff, 0xd9]);
    await validateAudioFile(file, '.mp3');
  });

  test(
    'imports metadata and cover without replacing content identity',
    () async {
      final source = File('${root.path}/标签.mp3');
      final bytes = _id3File();
      await source.writeAsBytes(bytes);
      final library = MusicLibrary(Directory('${root.path}/persistent'));
      await library.open();
      final result = await library.importFile(
        source,
        probe: (_) async => const Duration(seconds: 3),
      );
      expect(result.song.reference.title, '合成曲目');
      expect(result.song.reference.artist, '合成艺人');
      expect(result.song.album, '合成专辑');
      expect(result.song.trackNumber, 2);
      expect(result.song.coverFileName, endsWith('.jpg'));
      expect(await library.fileFor(result.song).readAsBytes(), bytes);
      expect(await library.coverFileFor(result.song).readAsBytes(), [
        0xff,
        0xd8,
        0xff,
        0xd9,
      ]);
      final reopened = MusicLibrary(Directory('${root.path}/persistent'));
      await reopened.open();
      expect(reopened.snapshot.songs.single.album, '合成专辑');
      expect(
        reopened.snapshot.songs.single.coverFileName,
        result.song.coverFileName,
      );
    },
  );

  test(
    'UTF-16 text keeps zero-low-byte characters instead of truncating',
    () async {
      // 「开」U+5F00、「一」U+4E00 的 UTF-16LE 低字节是 0x00；逐字节找 NUL 会截断。
      for (final variant in <({String name, bool bigEndian, bool bom})>[
        (name: 'le-bom', bigEndian: false, bom: true),
        (name: 'le-no-bom', bigEndian: false, bom: false),
        (name: 'be-bom', bigEndian: true, bom: true),
        (name: 'be-no-bom', bigEndian: true, bom: false),
      ]) {
        final file = File('${root.path}/utf16-${variant.name}.mp3');
        await file.writeAsBytes(
          _id3FileWith([
            _id3Frame('TIT2', [
              variant.bigEndian ? 2 : 1,
              ..._utf16(
                '你离开了南京',
                bigEndian: variant.bigEndian,
                bom: variant.bom,
              ),
            ]),
            _id3Frame('TPE1', [
              variant.bigEndian ? 2 : 1,
              ..._utf16('第一首', bigEndian: variant.bigEndian, bom: variant.bom),
            ]),
          ]),
        );
        final metadata = await readAudioMetadata(file, '.mp3');
        expect(metadata.title, '你离开了南京', reason: variant.name);
        expect(metadata.artist, '第一首', reason: variant.name);
      }
    },
  );

  test(
    'ASCII latin1 labels are kept, high-byte latin1 is unrecognized',
    () async {
      final asciiFile = File('${root.path}/ascii.mp3');
      await asciiFile.writeAsBytes(
        _id3FileWith([
          _id3Frame('TIT2', [0, ...ascii.encode('Hello Mix')]),
          _id3Frame('TPE1', [0, ...ascii.encode('DJ One')]),
        ]),
      );
      final asciiMetadata = await readAudioMetadata(asciiFile, '.mp3');
      expect(asciiMetadata.title, 'Hello Mix');
      expect(asciiMetadata.artist, 'DJ One');

      // GBK「光辉岁月」= B9 E2 BB D4 CB EA D4 C2，写在 encoding 0 里。
      final gbkFile = File('${root.path}/gbk.mp3');
      await gbkFile.writeAsBytes(
        _id3FileWith([
          _id3Frame('TIT2', [
            0,
            0xb9,
            0xe2,
            0xbb,
            0xd4,
            0xcb,
            0xea,
            0xd4,
            0xc2,
          ]),
        ]),
      );
      final gbkMetadata = await readAudioMetadata(gbkFile, '.mp3');
      expect(gbkMetadata.title, isNull);
      expect(gbkMetadata.artist, isNull);
    },
  );

  test(
    'missing TIT2 and empty text yield null instead of empty strings',
    () async {
      final noTitle = File('${root.path}/no-title.mp3');
      await noTitle.writeAsBytes(
        _id3FileWith([
          _id3Frame('TPE1', [3, ...utf8.encode('只有歌手')]),
        ]),
      );
      final noTitleMetadata = await readAudioMetadata(noTitle, '.mp3');
      expect(noTitleMetadata.title, isNull);
      expect(noTitleMetadata.artist, '只有歌手');

      final emptyTitle = File('${root.path}/empty-title.mp3');
      await emptyTitle.writeAsBytes(
        _id3FileWith([
          _id3Frame('TIT2', [3]),
          _id3Frame('TALB', [1, 0xff, 0xfe]),
        ]),
      );
      final emptyMetadata = await readAudioMetadata(emptyTitle, '.mp3');
      expect(emptyMetadata.title, isNull);
      expect(emptyMetadata.album, isNull);
    },
  );

  test(
    'undecodable tags fall back to the file name and keep artist empty',
    () async {
      final source = File('${root.path}/光辉岁月.mp3');
      await source.writeAsBytes(
        _id3FileWith([
          // GBK 标题 + 没有 TPE1：两项都应回退，而不是显示乱码或编造艺人。
          _id3Frame('TIT2', [
            0,
            0xb9,
            0xe2,
            0xbb,
            0xd4,
            0xcb,
            0xea,
            0xd4,
            0xc2,
          ]),
        ]),
      );
      final library = MusicLibrary(Directory('${root.path}/persistent'));
      await library.open();
      final result = await library.importFile(
        source,
        probe: (_) async => const Duration(seconds: 5),
      );
      expect(result.song.reference.title, '光辉岁月');
      expect(result.song.reference.artist, isEmpty);
    },
  );

  test('UTF-16 BOM in a text frame is stripped even when empty', () async {
    final file = File('${root.path}/bom-only.mp3');
    await file.writeAsBytes(
      _id3FileWith([
        _id3Frame('TIT2', [1, 0xff, 0xfe]),
      ]),
    );
    final metadata = await readAudioMetadata(file, '.mp3');
    expect(metadata.title, isNull);
  });

  test(
    'reads embedded ID3 lyrics and never overwrites user-selected lyrics on repair',
    () async {
      final source = File('${root.path}/内嵌歌词.mp3');
      final bytes = _id3FileWith([
        _id3Text('TIT2', '内嵌歌词'),
        _id3Frame('USLT', [
          3,
          ...ascii.encode('chi'),
          0,
          ...utf8.encode('[00:01]文件里的歌词'),
        ]),
      ]);
      await source.writeAsBytes(bytes);
      final metadata = await readAudioMetadata(source, '.mp3');
      expect(metadata.lyrics, '[00:01]文件里的歌词');

      final library = MusicLibrary(Directory('${root.path}/persistent'));
      await library.open();
      final imported = await library.importFile(
        source,
        probe: (_) async => const Duration(seconds: 3),
      );
      expect(imported.song.lyrics, '[00:01]文件里的歌词');

      final lrc = await File(
        '${root.path}/用户.lrc',
      ).writeAsString('[00:02]用户改过');
      await library.importLyrics(imported.song.reference.id, lrc);
      await library.fileFor(imported.song).delete();
      final repaired = await library.importFile(
        source,
        probe: (_) async => const Duration(seconds: 3),
      );
      expect(repaired.disposition, ImportDisposition.repaired);
      expect(library.snapshot.songs.single.lyrics, '[00:02]用户改过');
    },
  );

  test('reads FLAC Vorbis comments and rejects truncated metadata', () async {
    final file = File('${root.path}/标签.flac');
    await file.writeAsBytes(_flacFile());
    final metadata = await readAudioMetadata(file, '.flac');
    expect(metadata.title, '无损合成');
    expect(metadata.artist, '测试艺人');
    expect(metadata.album, '测试专辑');
    expect(metadata.trackNumber, 3);
    expect(metadata.discNumber, 2);
    expect(metadata.lyrics, '[00:03]无损歌词');
    await validateAudioFile(file, '.flac');
    final truncated = File('${root.path}/坏.flac');
    await truncated.writeAsBytes((await file.readAsBytes()).sublist(0, 20));
    await expectLater(
      validateAudioFile(truncated, '.flac'),
      throwsA(isA<MusicFailure>()),
    );
  });

  test(
    'named queue survives reopen and importing does not change another playlist',
    () async {
      final storage = Directory('${root.path}/persistent');
      final library = MusicLibrary(storage);
      await library.open();
      final first = File('${root.path}/第一.wav');
      final second = File('${root.path}/第二.wav');
      await first.writeAsBytes(_minimalWave());
      await second.writeAsBytes(_minimalWave(2));
      final one = await library.importFile(
        first,
        probe: (_) async => const Duration(seconds: 1),
      );
      final two = await library.importFile(
        second,
        probe: (_) async => const Duration(seconds: 1),
      );
      await library.savePlaylist(
        MusicPlaylist(
          id: 'favorites',
          name: '收藏',
          songIds: [two.song.reference.id],
        ),
      );
      await library.activatePlaylist('favorites');
      final third = File('${root.path}/第三.wav');
      await third.writeAsBytes(_minimalWave(3));
      await library.importFile(
        third,
        probe: (_) async => const Duration(seconds: 1),
      );
      expect(library.snapshot.activePlaylistId, 'favorites');
      expect(library.snapshot.queue, [two.song.reference.id]);
      final reopened = MusicLibrary(storage);
      await reopened.open();
      expect(reopened.snapshot.activePlaylistId, 'favorites');
      expect(reopened.snapshot.queue, [two.song.reference.id]);
      expect(reopened.playlists.map((playlist) => playlist.id), [
        'all',
        'favorites',
      ]);
      expect(one.song.reference.id, isNotEmpty);
    },
  );

  test(
    'v1 library migrates to the default playlist without changing songs or queue',
    () async {
      final storage = Directory('${root.path}/persistent');
      final audio = Directory('${storage.path}/tianlai_music/audio');
      await audio.create(recursive: true);
      final bytes = _minimalWave();
      final id = sha256.convert(bytes).toString();
      final fileName = '$id.wav';
      await File('${audio.path}/$fileName').writeAsBytes(bytes);
      await File('${storage.path}/tianlai_music/library.json').writeAsString(
        jsonEncode({
          'version': 1,
          'songs': [
            {
              'id': id,
              'title': '旧曲目',
              'artist': '旧艺人',
              'fileName': fileName,
              'bytes': bytes.length,
              'durationMs': 1000,
              'lyrics': '[00:01]旧歌词',
            },
          ],
          'queue': [],
          'currentIndex': -1,
          'positionMs': 0,
          'repeat': false,
        }),
      );
      final library = MusicLibrary(storage);
      await library.open();
      expect(library.snapshot.playlists.single.id, 'all');
      expect(library.snapshot.playlists.single.songIds, [id]);
      expect(library.snapshot.queue, isEmpty);
      expect(library.snapshot.currentIndex, -1);
      expect(library.snapshot.songs.single.lyrics, '[00:01]旧歌词');
    },
  );
}

List<int> _id3File() {
  final frames = [
    _id3Text('TIT2', '合成曲目'),
    _id3Text('TPE1', '合成艺人'),
    _id3Text('TALB', '合成专辑'),
    _id3Text('TRCK', '2/9'),
    _id3Text('TPOS', '1/2'),
    _id3Frame('APIC', [
      3,
      ...ascii.encode('image/jpeg'),
      0,
      3,
      0,
      0xff,
      0xd8,
      0xff,
      0xd9,
    ]),
  ];
  final tag = frames.expand((frame) => frame).toList();
  return [
    ...ascii.encode('ID3'),
    3,
    0,
    0,
    ..._syncSafe(tag.length),
    ...tag,
    0xff,
    0xfb,
    0x90,
    0x64,
    ...List<int>.filled(417, 0),
  ];
}

/// 用给定帧构造成可解码的 MP3（ID3 头 + 一帧 128 kbps MPEG 音频）。
List<int> _id3FileWith(List<List<int>> frames) {
  final tag = frames.expand((frame) => frame).toList();
  return [
    ...ascii.encode('ID3'),
    3,
    0,
    0,
    ..._syncSafe(tag.length),
    ...tag,
    0xff,
    0xfb,
    0x90,
    0x64,
    ...List<int>.filled(417, 0),
  ];
}

/// UTF-16 文本字节；BOM 只在 encoding 1/2 且请求时写入。
List<int> _utf16(String text, {required bool bigEndian, bool bom = true}) => [
  if (bom) ...[bigEndian ? 0xfe : 0xff, bigEndian ? 0xff : 0xfe],
  for (final unit in text.codeUnits)
    if (bigEndian) ...[unit >> 8, unit & 0xff] else ...[unit & 0xff, unit >> 8],
];

List<int> _id3Text(String id, String text) =>
    _id3Frame(id, [3, ...utf8.encode(text)]);

List<int> _id3Frame(String id, List<int> body) => [
  ...ascii.encode(id),
  (body.length >> 24) & 0xff,
  (body.length >> 16) & 0xff,
  (body.length >> 8) & 0xff,
  body.length & 0xff,
  0,
  0,
  ...body,
];

List<int> _flacFile() {
  final comments = [
    ..._le32(4),
    ...utf8.encode('TEST'),
    ..._le32(6),
    ..._comment('TITLE=无损合成'),
    ..._comment('ARTIST=测试艺人'),
    ..._comment('ALBUM=测试专辑'),
    ..._comment('TRACKNUMBER=3/8'),
    ..._comment('DISCNUMBER=2/2'),
    ..._comment('LYRICS=[00:03]无损歌词'),
  ];
  final block = [
    0x84,
    (comments.length >> 16) & 0xff,
    (comments.length >> 8) & 0xff,
    comments.length & 0xff,
    ...comments,
  ];
  return [
    ...ascii.encode('fLaC'),
    0,
    0,
    0,
    34,
    ...List<int>.filled(34, 0),
    ...block,
    ...List<int>.filled(16, 0),
  ];
}

List<int> _comment(String value) => [
  ..._le32(utf8.encode(value).length),
  ...utf8.encode(value),
];
List<int> _le32(int value) => [
  value & 0xff,
  (value >> 8) & 0xff,
  (value >> 16) & 0xff,
  (value >> 24) & 0xff,
];
List<int> _syncSafe(int value) => [
  (value >> 21) & 0x7f,
  (value >> 14) & 0x7f,
  (value >> 7) & 0x7f,
  value & 0x7f,
];

List<int> _minimalWave([int multiplier = 1]) {
  final data = List<int>.filled(16 * multiplier, 0);
  final bytes = BytesBuilder();
  bytes.add(ascii.encode('RIFF'));
  bytes.add(_le32(36 + data.length));
  bytes.add(ascii.encode('WAVEfmt '));
  bytes.add(_le32(16));
  bytes.add([1, 0, 1, 0, 0x40, 0x1f, 0, 0, 0x80, 0x3e, 0, 0, 2, 0, 16, 0]);
  bytes.add(ascii.encode('data'));
  bytes.add(_le32(data.length));
  bytes.add(data);
  return bytes.takeBytes();
}
