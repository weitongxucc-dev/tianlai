import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as paths;

import 'listening_history.dart';
import 'music_library.dart';
import 'playback.dart';
import 'song.dart';

MusicSession? _session;
Future<MusicSession>? _opening;

Future<MusicSession> openMusicSession(Directory storageDirectory) {
  final existing = _session;
  if (existing != null &&
      paths.normalize(existing.library.directory.parent.path) !=
          paths.normalize(storageDirectory.path)) {
    throw StateError(
      'Music playback already belongs to another storage directory',
    );
  }
  return _opening ??= () async {
    final session = MusicSession(MusicLibrary(storageDirectory), musicPlayback);
    _session = session;
    try {
      await session.open();
      return session;
    } catch (_) {
      _session = null;
      _opening = null;
      session.dispose();
      rethrow;
    }
  }();
}

Future<T> withMusicArchiveAccess<T>(
  Directory directory,
  Future<T> Function() work, {
  bool restore = false,
}) async {
  final session = _opening == null ? null : await _opening;
  if (session == null ||
      !paths.equals(session.library.directory.parent.path, directory.path)) {
    return work();
  }
  if (session.busy || session.importing) {
    throw const MusicFailure('曲库正在写入，请在当前操作结束后重试。');
  }
  session.busy = true;
  try {
    final result = await session.library.withArchiveAccess(
      work,
      reload: restore,
    );
    if (restore &&
        session._queue.join(',') != session.library.snapshot.queue.join(',')) {
      session._queue = session.library.snapshot.queue.toList();
      session._playbackDirty = true;
    }
    return result;
  } finally {
    session.busy = false;
    session._announceArchiveChange();
  }
}

class MusicSession extends ChangeNotifier with WidgetsBindingObserver {
  MusicSession(this.library, this.playback, {AudioProbe? probe})
    : probe = probe ?? probeAudio;

  void _announceArchiveChange() {
    if (!_disposed) notifyListeners();
  }

  final MusicLibrary library;
  final PlaybackPort playback;
  final AudioProbe probe;
  final _listeningMeter = ListeningMeter();
  bool _seeking = false;
  List<String> _queue = [];
  Timer? _checkpoint;
  Timer? _saveSoon;
  bool ready = false;
  bool busy = false;
  bool importing = false;
  int importDone = 0;
  int importTotal = 0;
  List<ImportOutcome> _lastImport = const [];
  Timer? _messageTimer;
  String? _message;

  /// 成功提示只停留几秒，不长期占住播放页与曲库页的版面。
  String? get message => _message;
  set message(String? value) {
    _message = value;
    _messageTimer?.cancel();
    if (value == null) return;
    _messageTimer = Timer(const Duration(seconds: 4), () {
      if (_disposed || _message != value) return;
      _message = null;
      notifyListeners();
    });
  }

  String? failure;
  String? _lastSaved;
  int _previousIndex = -1;
  bool _previousPlaying = false;
  bool _previousRepeat = false;
  bool _disposed = false;
  bool _playbackDirty = false;
  bool _remembering = false;

  List<LocalSong> get songs => library.snapshot.songs;
  List<MusicPlaylist> get playlists => library.playlists;

  /// 用户创建的歌单；内置「全部歌曲」只作为曲库索引，不显示为普通歌单。
  List<MusicPlaylist> get customPlaylists => library.customPlaylists;

  MusicPlaylist? playlistById(String id) => library.playlistById(id);

  /// 最近播放，已与曲库匹配。
  List<LocalSong> get recentSongs => library.recentSongs;

  /// 最近播放读写异常时的可见说明，不阻塞曲库。
  String? get recentFailure => library.recentFailure;

  /// 上一次批量导入的逐条结果；关掉面板前一直可见。
  List<ImportOutcome> get lastImport => List.unmodifiable(_lastImport);

  void clearImportReport() {
    if (_lastImport.isEmpty) return;
    _lastImport = const [];
    notifyListeners();
  }

