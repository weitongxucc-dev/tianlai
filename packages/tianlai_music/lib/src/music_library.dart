import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:path/path.dart' as paths;

import 'lyrics.dart';
import 'listening_history.dart';
import 'audio_metadata.dart';
import 'audio_format.dart';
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

/// 单个文件的导入结果，用于逐条展示，不让失败项被汇总信息淹没。
class ImportOutcome {
  const ImportOutcome.ok(this.fileName, this.song)
    : failure = null,
      duplicate = false;

  const ImportOutcome.duplicate(this.fileName, this.song)
    : failure = null,
      duplicate = true;

  const ImportOutcome.failed(this.fileName, this.failure)
    : song = null,
      duplicate = false;

  final String fileName;
  final LocalSong? song;
  final String? failure;
  final bool duplicate;

  bool get ok => failure == null;
}

String describeIoFailure(FileSystemException error) {
  final code = error.osError?.errorCode;
  // ENOSPC（Linux）/ ERROR_DISK_FULL（Windows）与 EACCES / ERROR_ACCESS_DENIED。
  if (code == 28 || code == 112) {
    return '本机存储空间不足，已停止导入。清理空间后可以重新选择这些文件';
  }
  if (code == 13 || code == 5) {
    return '没有读写这个文件的权限。请重新选择文件，或检查系统的存储权限';
  }
  return '文件读写失败，已保留原有资料。可以稍后重试，或换一个文件再试';
}

class MusicPlaylist {
  MusicPlaylist({
    required this.id,
    required this.name,
    required Iterable<String> songIds,
  }) : songIds = List.unmodifiable(songIds);

  final String id;
  final String name;
  final List<String> songIds;

  MusicPlaylist copyWith({String? name, Iterable<String>? songIds}) =>
      MusicPlaylist(
        id: id,
        name: name ?? this.name,
        songIds: songIds ?? this.songIds,
      );

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'songIds': songIds};

  factory MusicPlaylist.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final name = json['name'] as String;
    final songIds = (json['songIds'] as List).cast<String>();
    if (!RegExp(r'^[a-z0-9-]{1,64}$').hasMatch(id) ||
        name.trim().isEmpty ||
        name.length > 80 ||
        songIds.toSet().length != songIds.length) {
      throw const FormatException('歌单信息无效');
    }
    return MusicPlaylist(id: id, name: name, songIds: songIds);
  }
}

/// 一次「听过」记录。只保存歌曲身份与时间，不保存播放位置。
class RecentPlay {
  const RecentPlay({required this.songId, required this.at});

  final String songId;
  final DateTime at;

  Map<String, Object?> toJson() => {
    'id': songId,
    'at': at.toUtc().millisecondsSinceEpoch,
  };

  factory RecentPlay.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final at = json['at'] as int;
    if (id.isEmpty || at < 0) {
      throw const FormatException('最近播放记录无效');
    }
    return RecentPlay(
      songId: id,
      at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    );
  }
}

class LibrarySnapshot {
  LibrarySnapshot({
    required Iterable<LocalSong> songs,
    required Iterable<String> queue,
    this.currentIndex = -1,
    this.position = Duration.zero,
    this.repeat = false,
    Iterable<MusicPlaylist>? playlists,
    this.activePlaylistId = 'all',
  }) : songs = List.unmodifiable(songs),
       queue = List.unmodifiable(queue),
       playlists = List.unmodifiable(
         playlists ?? [MusicPlaylist(id: 'all', name: '全部歌曲', songIds: queue)],
       );

  final List<LocalSong> songs;
  final List<String> queue;
  final int currentIndex;
  final Duration position;
  final bool repeat;
  final List<MusicPlaylist> playlists;
  final String activePlaylistId;

  LibrarySnapshot copyWith({
    Iterable<LocalSong>? songs,
    Iterable<String>? queue,
    int? currentIndex,
    Duration? position,
    bool? repeat,
    Iterable<MusicPlaylist>? playlists,
    String? activePlaylistId,
  }) => LibrarySnapshot(
    songs: songs ?? this.songs,
    queue: queue ?? this.queue,
    currentIndex: currentIndex ?? this.currentIndex,
    position: position ?? this.position,
    repeat: repeat ?? this.repeat,
    playlists: playlists ?? this.playlists,
    activePlaylistId: activePlaylistId ?? this.activePlaylistId,
  );

  Map<String, Object?> toJson() => {
    'version': 2,
    'songs': songs.map((song) => song.toJson()).toList(),
    'queue': queue,
    'currentIndex': currentIndex,
    'positionMs': position.inMilliseconds,
    'repeat': repeat,
    'playlists': playlists.map((playlist) => playlist.toJson()).toList(),
    'activePlaylistId': activePlaylistId,
  };

