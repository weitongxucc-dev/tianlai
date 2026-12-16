import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'music_library.dart';
import 'music_audio_focus.dart';
import 'recording_pause.dart';
import 'song.dart';

class PlaybackTrack {
  const PlaybackTrack(this.song, this.file);
  final LocalSong song;
  final File file;
}

abstract interface class PlaybackPort {
  Listenable get changes;
  int get index;
  Duration get position;
  Duration? get duration;
  bool get playing;
  bool get loading;
  bool get repeat;
  String? get error;
  Future<void> load(
    List<PlaybackTrack> tracks,
    int index,
    Duration position,
    bool repeat,
    Future<void> Function(LocalSong) verify,
  );
  Future<void> append(List<PlaybackTrack> tracks);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> select(int index);
  Future<void> setRepeat(bool repeat);
}

Future<void>? _initialization;
MusicAudioHandler? _handler;
bool _recordingRequested = false;

Future<MusicRecordingPause> pauseMusicForRecording() async {
  if (_recordingRequested) throw StateError('已有录音暂停请求尚未释放');
  _recordingRequested = true;
  try {
    final handler = _handler;
    final pause = handler == null ? null : await handler.pauseForRecording();
    return _PublicRecordingPause(pause);
  } catch (_) {
    _recordingRequested = false;
    rethrow;
  }
}

class _PublicRecordingPause implements MusicRecordingPause {
  _PublicRecordingPause(this.inner);
  final MusicRecordingPause? inner;
  Future<void>? _release;

  @override
  SongReference? get song => inner?.song;
  @override
  Duration? get position => inner?.position;

  @override
  Future<void> release({bool resumeIfUnchanged = true}) =>
      _release ??= _finish(resumeIfUnchanged);

  Future<void> _finish(bool resume) async {
    try {
      await inner?.release(resumeIfUnchanged: resume);
    } finally {
      _recordingRequested = false;
    }
  }
}

Future<void> initializeMusicPlayback() => _initialization ??= _initialize()
    .catchError((Object error, StackTrace stack) {
      _initialization = null;
      Error.throwWithStackTrace(error, stack);
    });

Future<void> _initialize() async {
  // Acquire the retryable session before registering the one-shot audio service.
  final focus = await SessionMusicAudioFocus.create();
  _handler ??= await AudioService.init<MusicAudioHandler>(
    builder: () => MusicAudioHandler.forSystem(audioFocus: Future.value(focus)),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'tianlai.music.playback',
      androidNotificationChannelName: '天籁音乐播放',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
  await _handler!.initializeAudioFocus();
}

PlaybackPort get musicPlayback {
  final handler = _handler;
  if (handler == null) {
    throw StateError(
      'App must await initializeMusicPlayback() before MusicScreen',
    );
  }
  return handler;
}

Future<Duration> probeAudio(File file) async {
  final probe = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
  );
  try {
    final duration = await probe
        .setFilePath(file.path)
        .timeout(const Duration(seconds: 20));
    if (duration == null || duration <= Duration.zero) {
      throw const MusicFailure('无法读取有效时长，文件损坏或编码不受支持');
    }
    return duration;
  } on PlayerException {
    throw const MusicFailure('无法播放这个文件，请换一份完整的音乐文件再试');
  } on TimeoutException {
    throw const MusicFailure('读取音频超时，文件未加入曲库');
  } finally {
    await probe.dispose();
  }
}

// 设备返回的信息可能包含原件路径。页面和系统通知只使用本地提示。
String? playbackErrorText(String? diagnostic) {
  if (diagnostic == null) return null;
  if (diagnostic.contains('暂停失败') || diagnostic.startsWith('音乐未能暂停')) {
    return '没能暂停音乐，请先手动暂停再试';
  }
  if (diagnostic.startsWith('录音期间')) {
    return '正在录音，结束后可以继续播放';
  }
  if (diagnostic.startsWith('系统未允许')) {
    return '现在无法播放，请等通话或其他声音结束后再试';
  }
  if (diagnostic.startsWith('歌曲文件已缺失') || diagnostic.startsWith('歌曲副本校验失败')) {
    return '歌曲文件已缺失或损坏，请到「音乐来源与导入」找回原文件后重试';
  }
  return '这次没能播放，请重试或换一首歌';
}

