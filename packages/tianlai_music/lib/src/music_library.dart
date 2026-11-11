import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as paths;

import 'lyrics.dart';
import 'song.dart';

typedef AudioProbe = Future<Duration> Function(File file);

class MusicFailure implements Exception {
  const MusicFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

enum ImportDisposition { added, duplicate, repaired }

class ImportResult {
  const ImportResult(this.song, this.disposition);
  final LocalSong song;
  final ImportDisposition disposition;
}

class LibrarySnapshot {
  LibrarySnapshot({
    required Iterable<LocalSong> songs,
    required Iterable<String> queue,
    this.currentIndex = -1,
    this.position = Duration.zero,
    this.repeat = false,
  }) : songs = List.unmodifiable(songs),
       queue = List.unmodifiable(queue);

  final List<LocalSong> songs;
  final List<String> queue;
  final int currentIndex;
  final Duration position;
  final bool repeat;

  Map<String, Object?> toJson() => {
    'version': 1,
    'songs': songs.map((song) => song.toJson()).toList(),
    'queue': queue,
    'currentIndex': currentIndex,
    'positionMs': position.inMilliseconds,
    'repeat': repeat,
  };

  factory LibrarySnapshot.fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1) {
      throw const FormatException('音乐索引版本不受支持');
    }
    final songs = (json['songs'] as List)
        .map((value) => LocalSong.fromJson(value as Map<String, dynamic>))
        .toList();
    final ids = songs.map((song) => song.reference.id).toSet();
    final queue = (json['queue'] as List).cast<String>();
    final index = json['currentIndex'] as int;
    final position = json['positionMs'] as int;
    if (ids.length != songs.length ||
        queue.any((id) => !ids.contains(id)) ||
        (queue.isEmpty ? index != -1 : index < 0 || index >= queue.length) ||
        position < 0) {
      throw const FormatException('音乐曲库或队列数据无效');
    }
    return LibrarySnapshot(
      songs: songs,
      queue: queue,
      currentIndex: index,
      position: Duration(milliseconds: position),
      repeat: json['repeat'] as bool,
    );
  }
}

class MusicLibrary {
  MusicLibrary(Directory storageDirectory)
    : directory = Directory(paths.join(storageDirectory.path, 'tianlai_music'));

  final Directory directory;
  LibrarySnapshot snapshot = LibrarySnapshot(songs: [], queue: []);
  Future<void> _pending = Future.value();
  bool _opened = false;

  File get _index => File(paths.join(directory.path, 'library.json'));
  File fileFor(LocalSong song) =>
      File(paths.join(directory.path, 'audio', song.fileName));