  factory LibrarySnapshot.fromJson(Map<String, dynamic> json) {
    final version = json['version'] as int?;
    if (version != 1 && version != 2) {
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
    final parsedPlaylists = version == 2
        ? (json['playlists'] as List)
              .map(
                (value) =>
                    MusicPlaylist.fromJson(value as Map<String, dynamic>),
              )
              // 已退出曲库的歌曲不再留在歌单里；索引不因此拒绝打开。
              .map(
                (playlist) => playlist.copyWith(
                  songIds: playlist.songIds.where(ids.contains).toList(),
                ),
              )
              .toList()
        : <MusicPlaylist>[];
    final all = parsedPlaylists
        .where((playlist) => playlist.id == 'all')
        .firstOrNull;
    // 旧索引可能只把当前队列写进了“全部歌曲”，恢复缺少的曲库条目。
    final allIds = {...?all?.songIds, ...ids};
    final playlists = [
      MusicPlaylist(id: 'all', name: all?.name ?? '全部歌曲', songIds: allIds),
      ...parsedPlaylists.where((playlist) => playlist.id != 'all'),
    ];
    final playlistIds = playlists.map((playlist) => playlist.id).toSet();
    if (parsedPlaylists.map((playlist) => playlist.id).toSet().length !=
        parsedPlaylists.length) {
      throw const FormatException('歌单数据无效');
    }
    final savedActivePlaylistId = version == 2
        ? json['activePlaylistId'] as String
        : 'all';
    // 活动歌单被删或索引来自旧版本时回到全部歌曲，不阻塞曲库打开。
    final activePlaylistId = playlistIds.contains(savedActivePlaylistId)
        ? savedActivePlaylistId
        : 'all';
    return LibrarySnapshot(
      songs: songs,
      queue: queue,
      currentIndex: index,
      position: Duration(milliseconds: position),
      repeat: json['repeat'] as bool,
      playlists: playlists,
      activePlaylistId: activePlaylistId,
    );
  }
}

class MusicLibrary {
  MusicLibrary(Directory storageDirectory)
    : directory = Directory(paths.join(storageDirectory.path, 'tianlai_music'));

  final Directory directory;
  late final _listening = ListeningHistory(
    File(paths.join(directory.path, 'listening.json')),
  );

  Duration? listenedThisWeek(DateTime now) => _listening.thisWeek(now);
  String? get listeningFailure => _listening.failure;

  void addListening(DateTime at, Duration duration) =>
      _listening.add(at, duration);

  Future<void> saveListening() => _exclusive(_listening.save);

  LibrarySnapshot snapshot = LibrarySnapshot(
    songs: [],
    queue: [],
    playlists: [MusicPlaylist(id: 'all', name: '全部歌曲', songIds: [])],
  );
  Future<void> _pending = Future.value();
  bool _opened = false;
  List<RecentPlay> _recent = const [];
  final Set<String> _failedAudioVerification = {};

  /// 最近播放单独存放，损坏时不阻塞曲库；原因留给界面说明。
  String? recentFailure;

  /// 歌单自愈写回失败时的可见说明，不阻塞曲库打开。
  String? playlistFailure;

  /// 内置歌单只由曲库维护，不参与用户歌单的创建、改名和删除。
  static const systemPlaylistId = 'all';

  // 与用户歌单生成的 playlist-* 分开，且满足旧索引的 ID 校验。
  static const _favoritesId = 'system-favorites-v1';

  /// 最近播放保留条数。
  static const recentLimit = 20;

  /// 单个文件导入上限：单曲远小于此值，避免误选视频或镜像塞满空间。
  static const maxImportBytes = 512 * 1024 * 1024;

  File get _index => File(paths.join(directory.path, 'library.json'));
  File get _recentIndex => File(paths.join(directory.path, 'recent.json'));
  Directory get _covers => Directory(paths.join(directory.path, 'covers'));
  File fileFor(LocalSong song) =>
      File(paths.join(directory.path, 'audio', song.fileName));
  File coverFileFor(LocalSong song) =>
      File(paths.join(directory.path, 'covers', song.coverFileName!));

  /// Completes after queued transport checkpoints and recent-play writes.
  Future<void> get pendingWrites => _pending;