class MusicAudioHandler extends BaseAudioHandler
    with ChangeNotifier
    implements PlaybackPort {
  // 独立播放器保留内部事件供诊断；注册到系统的播放器同时负责通知文案。
  MusicAudioHandler.forSystem({required Future<MusicAudioFocus> audioFocus})
    : this(audioFocus: audioFocus, presentError: playbackErrorText);

  MusicAudioHandler({Future<MusicAudioFocus>? audioFocus, this.presentError})
    : _player = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      ),
      _focus = audioFocus ?? SessionMusicAudioFocus.create() {
    _focusReady = _connectFocus();
    _focusReady.ignore();
    _subscriptions.add(_player.playbackEventStream.listen((_) => _publish()));
    _subscriptions.add(
      _player.playerStateStream.listen((_) => _observePlayer()),
    );
    _subscriptions.add(_player.positionStream.listen((_) => notifyListeners()));
    _subscriptions.add(
      _player.currentIndexStream.listen((value) {
        if (value != null &&
            value >= 0 &&
            value < _tracks.length &&
            value != _index) {
          _intentChanged();
          _index = value;
        }
        _publish();
      }),
    );
    _subscriptions.add(
      _player.errorStream.listen((error) {
        _failure('播放失败：${error.message ?? error.code}');
      }),
    );
  }

  final AudioPlayer _player;
  final String? Function(String?)? presentError;
  final Future<MusicAudioFocus> _focus;
  late final Future<void> _focusReady;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final List<PlaybackTrack> _tracks = [];
  Future<void> Function(LocalSong)? _verify;
  int _index = -1;
  bool _repeat = false;
  bool _seeking = false;
  bool get seeking => _seeking;
  String? _error;
  Future<void> _commands = Future<void>.value();
  int _intentVersion = 0;
  // 切歌本身也会改变 _intentVersion。跨越切歌或重载时，单独核对其间
  // 是否收到耳机、系统或录音的暂停请求，不等待原生播放器回报。
  int _pauseVersion = 0;
  int get pauseVersion => _pauseVersion;
  bool _closed = false;
  bool _systemInterrupted = false;
  bool _pauseUncertain = false;
  // 暂停可能排在文件校验之后。收到指令就取消续播，不能等播放器回报暂停。
  bool _allowAutoResume = false;
  bool get _canResume => _allowAutoResume && playing;
  bool _musicFocusActive = false;
  int? _interruptedVersion;
  _RecordingPause? _recordingPause;

  Future<void> initializeAudioFocus() => _focusReady;

  Future<void> _connectFocus() async {
    final focus = await _focus;
    if (_closed) return;
    _subscriptions.add(focus.interruptions.listen(_interruption));
    _subscriptions.add(focus.becomingNoisy.listen((_) => unawaited(pause())));
  }

  void _intentChanged() {
    _intentVersion++;
    _interruptedVersion = null;
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final command = _commands.then((_) async {
      if (_closed) return;
      await action();
    });
    _commands = command.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return command;
  }

  Future<void> _control(Future<void> Function() action) {
    _intentChanged();
    return _enqueue(() => _guard(action));
  }

  void _interruption(AudioInterruptionEvent event) {
    if (event.begin) {
      _pauseVersion++;
      final shouldResume =
          _canResume &&
          _recordingPause == null &&
          event.type != AudioInterruptionType.unknown;
      _intentChanged();
      _systemInterrupted = true;
      if (shouldResume) _interruptedVersion = _intentVersion;
      unawaited(_enqueue(() => _guard(_pausePlayer)));
    } else {
      _systemInterrupted = false;
      final version = _interruptedVersion;
      _interruptedVersion = null;
      if (version != null && event.type != AudioInterruptionType.unknown) {
        unawaited(_enqueue(() => _guard(() => _playIfAllowed(version))));
      }
    }
  }

  void _observePlayer() {
    final pause = _recordingPause;
    if (_player.playing && pause != null && !pause.resuming) {
      _intentChanged();
      _failure('录音期间的播放请求已抑制，音乐保持暂停');
    }
    _publish();
  }

  Future<void> _pausePlayer() async {
    try {
      if (_pauseUncertain) {
        await _player.stop().timeout(const Duration(seconds: 5));
      } else {
        await _player.pause().timeout(const Duration(seconds: 5));
      }
      if (_player.playing) {
        throw const MusicFailure('音乐未能暂停，不能开始录音');
      }
      _pauseUncertain = false;
    } catch (_) {
      _pauseUncertain = true;
      rethrow;
    }
  }

  Future<void> _releaseFocus() async {
    if (!await (await _focus).deactivate().timeout(
      const Duration(seconds: 5),
    )) {
      throw const MusicFailure('音乐音频焦点未释放');
    }
    _musicFocusActive = false;
  }

  Future<MusicRecordingPause> pauseForRecording() {
    if (_closed) return Future.error(StateError('音乐会话已关闭'));
    if (_recordingPause != null) {
      return Future.error(StateError('已有录音暂停对象尚未释放'));
    }
    final song = _index >= 0 && _index < _tracks.length
        ? _tracks[_index].song.reference
        : null;
    final wasPlaying = _canResume;
    _pauseVersion++;
    _intentChanged();
    final pause = _RecordingPause(
      this,
      song,
      song == null ? null : position,
      wasPlaying,
      _intentVersion,
    );
    _recordingPause = pause;
    return _enqueue(() async {
      await _focusReady;
      await _pausePlayer();
      await _releaseFocus();
      _publish();
    }).then<MusicRecordingPause>(
      (_) {
        if (_closed) throw StateError('音乐会话已关闭');
        return pause;
      },
      onError: (Object error, StackTrace stack) {
        if (identical(_recordingPause, pause)) _recordingPause = null;
        _intentChanged();
        _error = '录音前暂停失败：$error';
        _publish();
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  Future<void> _releaseRecording(_RecordingPause pause, bool resume) =>
      _enqueue(() async {
        if (!identical(_recordingPause, pause)) return;
        try {
          if (resume && pause.wasPlaying && pause.version == _intentVersion) {
            await _guard(() => _playIfAllowed(pause.version, releasing: pause));
          }
        } finally {
          if (identical(_recordingPause, pause)) _recordingPause = null;
          _publish();
        }
      });

  bool _canPlay(
    int version,
    _RecordingPause? releasing,
    bool allowInterrupted,
  ) =>
      !_closed &&
      (allowInterrupted || !_systemInterrupted) &&
      version == _intentVersion &&
      (_recordingPause == null ||
          (releasing != null && identical(_recordingPause, releasing)));

  Future<void> _playIfAllowed(
    int version, {
    _RecordingPause? releasing,
    bool allowInterrupted = false,
  }) async {
    if (!_canPlay(version, releasing, allowInterrupted) ||
        _index < 0 ||
        _index >= _tracks.length) {
      return;
    }
    await _verifyCurrent(_index);
    if (!_canPlay(version, releasing, allowInterrupted)) return;
    if (_pauseUncertain) await _pausePlayer();
    // just_audio 在未预载时执行 seek 会清空首次加载的起点。
    // 以静音期间最后选定的曲目和位置启动，避免重开后从第一首开头播放。
    if (_player.processingState == ProcessingState.idle &&
        (_index != 0 || position != Duration.zero)) {
      await _player.setAudioSources(
        _player.audioSources.toList(),
        initialIndex: _index,
        initialPosition: position,
        preload: false,
      );
    }
    await _focusReady;
    final focus = await _focus;
    if (!_canPlay(version, releasing, allowInterrupted)) return;
    if (!await focus.activate().timeout(const Duration(seconds: 5))) {
      _error = '系统未允许音乐取得音频焦点，音乐保持暂停';
      return;
    }
    _musicFocusActive = true;
    if (!_canPlay(version, releasing, allowInterrupted)) {
      await _releaseFocus();
      return;
    }
    if (_player.processingState == ProcessingState.completed) {
      await _seekPlayer(Duration.zero, _index);
      if (!_canPlay(version, releasing, allowInterrupted)) {
        await _releaseFocus();
        return;
      }
    }
    _systemInterrupted = false;
    _allowAutoResume = true;
    if (releasing != null) releasing.resuming = true;
    unawaited(
      _player.play().catchError((Object error) {
        if (!_closed && version == _intentVersion) _failure('播放失败：$error');
      }),
    );
  }

  @override
  Listenable get changes => this;
  @override
  int get index => _index;
  @override
  Duration get position => _index < 0 ? Duration.zero : _player.position;
  @override
  Duration? get duration => _index < 0 ? null : _player.duration;
  @override
  bool get playing =>
      _player.playing && _player.processingState != ProcessingState.completed;
  @override
  bool get loading => const {
    ProcessingState.loading,
    ProcessingState.buffering,
  }.contains(_player.processingState);
  @override
  bool get repeat => _repeat;
  @override
  String? get error => _error;

  MediaItem _media(PlaybackTrack track) => MediaItem(
    id: track.song.reference.id,
    title: track.song.reference.title,
    artist: track.song.reference.artist,
    duration: track.song.duration,
  );

  AudioSource _source(PlaybackTrack track) =>
      AudioSource.file(track.file.path, tag: _media(track));

  @override
  Future<void> load(
    List<PlaybackTrack> tracks,
    int index,
    Duration position,
    bool repeat,
    Future<void> Function(LocalSong) verify,
  ) {
    _allowAutoResume = false;
    _intentChanged();
    return _enqueue(() async {
      await _pausePlayer();
      _tracks.clear();
      _tracks.addAll(tracks);
      _index = index;
      _verify = verify;
      _repeat = repeat;
      _error = null;
      queue.add(_tracks.map(_media).toList());
      if (tracks.isNotEmpty) {
        await _player.setAudioSources(
          tracks.map(_source).toList(),
          initialIndex: index,
          initialPosition: position,
          preload: false,
        );
        await _seekPlayer(position, index);
        _index = index;
      } else {
        await _player.clearAudioSources();
      }
      await _player.setLoopMode(repeat ? LoopMode.all : LoopMode.off);
      _publish();
    });
  }

  @override
  Future<void> append(List<PlaybackTrack> tracks) {
    _intentChanged();
    return _enqueue(() async {
      final wasEmpty = _tracks.isEmpty;
      await _player.addAudioSources(tracks.map(_source).toList());
      _tracks.addAll(tracks);
      if (wasEmpty && _tracks.isNotEmpty) {
        _index = 0;
        await _seekPlayer(Duration.zero, _index);
      }
      queue.add(_tracks.map(_media).toList());
      _publish();
    });
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      _error = null;
      await action();
      _publish();
    } on MusicFailure catch (error) {
      _failure(error.message);
    } on PlayerException catch (error) {
      _failure('播放失败：${error.message ?? error.code}');
    } on PlayerInterruptedException {
      _failure('音频加载被中断，请重新选择歌曲');
    } on PlatformException catch (error) {
      _failure('音频服务失败：${error.message ?? error.code}');
    } on FileSystemException catch (error) {
      _failure('无法读取音乐文件：${error.message}');
    } on TimeoutException {
      _failure('音频操作超时，音乐保持暂停');
    }
  }

  void _failure(String message) {
    _pauseVersion++;
    _allowAutoResume = false;
    _intentChanged();
    _error = message;
    unawaited(
      _pausePlayer().catchError((Object error) {
        _error = '$message；暂停失败：$error';
        _publish();
      }),
    );
    _publish();
  }

  @override
  Future<void> play() {
    final recording = _recordingPause != null;
    _intentChanged();
    final version = _intentVersion;
    return _enqueue(
      () => _guard(() async {
        if (recording) {
          _error = '录音期间的播放请求已抑制，录音结束后请手动播放';
          await _pausePlayer();
          return;
        }
        await _playIfAllowed(version, allowInterrupted: true);
      }),
    );
  }

  @override
  Future<void> pause() {
    _pauseVersion++;
    _allowAutoResume = false;
    return _control(_pausePlayer);
  }

  Future<void> _seekPlayer(Duration position, int index) async {
    _seeking = true;
    notifyListeners();
    try {
      await _player.seek(position, index: index);
    } finally {
      _seeking = false;
      notifyListeners();
    }
  }

  Future<void> _verifyCurrent(int index) async {
    // 文件校验期间原生播放器可能已自动切歌，旧曲目的错误不能暂停新歌。
    try {
      await _verify!(_tracks[index].song);
    } on MusicFailure {
      if (index == _index) rethrow;
    } on FileSystemException {
      if (index == _index) rethrow;
    }
  }

  @override
  Future<void> seek(Duration position) => _control(() async {
    final index = _index;
    if (index < 0) return;
    await _verifyCurrent(index);
    if (index != _index) return;
    await _seekPlayer(position, index);
  });

  @override
  Future<void> select(int index) => _control(() async {
    if (index < 0 || index >= _tracks.length) return;
    await _verify!(_tracks[index].song);
    await _seekPlayer(Duration.zero, index);
    _index = index;
  });

  @override
  Future<void> skipToQueueItem(int index) => select(index);
  @override
  Future<void> skipToNext() =>
      select(_index + 1 < _tracks.length ? _index + 1 : (_repeat ? 0 : _index));
  @override
  Future<void> skipToPrevious() =>
      select(_index > 0 ? _index - 1 : (_repeat ? _tracks.length - 1 : _index));

  @override
  Future<void> fastForward() => seek(
    Duration(
      milliseconds: (position + const Duration(seconds: 10)).inMilliseconds
          .clamp(0, duration?.inMilliseconds ?? 1 << 31),
    ),
  );

  @override
  Future<void> rewind() => seek(
    Duration(
      milliseconds: (position - const Duration(seconds: 10)).inMilliseconds
          .clamp(0, 1 << 31),
    ),
  );

  @override
  Future<void> setRepeat(bool repeat) => _control(() async {
    await _player.setLoopMode(repeat ? LoopMode.all : LoopMode.off);
    _repeat = repeat;
  });

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      setRepeat(repeatMode == AudioServiceRepeatMode.all);

  @override
  Future<void> stop() {
    _pauseVersion++;
    _allowAutoResume = false;
    return _control(() async {
      await _player.stop();
      if (_musicFocusActive) await _releaseFocus();
      _publish();
    });
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _intentChanged();
    _recordingPause = null;
    await _commands;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    try {
      await _player.dispose();
    } finally {
      try {
        if (_musicFocusActive) await _releaseFocus();
      } finally {
        super.dispose();
      }
    }
  }

  void _publish() {
    if (_closed) return;
    final current = _index >= 0 && _index < _tracks.length
        ? _media(_tracks[_index])
        : null;
    mediaItem.add(current);
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: _error != null
            ? AudioProcessingState.error
            : switch (_player.processingState) {
                ProcessingState.idle => AudioProcessingState.idle,
                ProcessingState.loading => AudioProcessingState.loading,
                ProcessingState.buffering => AudioProcessingState.buffering,
                ProcessingState.ready => AudioProcessingState.ready,
                ProcessingState.completed => AudioProcessingState.completed,
              },
        playing: playing,
        updatePosition: position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: _index < 0 ? null : _index,
        repeatMode: _repeat
            ? AudioServiceRepeatMode.all
            : AudioServiceRepeatMode.none,
        errorCode: _error == null ? null : 1,
        errorMessage: presentError == null ? _error : presentError!(_error),
      ),
    );
    notifyListeners();
  }
}

class _RecordingPause implements MusicRecordingPause {
  _RecordingPause(
    this.owner,
    this.song,
    this.position,
    this.wasPlaying,
    this.version,
  );
  final MusicAudioHandler owner;
  @override
  final SongReference? song;
  @override
  final Duration? position;
  final bool wasPlaying;
  final int version;
  bool resuming = false;
  Future<void>? _release;

  @override
  Future<void> release({bool resumeIfUnchanged = true}) =>
      _release ??= owner._releaseRecording(this, resumeIfUnchanged);
}