  Future<T> _exclusive<T>(Future<T> Function() work) {
    final result = _pending.then((_) => work());
    _pending = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace stack) {},
    );
    return result;
  }

  Future<void> open() => _exclusive(() async {
    if (_opened) return;
    await Directory(
      paths.join(directory.path, 'audio'),
    ).create(recursive: true);
    if (await _index.exists()) {
      try {
        if (await _index.length() > 16 * 1024 * 1024) {
          throw const FormatException('音乐索引过大，未覆盖原有资料');
        }
        snapshot = LibrarySnapshot.fromJson(
          jsonDecode(await _index.readAsString()) as Map<String, dynamic>,
        );
      } on FormatException catch (error) {
        throw MusicFailure('无法读取原有曲库：${error.message}');
      } on TypeError {
        throw const MusicFailure('原有曲库格式不正确，未覆盖原有资料');
      }
    }
    _opened = true;
  });

  void _requireOpen() {
    if (!_opened) throw StateError('MusicLibrary.open must complete first');
  }

  Future<void> _commit(LibrarySnapshot next) async {
    _requireOpen();
    final encoded = jsonEncode(next.toJson());
    if (utf8.encode(encoded).length > 16 * 1024 * 1024) {
      throw const MusicFailure('音乐索引已达本版 16 MB 上限，原有曲库保持不变');
    }
    final temporary = File('${_index.path}.pending');
    try {
      await temporary.writeAsString(encoded, flush: true);
      await temporary.rename(_index.path);
      snapshot = next;
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<ImportResult> importFile(
    File source, {
    required AudioProbe probe,
  }) => _exclusive(() async {
    _requireOpen();
    final extension = paths.extension(source.path).toLowerCase();
    if (!const {
      '.mp3',
      '.flac',
      '.m4a',
      '.aac',
      '.alac',
      '.wav',
      '.ogg',
      '.opus',
    }.contains(extension)) {
      throw const MusicFailure('此文件扩展名暂不支持，请选择普通音乐文件');
    }
    if (!await source.exists()) {
      throw const MusicFailure('选择的文件已不存在，请重新选择');
    }
    final bytes = await source.length();
    if (bytes == 0) throw const MusicFailure('文件为空，未加入曲库');
    final digest = (await sha256.bind(source.openRead()).first).toString();
    final existing = snapshot.songs
        .where((song) => song.reference.id == digest)
        .firstOrNull;
    if (existing != null && await _matches(fileFor(existing), digest, bytes)) {
      return ImportResult(existing, ImportDisposition.duplicate);
    }
    final fileName = existing?.fileName ?? '$digest$extension';
    final target = File(paths.join(directory.path, 'audio', fileName));
    final temporary = File(
      paths.join(
        directory.path,
        'audio',
        '$digest.${DateTime.now().microsecondsSinceEpoch}.partial$extension',
      ),
    );
    try {
      await source.copy(temporary.path);
      final handle = await temporary.open(mode: FileMode.append);
      try {
        await handle.flush();
      } finally {
        await handle.close();
      }
      if (!await _matches(temporary, digest, bytes)) {
        throw const MusicFailure('复制校验失败，原文件可能已变化，请重新导入');
      }
      if (extension == '.wav') await _validateWave(temporary);
      final duration = await probe(temporary);
      if (duration <= Duration.zero) {
        throw const MusicFailure('无法读取有效时长，文件损坏或编码不受支持');
      }
      await temporary.rename(target.path);
      final song =
          existing ??
          LocalSong(
            reference: SongReference(
              id: digest,
              title: paths.basenameWithoutExtension(source.path),
              artist: '未知艺人',
            ),
            fileName: fileName,
            bytes: bytes,
            duration: duration,
          );
      if (existing == null) {
        await _commit(
          LibrarySnapshot(
            songs: [...snapshot.songs, song],
            queue: [...snapshot.queue, digest],
            currentIndex: snapshot.queue.isEmpty ? 0 : snapshot.currentIndex,
            position: snapshot.position,
            repeat: snapshot.repeat,
          ),
        );
      }
      return ImportResult(
        song,
        existing == null ? ImportDisposition.added : ImportDisposition.repaired,
      );
    } on FileSystemException catch (error) {
      throw MusicFailure(
        '文件读写失败，请检查空间或文件访问权限：${error.osError?.message ?? error.message}',
      );
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  });

  Future<bool> _matches(File file, String digest, int bytes) async =>
      await file.exists() &&
      await file.length() == bytes &&
      (await sha256.bind(file.openRead()).first).toString() == digest;

  Future<void> verify(LocalSong song) async {
    if (!await fileFor(song).exists()) {
      throw const MusicFailure('歌曲文件已缺失，请重新导入原文件修复');
    }
    if (!await _matches(fileFor(song), song.reference.id, song.bytes)) {
      throw const MusicFailure('歌曲副本校验失败，请重新导入原文件修复');
    }
  }

  Future<void> saveTransport({
    required List<String> queue,
    required int currentIndex,
    required Duration position,
    required bool repeat,
  }) => _exclusive(() async {
    final ids = snapshot.songs.map((song) => song.reference.id).toSet();
    if (queue.any((id) => !ids.contains(id)) ||
        (queue.isEmpty
            ? currentIndex != -1
            : currentIndex < 0 || currentIndex >= queue.length) ||
        position < Duration.zero) {
      throw const MusicFailure('无法保存无效播放队列');
    }
    await _commit(
      LibrarySnapshot(
        songs: snapshot.songs,
        queue: queue,
        currentIndex: currentIndex,
        position: position,
        repeat: repeat,
      ),
    );
  });

  Future<void> importLyrics(String songId, File source) => _exclusive(() async {
    if (await source.length() > 2 * 1024 * 1024) {
      throw const MusicFailure('歌词文件超过 2 MB，请选择较小的 LRC 文件');
    }
    String text;
    try {
      text = await source.readAsString();
    } on FormatException {
      throw const MusicFailure('歌词需要 UTF-8 编码，请转换后重新选择');
    }
    if (Lyrics.parse(text).lines.isEmpty) {
      throw const MusicFailure('没有找到有效的 LRC 时间标签，原歌词保持不变');
    }
    if (!snapshot.songs.any((song) => song.reference.id == songId)) {
      throw const MusicFailure('对应歌曲已不存在');
    }
    await _commit(
      LibrarySnapshot(
        songs: snapshot.songs.map(
          (song) => song.reference.id == songId ? song.withLyrics(text) : song,
        ),
        queue: snapshot.queue,
        currentIndex: snapshot.currentIndex,
        position: snapshot.position,
        repeat: snapshot.repeat,
      ),
    );
  });

  Future<void> _validateWave(File file) async {
    final handle = await file.open();
    try {
      final length = await handle.length();
      final header = await handle.read(12);
      if (header.length != 12 ||
          ascii.decode(header.sublist(0, 4), allowInvalid: true) != 'RIFF' ||
          ascii.decode(header.sublist(8, 12), allowInvalid: true) != 'WAVE') {
        throw const MusicFailure('WAV 文件头损坏');
      }
      final declared =
          ByteData.sublistView(header).getUint32(4, Endian.little) + 8;
      if (declared > length || declared < 44) {
        throw const MusicFailure('WAV 文件不完整');
      }
      var offset = 12;
      var hasFormat = false;
      var hasAudio = false;
      while (offset + 8 <= declared) {
        await handle.setPosition(offset);
        final chunk = await handle.read(8);
        final size = ByteData.sublistView(chunk).getUint32(4, Endian.little);
        final type = ascii.decode(chunk.sublist(0, 4), allowInvalid: true);
        if (offset + 8 + size > declared) {
          throw const MusicFailure('WAV 音频块不完整');
        }
        if (type == 'fmt ' && size >= 16) hasFormat = true;
        if (type == 'data' && size > 0) hasAudio = true;
        offset += 8 + size + size % 2;
      }
      if (!hasFormat || !hasAudio) {
        throw const MusicFailure('WAV 缺少有效的格式或音频数据');
      }
    } finally {
      await handle.close();
    }
  }
}