  Future<T> withArchiveAccess<T>(
    Future<T> Function() work, {
    required bool reload,
  }) => _exclusive(() async {
    final result = await work();
    if (reload && await _index.exists()) {
      snapshot = LibrarySnapshot.fromJson(
        jsonDecode(await _index.readAsString()) as Map<String, dynamic>,
      );
    }
    return result;
  });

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
    await _covers.create(recursive: true);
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
    // 清理已退出曲库的索引引用，保留可以重新定位的歌曲位置。
    await _healPlaylistsLocked();
    await _loadRecent();
    await _listening.open();
  });

  Future<void> _loadRecent() async {
    final file = _recentIndex;
    if (!await file.exists()) {
      _recent = const [];
      return;
    }
    try {
      if (await file.length() > 512 * 1024) {
        throw const FormatException('最近播放记录过大');
      }
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (decoded['version'] != 1) {
        throw const FormatException('最近播放版本不受支持');
      }
      _recent = (decoded['plays'] as List? ?? const [])
          .map((value) => RecentPlay.fromJson(value as Map<String, dynamic>))
          .take(recentLimit)
          .toList();
    } on FormatException catch (error) {
      await _quarantineRecent(error.message);
    } on TypeError {
      await _quarantineRecent('最近播放格式不正确');
    }
  }

  /// 损坏时保留原文件作为证据，不静默覆盖。
  Future<void> _quarantineRecent(String reason) async {
    final file = _recentIndex;
    _recent = const [];
    recentFailure = '$reason；原文件已保留，重新播放会重建最近播放';
    final target = File(
      '${file.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}',
    );
    try {
      await file.rename(target.path);
    } on FileSystemException {
      // 改名失败也保留原文件；下次播放仍会重建，问题在上面的提示里说明。
    }
  }

  List<RecentPlay> get recent => List.unmodifiable(_recent);

  /// 与曲库匹配过的最近播放；已移除的歌曲不返回。
  List<LocalSong> get recentSongs => [
    for (final entry in _recent)
      ...snapshot.songs
          .where((song) => song.reference.id == entry.songId)
          .take(1),
  ];

  /// 记录一次播放；同一首歌只保留最近一条。
  Future<void> recordPlayed(String songId) => _exclusive(() async {
    _requireOpen();
    if (!snapshot.songs.any((song) => song.reference.id == songId)) return;
    _recent = [
      RecentPlay(songId: songId, at: DateTime.now()),
      ..._recent.where((entry) => entry.songId != songId),
    ].take(recentLimit).toList();
    await _writeRecent();
  });

  Future<void> _writeRecent() async {
    final file = _recentIndex;
    final encoded = jsonEncode({
      'version': 1,
      'plays': _recent.map((entry) => entry.toJson()).toList(),
    });
    final temporary = File('${file.path}.pending');
    try {
      await temporary.writeAsString(encoded, flush: true);
      await temporary.rename(file.path);
    } on FileSystemException catch (error) {
      throw MusicFailure('最近播放未保存：${error.osError?.message ?? error.message}');
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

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
    int maxBytes = maxImportBytes,
  }) => _exclusive(() async {
    _requireOpen();
    if (!await source.exists()) {
      throw const MusicFailure('选择的文件已不存在，请重新选择');
    }
    final fromPath = paths.extension(source.path).toLowerCase();
    final extension = supportedAudioExtensions.contains(fromPath)
        ? fromPath
        : await detectAudioExtension(source) ?? fromPath;
    if (!supportedAudioExtensions.contains(extension)) {
      throw const MusicFailure(
        '这个格式暂不支持，请选择 mp3、flac、m4a、wav、ogg 或 opus 等普通音乐文件',
      );
    }
    final bytes = await source.length();
    if (bytes == 0) throw const MusicFailure('文件为空，未加入曲库');
    if (bytes > maxBytes) {
      final limit = (maxBytes / (1024 * 1024)).round();
      throw MusicFailure('文件超过 $limit MB，本版不支持导入这么大的文件。请换一个较小的音乐文件');
    }
    final digest = (await sha256.bind(source.openRead()).first).toString();
    final existing = snapshot.songs
        .where((song) => song.reference.id == digest)
        .firstOrNull;
    if (existing != null && await _matches(fileFor(existing), digest, bytes)) {
      _failedAudioVerification.remove(digest);
      return ImportResult(existing, ImportDisposition.duplicate);
    }
    final target = existing == null
        ? File(paths.join(directory.path, 'audio', '$digest$extension'))
        : fileFor(existing);
    return _withVerifiedAudioCopy(source, target, digest, bytes, probe, (
      temporary,
      duration,
      extension,
    ) async {
      final metadata = await readAudioMetadata(temporary, extension);
      String? coverFileName;
      if (metadata.cover != null) {
        final cover = metadata.cover!;
        coverFileName = '$digest.${cover.extension}';
        final coverTarget = File(paths.join(_covers.path, coverFileName));
        await coverTarget.writeAsBytes(cover.bytes, flush: true);
      }
      await temporary.rename(target.path);
      _failedAudioVerification.remove(digest);
      // 歌名缺失回退文件名；歌手缺失保留空字符串，由界面跳过这一行，
      // 不写「未知艺人」之类的编造值（用户可在 App 内自行补充）。
      final title = metadata.title?.trim().isNotEmpty == true
          ? metadata.title!.trim()
          : paths.basenameWithoutExtension(source.path);
      final artist = metadata.artist?.trim().isNotEmpty == true
          ? metadata.artist!.trim()
          : '';
      // 文件内嵌歌词只在首次导入或原来没有歌词时补入，
      // 不覆盖用户在 App 里已经选过的 LRC。
      final embedded = metadata.lyrics;
      final song = existing == null
          ? LocalSong(
              reference: SongReference(
                id: digest,
                title: title,
                artist: artist,
              ),
              fileName: paths.basename(target.path),
              bytes: bytes,
              duration: duration,
              lyrics: embedded,
              album: metadata.album,
              trackNumber: metadata.trackNumber,
              discNumber: metadata.discNumber,
              coverFileName: coverFileName,
            )
          : existing.lyrics == null && embedded != null
          ? existing.withLyrics(embedded)
          : existing;
      if (existing == null) {
        await _commit(
          LibrarySnapshot(
            songs: [...snapshot.songs, song],
            queue: snapshot.activePlaylistId == 'all'
                ? [...snapshot.queue, digest]
                : snapshot.queue,
            currentIndex:
                snapshot.queue.isEmpty && snapshot.activePlaylistId == 'all'
                ? 0
                : snapshot.currentIndex,
            position: snapshot.position,
            repeat: snapshot.repeat,
            playlists: _addToAll(snapshot.playlists, digest),
            activePlaylistId: snapshot.activePlaylistId,
          ),
        );
      } else if (song != existing) {
        await _commit(
          LibrarySnapshot(
            songs: [
              for (final value in snapshot.songs)
                value.reference.id == digest ? song : value,
            ],
            queue: snapshot.queue,
            currentIndex: snapshot.currentIndex,
            position: snapshot.position,
            repeat: snapshot.repeat,
            playlists: snapshot.playlists,
            activePlaylistId: snapshot.activePlaylistId,
          ),
        );
      }
      return ImportResult(
        song,
        existing == null ? ImportDisposition.added : ImportDisposition.repaired,
      );
    });
  });

  /// 只修复指定曲目的私有音频副本，原有索引及关联关系继续使用同一个身份。
  Future<bool> relocateFile(String songId, File source, AudioProbe probe) =>
      _exclusive(() async {
        _requireOpen();
        final song = snapshot.songs
            .where((song) => song.reference.id == songId)
            .firstOrNull;
        if (song == null) throw const MusicFailure('这首歌已不在曲库');
        if (!await _matches(source, songId, song.bytes)) {
          throw const MusicFailure('所选文件与这首歌的原文件不一致，请重新选择原文件');
        }
        final target = fileFor(song);
        if (await _matches(target, songId, song.bytes)) {
          _failedAudioVerification.remove(songId);
          return false;
        }
        await _withVerifiedAudioCopy(
          source,
          target,
          songId,
          song.bytes,
          probe,
          (temporary, _, _) async {
            await temporary.rename(target.path);
          },
        );
        _failedAudioVerification.remove(songId);
        return true;
      });

  /// 扫描缺失或大小异常的副本，也列出播放时发现的同大小损坏。
  /// 逐次播放仍使用完整哈希校验，打开来源页无需读取整个曲库的音频内容。
  Future<List<LocalSong>> songsNeedingRelocation() => _exclusive(() async {
    final affected = <LocalSong>[];
    for (final song in snapshot.songs) {
      final info = await fileFor(song).stat();
      if (info.type != FileSystemEntityType.file ||
          info.size != song.bytes ||
          _failedAudioVerification.contains(song.reference.id)) {
        affected.add(song);
      }
    }
    return affected;
  });

  Future<T> _withVerifiedAudioCopy<T>(
    File source,
    File target,
    String digest,
    int bytes,
    AudioProbe probe,
    Future<T> Function(File temporary, Duration duration, String extension)
    install,
  ) async {
    final extension = paths.extension(target.path);
    final temporary = File(
      paths.join(
        target.parent.path,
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
        throw const MusicFailure('复制校验失败，所选文件可能已变化，请重新选择');
      }
      await validateAudioFile(temporary, extension);
      final duration = await probe(temporary);
      if (duration <= Duration.zero) {
        throw const MusicFailure('无法读取有效时长，文件损坏或编码不受支持');
      }
      return await install(temporary, duration, extension);
    } on FileSystemException catch (error) {
      throw MusicFailure(describeIoFailure(error));
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<bool> _matches(File file, String digest, int bytes) async =>
      await file.exists() &&
      await file.length() == bytes &&
      (await sha256.bind(file.openRead()).first).toString() == digest;

  Future<void> verify(LocalSong song) async {
    final id = song.reference.id;
    if (!await fileFor(song).exists()) {
      _failedAudioVerification.add(id);
      throw const MusicFailure('歌曲文件已缺失，请到音乐来源与导入重新定位原文件');
    }
    if (!await _matches(fileFor(song), id, song.bytes)) {
      _failedAudioVerification.add(id);
      throw const MusicFailure('歌曲副本校验失败，请到音乐来源与导入重新定位原文件');
    }
    _failedAudioVerification.remove(id);
  }

  Future<void> saveTransport({
    required List<String> queue,
    required int currentIndex,
    required Duration position,
    required bool repeat,
  }) => _exclusive(() async {
    _requireOpen();
    // 切换歌单也会写入队列。等前面的写入结束，再与实际落盘的状态比较。
    if (currentIndex == snapshot.currentIndex &&
        position == snapshot.position &&
        repeat == snapshot.repeat &&
        listEquals(queue, snapshot.queue)) {
      return;
    }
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
        playlists: snapshot.playlists,
        activePlaylistId: snapshot.activePlaylistId,
      ),
    );
  });

  List<MusicPlaylist> _addToAll(List<MusicPlaylist> playlists, String id) {
    final all = playlists.firstWhere(
      (playlist) => playlist.id == 'all',
      orElse: () => MusicPlaylist(id: 'all', name: '全部歌曲', songIds: []),
    );
    final updated = all.songIds.contains(id)
        ? all
        : all.copyWith(songIds: [...all.songIds, id]);
    return [updated, ...playlists.where((playlist) => playlist.id != 'all')];
  }

  List<MusicPlaylist> get playlists => snapshot.playlists;

  List<MusicPlaylist> get customPlaylists => [
    for (final playlist in snapshot.playlists)
      if (playlist.id != systemPlaylistId && playlist.id != _favoritesId)
        playlist,
  ];

  MusicPlaylist? playlistById(String id) =>
      snapshot.playlists.where((playlist) => playlist.id == id).firstOrNull;

  void _requireEditablePlaylistId(String id) {
    if (id == systemPlaylistId) {
      throw const MusicFailure('“全部歌曲”由曲库维护，不能修改');
    }
    if (id == _favoritesId) {
      throw const MusicFailure('请在播放器中添加或取消收藏');
    }
  }

  MusicPlaylist _requireCustomPlaylist(String id) {
    _requireEditablePlaylistId(id);
    final playlist = playlistById(id);
    if (playlist == null) throw const MusicFailure('歌单不存在');
    return playlist;
  }

  String _validPlaylistName(String name, {String? ignoreId}) {
    final normalized = name.trim();
    if (normalized.isEmpty) throw const MusicFailure('歌单名称不能为空');
    if (normalized.length > 80) {
      throw const MusicFailure('歌单名称不能超过 80 个字符');
    }
    final folded = normalized.toLowerCase();
    if (snapshot.playlists.any(
      (playlist) =>
          playlist.id != ignoreId &&
          playlist.id != _favoritesId &&
          playlist.name.trim().toLowerCase() == folded,
    )) {
      throw const MusicFailure('已有同名歌单，请换一个名字');
    }
    return normalized;
  }

  Future<MusicPlaylist> createPlaylist(String name) => _exclusive(() async {
    _requireOpen();
    final normalized = _validPlaylistName(name);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    var id = 'playlist-$stamp';
    var suffix = 1;
    while (playlistById(id) != null) {
      id = 'playlist-$stamp-$suffix';
      suffix++;
    }
    final playlist = MusicPlaylist(id: id, name: normalized, songIds: const []);
    await _commit(
      snapshot.copyWith(playlists: [...snapshot.playlists, playlist]),
    );
    return playlist;
  });

  Future<MusicPlaylist> renamePlaylist(String id, String name) =>
      _exclusive(() async {
        _requireOpen();
        final playlist = _requireCustomPlaylist(id);
        final updated = playlist.copyWith(
          name: _validPlaylistName(name, ignoreId: id),
        );
        await _commit(
          snapshot.copyWith(
            playlists: [
              for (final value in snapshot.playlists)
                value.id == id ? updated : value,
            ],
          ),
        );
        return updated;
      });

  /// 删除歌单只删歌曲关系，不碰曲库条目、音频副本或其他歌单。
  Future<void> deletePlaylist(String id) => _exclusive(() async {
    _requireOpen();
    _requireCustomPlaylist(id);
    await _commit(
      snapshot.copyWith(
        playlists: [
          for (final playlist in snapshot.playlists)
            if (playlist.id != id) playlist,
        ],
        activePlaylistId: snapshot.activePlaylistId == id
            ? systemPlaylistId
            : snapshot.activePlaylistId,
      ),
    );
  });

  Future<MusicPlaylist> addSongToPlaylist(String playlistId, String songId) =>
      _exclusive(() async {
        _requireOpen();
        final playlist = _requireCustomPlaylist(playlistId);
        final song = snapshot.songs
            .where((song) => song.reference.id == songId)
            .firstOrNull;
        if (song == null) throw const MusicFailure('这首歌已不在曲库');
        if (playlist.songIds.contains(songId)) {
          throw const MusicFailure('这首歌已在歌单中');
        }
        if (!await fileFor(song).exists()) {
          throw const MusicFailure('歌曲文件已缺失，请重新导入原文件修复');
        }
        final updated = playlist.copyWith(
          songIds: [...playlist.songIds, songId],
        );
        await _commit(
          snapshot.copyWith(
            playlists: [
              for (final value in snapshot.playlists)
                value.id == playlistId ? updated : value,
            ],
          ),
        );
        return updated;
      });

  Future<MusicPlaylist> removeSongFromPlaylist(
    String playlistId,
    String songId,
  ) => _exclusive(() async {
    _requireOpen();
    final playlist = _requireCustomPlaylist(playlistId);
    if (!playlist.songIds.contains(songId)) {
      throw const MusicFailure('这首歌不在歌单中');
    }
    final updated = playlist.copyWith(
      songIds: playlist.songIds.where((id) => id != songId).toList(),
    );
    await _commit(
      snapshot.copyWith(
        playlists: [
          for (final value in snapshot.playlists)
            value.id == playlistId ? updated : value,
        ],
      ),
    );
    return updated;
  });

  Future<MusicPlaylist> reorderPlaylist(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) => _exclusive(() async {
    _requireOpen();
    final playlist = _requireCustomPlaylist(playlistId);
    final length = playlist.songIds.length;
    if (oldIndex < 0 ||
        oldIndex >= length ||
        newIndex < 0 ||
        newIndex > length) {
      throw const MusicFailure('无法调整歌单顺序');
    }
    if (oldIndex < newIndex) newIndex--;
    if (oldIndex == newIndex) return playlist;
    final ids = [...playlist.songIds];
    ids.insert(newIndex, ids.removeAt(oldIndex));
    final updated = playlist.copyWith(songIds: ids);
    await _commit(
      snapshot.copyWith(
        playlists: [
          for (final value in snapshot.playlists)
            value.id == playlistId ? updated : value,
        ],
      ),
    );
    return updated;
  });

  /// 清理已经退出曲库的索引引用，保留等待重新定位的歌曲位置。
  Future<bool> healPlaylists({String? playlistId}) => _exclusive(() async {
    _requireOpen();
    return _healPlaylistsLocked(playlistId: playlistId);
  });

  Future<bool> _healPlaylistsLocked({String? playlistId}) async {
    final targets = [
      for (final playlist in snapshot.playlists)
        if (playlist.id != systemPlaylistId &&
            (playlistId == null || playlist.id == playlistId))
          playlist,
    ];
    if (targets.isEmpty) return false;
    final songIds = snapshot.songs.map((song) => song.reference.id).toSet();
    var changed = false;
    final updated = <MusicPlaylist>[];
    for (final playlist in snapshot.playlists) {
      if (playlist.id == systemPlaylistId ||
          (playlistId != null && playlist.id != playlistId)) {
        updated.add(playlist);
        continue;
      }
      final ids = playlist.songIds.where(songIds.contains).toList();
      if (ids.length == playlist.songIds.length) {
        updated.add(playlist);
      } else {
        changed = true;
        updated.add(playlist.copyWith(songIds: ids));
      }
    }
    if (!changed) return false;
    final next = snapshot.copyWith(playlists: updated);
    try {
      await _commit(next);
    } on MusicFailure catch (error) {
      snapshot = next;
      playlistFailure = '${error.message}；失效歌曲已从当前歌单移除';
    } on FileSystemException catch (error) {
      snapshot = next;
      playlistFailure = '歌单索引未保存：${error.message}';
    }
    return true;
  }

  Future<void> savePlaylist(MusicPlaylist playlist) => _exclusive(() async {
    _requireOpen();
    _requireEditablePlaylistId(playlist.id);
    if (!RegExp(r'^[a-z0-9-]{1,64}$').hasMatch(playlist.id)) {
      throw const MusicFailure('歌单编号无效');
    }
    final name = _validPlaylistName(playlist.name, ignoreId: playlist.id);
    if (playlist.songIds.toSet().length != playlist.songIds.length) {
      throw const MusicFailure('歌单里有重复歌曲');
    }
    final ids = snapshot.songs.map((song) => song.reference.id).toSet();
    if (playlist.songIds.any((id) => !ids.contains(id))) {
      throw const MusicFailure('歌单包含不存在的歌曲');
    }
    final next = playlist.name == name
        ? playlist
        : playlist.copyWith(name: name);
    final exists = playlistById(playlist.id) != null;
    await _commit(
      snapshot.copyWith(
        playlists: exists
            ? [
                for (final value in snapshot.playlists)
                  value.id == playlist.id ? next : value,
              ]
            : [...snapshot.playlists, next],
      ),
    );
  });

  Future<void> activatePlaylist(String id) => _exclusive(() async {
    _requireOpen();
    await _healPlaylistsLocked(playlistId: id);
    final playlist = playlistById(id);
    if (playlist == null) throw const MusicFailure('歌单不存在');
    await _commit(
      snapshot.copyWith(
        queue: playlist.songIds,
        currentIndex: playlist.songIds.isEmpty ? -1 : 0,
        position: Duration.zero,
        activePlaylistId: id,
      ),
    );
  });

  /// 修正曲库内的歌名、歌手与专辑。只改库内元数据，不写回音频文件。
  Future<LocalSong> updateMetadata(
    String songId, {
    String? title,
    String? artist,
    String? album,
  }) => _exclusive(() async {
    _requireOpen();
    final index = snapshot.songs.indexWhere(
      (song) => song.reference.id == songId,
    );
    if (index < 0) throw const MusicFailure('这首歌已不在曲库');
    final song = snapshot.songs[index];
    String normalized(String? value, String fallback) {
      final trimmed = value?.trim();
      return trimmed == null || trimmed.isEmpty ? fallback : trimmed;
    }

    final nextTitle = normalized(title, song.reference.title);
    final nextArtist = normalized(artist, song.reference.artist);
    if (nextTitle.length > 80 || nextArtist.length > 80) {
      throw const MusicFailure('歌名和歌手不能超过 80 个字符');
    }
    final rawAlbum = album?.trim();
    final nextAlbum = rawAlbum == null || rawAlbum.isEmpty ? null : rawAlbum;
    if (nextAlbum != null && nextAlbum.length > 80) {
      throw const MusicFailure('专辑名不能超过 80 个字符');
    }
    final updated = song.withMetadata(
      title: nextTitle,
      artist: nextArtist,
      album: nextAlbum,
      trackNumber: song.trackNumber,
      discNumber: song.discNumber,
      coverFileName: song.coverFileName,
    );
    final songs = [...snapshot.songs]..[index] = updated;
    await _commit(
      LibrarySnapshot(
        songs: songs,
        queue: snapshot.queue,
        currentIndex: snapshot.currentIndex,
        position: snapshot.position,
        repeat: snapshot.repeat,
        playlists: snapshot.playlists,
        activePlaylistId: snapshot.activePlaylistId,
      ),
    );
    return updated;
  });

  /// 更换或移除歌曲封面。只改 App 私有封面副本，不写回音频文件。
  /// 传 null 表示移除，列表与播放页回到内置占位封面。
  Future<LocalSong> updateCover(String songId, File? source) =>
      _exclusive(() async {
        _requireOpen();
        final index = snapshot.songs.indexWhere(
          (song) => song.reference.id == songId,
        );
        if (index < 0) throw const MusicFailure('这首歌已不在曲库');
        final song = snapshot.songs[index];
        String? coverFileName;
        File? temporary;
        if (source != null) {
          if (!await source.exists()) {
            throw const MusicFailure('选择的图片已不存在，请重新选择');
          }
          final bytes = await source.length();
          if (bytes == 0) throw const MusicFailure('图片文件为空');
          if (bytes > 8 * 1024 * 1024) {
            throw const MusicFailure('图片超过 8 MB，请换一张较小的封面');
          }
          final extension = await detectImageExtension(source);
          if (extension == null) {
            throw const MusicFailure('请选择 JPG、PNG 或 WebP 图片');
          }
          final name = '${song.reference.id}$extension';
          temporary = File(
            paths.join(
              _covers.path,
              '$name.${DateTime.now().microsecondsSinceEpoch}.partial',
            ),
          );
          try {
            await source.copy(temporary.path);
            if (await temporary.length() != bytes) {
              throw const MusicFailure('复制封面失败，请重新选择图片');
            }
            final target = File(paths.join(_covers.path, name));
            await temporary.rename(target.path);
            coverFileName = name;
          } on FileSystemException catch (error) {
            throw MusicFailure(describeIoFailure(error));
          } finally {
            if (await temporary.exists()) await temporary.delete();
          }
        }
        final previous = song.coverFileName;
        final updated = song.withMetadata(
          title: song.reference.title,
          artist: song.reference.artist,
          album: song.album,
          trackNumber: song.trackNumber,
          discNumber: song.discNumber,
          coverFileName: coverFileName,
        );
        await _commit(
          LibrarySnapshot(
            songs: [...snapshot.songs]..[index] = updated,
            queue: snapshot.queue,
            currentIndex: snapshot.currentIndex,
            position: snapshot.position,
            repeat: snapshot.repeat,
            playlists: snapshot.playlists,
            activePlaylistId: snapshot.activePlaylistId,
          ),
        );
        // 换了扩展名才会留下旧文件；同名覆盖时 target 已是最新。
        if (previous != null && previous != coverFileName) {
          final old = File(paths.join(_covers.path, previous));
          try {
            if (await old.exists()) await old.delete();
          } on FileSystemException {
            // 索引已指向新封面，旧文件残留不影响使用。
          }
        }
        return updated;
      });

  /// 只删曲库记录与 App 私有副本；用户选择的源文件不在本目录，不会被碰。
  ///
  /// 返回非空字符串表示索引已更新，但私有副本没有完全删掉。
  Future<String?> removeSong(String songId) => _exclusive(() async {
    _requireOpen();
    final index = snapshot.songs.indexWhere(
      (song) => song.reference.id == songId,
    );
    if (index < 0) throw const MusicFailure('这首歌已不在曲库');
    final song = snapshot.songs[index];
    final currentId =
        snapshot.currentIndex >= 0 &&
            snapshot.currentIndex < snapshot.queue.length
        ? snapshot.queue[snapshot.currentIndex]
        : null;
    final songs = [...snapshot.songs]..removeAt(index);
    final queue = snapshot.queue.where((id) => id != songId).toList();
    final nextIndex = currentId == null || currentId == songId
        ? (queue.isEmpty
              ? -1
              : snapshot.currentIndex.clamp(0, queue.length - 1).toInt())
        : queue.indexOf(currentId);
    final playlists = snapshot.playlists
        .map(
          (playlist) => playlist.songIds.contains(songId)
              ? playlist.copyWith(
                  songIds: playlist.songIds.where((id) => id != songId),
                )
              : playlist,
        )
        .toList();
    await _commit(
      LibrarySnapshot(
        songs: songs,
        queue: queue,
        currentIndex: nextIndex,
        position: currentId == songId ? Duration.zero : snapshot.position,
        repeat: snapshot.repeat,
        playlists: playlists,
        activePlaylistId: snapshot.activePlaylistId,
      ),
    );
    _recent = _recent.where((entry) => entry.songId != songId).toList();
    String? warning;
    try {
      await _writeRecent();
    } on MusicFailure catch (error) {
      warning = error.message;
    }
    final targets = <File>[
      fileFor(song),
      if (song.coverFileName != null)
        File(paths.join(_covers.path, song.coverFileName!)),
    ];
    for (final target in targets) {
      try {
        if (await target.exists()) await target.delete();
      } on FileSystemException {
        warning ??= '已从曲库移除，但本机副本没有删干净，可以在文件管理器里清理';
      }
    }
    return warning;
  });

  /// 保存这首歌的歌词偏移；正数表示歌词整体延后，负数表示提前。
  /// 超出 ±30 秒按边界保存，界面与索引都不会出现不可达的值。
  Future<LocalSong> updateLyricsOffset(String songId, Duration offset) =>
      _exclusive(() async {
        _requireOpen();
        final index = snapshot.songs.indexWhere(
          (song) => song.reference.id == songId,
        );
        if (index < 0) throw const MusicFailure('这首歌已不在曲库');
        final current = snapshot.songs[index];
        final updated = current.withLyricsOffset(offset);
        // 没变化就不重写索引，避免无谓的落盘。
        if (updated.lyricsOffset == current.lyricsOffset) return updated;
        await _commit(
          snapshot.copyWith(songs: [...snapshot.songs]..[index] = updated),
        );
        return updated;
      });

  bool isFavorite(String songId) =>
      playlistById(_favoritesId)?.songIds.contains(songId) ?? false;

  /// 收藏使用现有歌单关系，备份可按同一规则合并歌曲身份。
  Future<void> setFavorite(String songId, bool favorite) =>
      _exclusive(() async {
        _requireOpen();
        if (!snapshot.songs.any((song) => song.reference.id == songId)) {
          throw const MusicFailure('这首歌已不在曲库');
        }
        if (isFavorite(songId) == favorite) return;
        final current = playlistById(_favoritesId);
        final songIds = {...?current?.songIds};
        if (favorite) {
          songIds.add(songId);
        } else {
          songIds.remove(songId);
        }
        await _commit(
          snapshot.copyWith(
            playlists: [
              for (final playlist in snapshot.playlists)
                if (playlist.id != _favoritesId) playlist,
              MusicPlaylist(id: _favoritesId, name: '收藏', songIds: songIds),
            ],
          ),
        );
      });

  Future<void> importLyrics(String songId, File source) => _exclusive(() async {
    if (await source.length() > 2 * 1024 * 1024) {
      throw const MusicFailure('歌词文件超过 2 MB，请选择较小的文件');
    }
    String text;
    try {
      text = await source.readAsString();
    } on FormatException {
      throw const MusicFailure('歌词需要 UTF-8 编码，请转换后重新选择');
    }
    if (Lyrics.parse(text).lines.isEmpty) {
      throw const MusicFailure('歌词内容是空的，原歌词保持不变');
    }
    if (!snapshot.songs.any((song) => song.reference.id == songId)) {
      throw const MusicFailure('对应歌曲已不存在');
    }
    await _commit(
      snapshot.copyWith(
        songs: snapshot.songs.map(
          (song) => song.reference.id == songId ? song.withLyrics(text) : song,
        ),
      ),
    );
  });
}