  /// 文件选择器返回了没有本机路径的条目：逐条记入导入结果，不冒充成功。
  void addImportRejections(Iterable<String> names, String reason) {
    final rejected = names.where((name) => name.trim().isNotEmpty).toList();
    if (rejected.isEmpty) return;
    _lastImport = [
      ..._lastImport,
      for (final name in rejected) ImportOutcome.failed(name, reason),
    ];
    final failed = _lastImport.where((outcome) => !outcome.ok).length;
    if (message != null && !message!.contains('失败')) {
      message = '$message · 失败 $failed 首';
    } else {
      message = '失败 $failed 首';
    }
    notifyListeners();
  }

  String get activePlaylistId => library.snapshot.activePlaylistId;
  List<LocalSong> get queueSongs => _queue
      .map((id) => songs.firstWhere((song) => song.reference.id == id))
      .toList();
  LocalSong? get current =>
      playback.index >= 0 && playback.index < _queue.length
      ? songs.firstWhere((song) => song.reference.id == _queue[playback.index])
      : null;

  Future<void> open() async {
    await library.open();
    final saved = library.snapshot;
    _queue = saved.queue.toList();
    await playback.load(
      queueSongs
          .map((song) => PlaybackTrack(song, library.fileFor(song)))
          .toList(),
      saved.currentIndex,
      saved.position,
      saved.repeat,
      library.verify,
    );
    ready = true;
    if (library.playlistFailure case final warning?) failure = warning;
    _previousIndex = playback.index;
    _previousPlaying = playback.playing;
    _previousRepeat = playback.repeat;
    playback.changes.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    _checkpoint = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!busy) unawaited(checkpoint());
    });
    message ??= library.recentFailure;
    notifyListeners();
  }

  Future<void> _rememberPlayed() async {
    if (_remembering) return;
    final song = current;
    if (song == null) return;
    _remembering = true;
    try {
      await library.recordPlayed(song.reference.id);
    } on MusicFailure catch (error) {
      message = error.message;
    } on FileSystemException catch (error) {
      message = '最近播放未保存：${error.message}';
    } finally {
      _remembering = false;
    }
    if (!_disposed) notifyListeners();
  }

  void _sampleListening() {
    final at = DateTime.now();
    final handler = playback;
    final duration = _listeningMeter.sample(
      at: at,
      songId: current?.reference.id,
      position: playback.position,
      advancing: playback.playing,
      valid:
          !_playbackDirty &&
          !_seeking &&
          !(handler is MusicAudioHandler && handler.seeking) &&
          !playback.loading &&
          playback.error == null,
    );
    library.addListening(at, duration);
  }

  void _changed() {
    if (_disposed) return;
    _sampleListening();
    // 开始播放时才记入最近播放；单纯切歌不播放不算听过。
    if (playback.playing &&
        (playback.index != _previousIndex || !_previousPlaying)) {
      unawaited(_rememberPlayed());
    }
    if (playback.index != _previousIndex ||
        playback.playing != _previousPlaying ||
        playback.repeat != _previousRepeat) {
      _previousIndex = playback.index;
      _previousPlaying = playback.playing;
      _previousRepeat = playback.repeat;
      _saveSoon?.cancel();
      _saveSoon = Timer(const Duration(milliseconds: 250), () {
        if (!busy) unawaited(checkpoint());
      });
    }
    notifyListeners();
  }

  Future<void> _saveListening() async {
    final previousFailure = library.listeningFailure;
    await library.saveListening();
    if (!_disposed && previousFailure != library.listeningFailure) {
      notifyListeners();
    }
  }

  Future<void> checkpoint() async {
    if (!ready || _disposed) return;
    _sampleListening();
    unawaited(_saveListening());
    if (importing || _playbackDirty) return;
    final queue = _queue.toList();
    final index = playback.index;
    final position = playback.position;
    final repeat = playback.repeat;
    final key = '${queue.join(',')}|$index|${position.inMilliseconds}|$repeat';
    if (key == _lastSaved) return;
    try {
      await library.saveTransport(
        queue: queue,
        currentIndex: index,
        position: position,
        repeat: repeat,
      );
      _lastSaved = key;
    } on FileSystemException catch (error) {
      failure = '播放进度未保存：${error.message}';
      if (!_disposed) notifyListeners();
    } on MusicFailure catch (error) {
      failure = error.message;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> run(
    Future<void> Function() action, {
    bool importOperation = false,
  }) async {
    if (busy || (importOperation && importing)) return;
    if (importOperation) {
      importing = true;
    } else {
      busy = true;
    }
    failure = null;
    message = null;
    notifyListeners();
    try {
      await action();
    } on MusicFailure catch (error) {
      failure = error.message;
    } on FileSystemException catch (error) {
      failure = '无法访问文件，请重新选择或检查存储空间：${error.message}';
    } on PlatformException catch (error) {
      failure = '音频服务不可用：${error.message ?? error.code}';
    } finally {
      if (importOperation) {
        importing = false;
        await checkpoint();
      } else {
        busy = false;
      }
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> importFiles(List<File> files) => run(() async {
    final outcomes = <ImportOutcome>[];
    var added = 0;
    var duplicate = 0;
    var repaired = 0;
    importTotal = files.length;
    importDone = 0;
    notifyListeners();
    for (var index = 0; index < files.length; index++) {
      final file = files[index];
      final name = paths.basename(file.path);
      message = '正在校验并导入 ${index + 1}/${files.length}';
      notifyListeners();
      try {
        final result = await library.importFile(file, probe: probe);
        switch (result.disposition) {
          case ImportDisposition.added:
            added++;
            outcomes.add(ImportOutcome.ok(name, result.song));
            final nextQueue = library.snapshot.queue;
            if (nextQueue.contains(result.song.reference.id) &&
                !_queue.contains(result.song.reference.id)) {
              _queue = [..._queue, result.song.reference.id];
              if (!_playbackDirty) {
                await playback.append([
                  PlaybackTrack(result.song, library.fileFor(result.song)),
                ]);
              }
            }
          case ImportDisposition.duplicate:
            duplicate++;
            outcomes.add(ImportOutcome.duplicate(name, result.song));
          case ImportDisposition.repaired:
            repaired++;
            outcomes.add(ImportOutcome.ok(name, result.song));
        }
      } on MusicFailure catch (error) {
        outcomes.add(ImportOutcome.failed(name, error.message));
      } on FileSystemException catch (error) {
        outcomes.add(ImportOutcome.failed(name, describeIoFailure(error)));
      } on PlatformException {
        _playbackDirty = true;
        outcomes.add(
          ImportOutcome.failed(name, '已保存在本机，但播放队列没有更新；点击这首歌可以重新加载'),
        );
      }
      importDone = index + 1;
      notifyListeners();
    }
    final failed = outcomes.where((outcome) => !outcome.ok).length;
    _lastImport = outcomes;
    message =
        '已保存在本机 $added 首 · 重复 $duplicate 首 · 修复 $repaired 首'
        '${failed > 0 ? ' · 失败 $failed 首' : ''}';
    // 逐条原因由导入结果面板展示，不再把长文本挤进状态行。
    failure = null;
  }, importOperation: true);

  /// 删除曲库记录与 App 私有副本；不碰用户选择的源文件。
  /// 返回非空字符串表示私有副本没有删干净。
  Future<String?> removeSong(LocalSong song) async {
    String? warning;
    await run(() async {
      warning = await library.removeSong(song.reference.id);
      _queue = library.snapshot.queue.toList();
      await playback.load(
        queueSongs
            .map((value) => PlaybackTrack(value, library.fileFor(value)))
            .toList(),
        library.snapshot.currentIndex,
        library.snapshot.position,
        library.snapshot.repeat,
        library.verify,
      );
      await checkpoint();
      message = '已从曲库移除《${song.reference.title}》；手机里的原文件没有动';
    });
    return warning;
  }

  /// 只改曲库元数据，不写回音频文件。
  Future<void> updateMetadata(
    String songId, {
    String? title,
    String? artist,
    String? album,
  }) => run(() async {
    final updated = await library.updateMetadata(
      songId,
      title: title,
      artist: artist,
      album: album,
    );
    final wasPlaying = playback.playing;
    final index = playback.index;
    final position = playback.position;
    await playback.load(
      queueSongs
          .map((value) => PlaybackTrack(value, library.fileFor(value)))
          .toList(),
      index,
      position,
      playback.repeat,
      library.verify,
    );
    if (wasPlaying) await playback.play();
    await checkpoint();
    message = '歌曲信息已保存：${updated.reference.title}';
  });

  Future<void> select(int index, {bool play = false}) => run(() async {
    if (index < 0 || index >= _queue.length) return;
    if (_playbackDirty) {
      final targetQueue = _queue.toList();
      await playback.load(
        queueSongs
            .map((song) => PlaybackTrack(song, library.fileFor(song)))
            .toList(),
        index,
        Duration.zero,
        library.snapshot.repeat,
        library.verify,
      );
      _playbackDirty = targetQueue.join(',') != _queue.join(',');
    } else {
      await playback.select(index);
    }
    if (play && playback.error == null) await playback.play();
    await checkpoint();
  });

  Future<void> reorderQueue(int oldIndex, int newIndex) => run(() async {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex < 0 || newIndex > _queue.length) return;
    if (oldIndex < newIndex) newIndex--;
    if (oldIndex == newIndex) return;
    final currentId = current?.reference.id;
    final wasPlaying = playback.playing;
    final position = playback.position;
    final next = _queue.toList();
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    _queue = next;
    final nextIndex = currentId == null ? -1 : _queue.indexOf(currentId);
    await playback.load(
      queueSongs
          .map((song) => PlaybackTrack(song, library.fileFor(song)))
          .toList(),
      nextIndex,
      position,
      playback.repeat,
      library.verify,
    );
    if (wasPlaying && nextIndex >= 0) await playback.play();
    await checkpoint();
  });

  Future<void> removeFromQueue(int queueIndex) => run(() async {
    if (queueIndex < 0 || queueIndex >= _queue.length) return;
    final currentId = current?.reference.id;
    final wasPlaying = playback.playing;
    final removedCurrent = _queue[queueIndex] == currentId;
    final position = removedCurrent ? Duration.zero : playback.position;
    final next = _queue.toList()..removeAt(queueIndex);
    _queue = next;
    final nextIndex = _queue.isEmpty
        ? -1
        : currentId != null && _queue.contains(currentId)
        ? _queue.indexOf(currentId)
        : queueIndex.clamp(0, _queue.length - 1);
    await playback.load(
      queueSongs
          .map((song) => PlaybackTrack(song, library.fileFor(song)))
          .toList(),
      nextIndex,
      position,
      playback.repeat,
      library.verify,
    );
    if (wasPlaying && nextIndex >= 0) await playback.play();
    await checkpoint();
  });

  Future<void> clearQueue() => run(() async {
    if (_queue.isEmpty) return;
    _queue = [];
    await playback.load(
      const <PlaybackTrack>[],
      -1,
      Duration.zero,
      playback.repeat,
      library.verify,
    );
    _playbackDirty = false;
    await checkpoint();
  });

  Future<void> seek(Duration position) => run(() async {
    _sampleListening();
    _seeking = true;
    _sampleListening();
    try {
      await playback.seek(position);
    } finally {
      _seeking = false;
    }
    await checkpoint();
  });

  Future<void> toggle() => run(() async {
    if (playback.playing) {
      await playback.pause();
    } else {
      await playback.play();
    }
    await checkpoint();
  });

  Future<void> setRepeat() => run(() async {
    await playback.setRepeat(!playback.repeat);
    await checkpoint();
  });

  Future<void> setFavorite(String songId, bool favorite) =>
      run(() => library.setFavorite(songId, favorite));

  Future<void> addLyrics(String songId, File file) => run(() async {
    await library.importLyrics(songId, file);
    message = '歌词已保存在本机';
  });

  /// 保存单首歌的歌词偏移；正数表示歌词延后，负数表示提前。
  Future<void> setLyricsOffset(String songId, Duration offset) => run(() async {
    await library.updateLyricsOffset(songId, offset);
  });

  /// 更换或移除封面；null 表示移除。
  Future<void> updateCover(String songId, File? file) => run(() async {
    final updated = await library.updateCover(songId, file);
    message = updated.coverFileName == null ? '已移除封面' : '封面已保存在本机';
  });

  /// 新建歌单；名称校验失败时返回 null，原因留在 [failure]。
  Future<MusicPlaylist?> createPlaylist(String name) async {
    MusicPlaylist? created;
    await run(() async {
      created = await library.createPlaylist(name);
      message = '歌单已创建';
    });
    return created;
  }

  Future<void> updatePlaylist(MusicPlaylist playlist) => run(() async {
    await library.savePlaylist(playlist);
    message = '歌单已保存';
  });

  Future<void> renamePlaylist(String id, String name) => run(() async {
    await library.renamePlaylist(id, name);
    message = '歌单已重命名';
  });

  Future<void> deletePlaylist(String id) => run(() async {
    await library.deletePlaylist(id);
    message = '歌单已删除，歌曲仍在曲库';
  });

  Future<void> addSongToPlaylist(String playlistId, String songId) =>
      run(() async {
        final playlist = await library.addSongToPlaylist(playlistId, songId);
        message = '已加入歌单《${playlist.name}》';
      });

  Future<void> removeSongFromPlaylist(String playlistId, String songId) =>
      run(() async {
        await library.removeSongFromPlaylist(playlistId, songId);
        message = '已移出歌单，歌曲仍在曲库';
      });

  Future<void> reorderPlaylist(String playlistId, int oldIndex, int newIndex) =>
      run(() async {
        await library.reorderPlaylist(playlistId, oldIndex, newIndex);
      });

  /// 整理已退出曲库的歌单引用，等待重定位的歌曲继续留在歌单里。
  Future<void> healPlaylist(String id) async {
    try {
      final changed = await library.healPlaylists(playlistId: id);
      if (_disposed) return;
      if (changed) message = '已自动移除失效歌曲';
      notifyListeners();
    } on MusicFailure catch (error) {
      if (_disposed) return;
      failure = error.message;
      notifyListeners();
    } on FileSystemException catch (error) {
      if (_disposed) return;
      failure = '无法检查歌单文件：${error.message}';
      notifyListeners();
    }
  }

  Future<void> selectPlaylist(
    String id, {
    bool play = false,
    int startIndex = 0,
  }) => run(() async {
    final playlist = library.playlistById(id);
    if (playlist == null) throw const MusicFailure('歌单不存在');
    final index = playlist.songIds.isEmpty
        ? -1
        : startIndex.clamp(0, playlist.songIds.length - 1);
    if (play && index >= 0) {
      final songId = playlist.songIds[index];
      await library.verify(
        songs.firstWhere((song) => song.reference.id == songId),
      );
    }
    await library.activatePlaylist(id);
    _queue = library.snapshot.queue.toList();
    await playback.load(
      queueSongs
          .map((song) => PlaybackTrack(song, library.fileFor(song)))
          .toList(),
      index,
      Duration.zero,
      library.snapshot.repeat,
      library.verify,
    );
    _playbackDirty = false;
    if (play && index >= 0) await playback.play();
    await checkpoint();
  });

  void inform(String text) {
    message = text;
    failure = null;
    notifyListeners();
  }

  void reportFailure(String text, {bool preserveMessage = false}) {
    failure = preserveMessage && failure != null ? '$failure\n$text' : text;
    if (!preserveMessage) message = null;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(checkpoint());
  }

  @override
  void dispose() {
    _disposed = true;
    _messageTimer?.cancel();
    _checkpoint?.cancel();
    _saveSoon?.cancel();
    playback.changes.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
