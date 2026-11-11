import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'music_library.dart';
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

Future<void> initializeMusicPlayback() => _initialization ??= _initialize();

Future<void> _initialize() async {
  _handler = await AudioService.init<MusicAudioHandler>(
    builder: MusicAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'tianlai.music.playback',
      androidNotificationChannelName: '天籁音乐播放',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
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
  } on PlayerException catch (error) {
    throw MusicFailure('无法解码此音乐文件：${error.message ?? error.code}');
  } on TimeoutException {
    throw const MusicFailure('读取音频超时，文件未加入曲库');
  } finally {
    await probe.dispose();
  }
}

class MusicAudioHandler extends BaseAudioHandler
    with ChangeNotifier
    implements PlaybackPort {
  MusicAudioHandler() {
    _subscriptions.add(_player.playbackEventStream.listen((_) => _publish()));
    _subscriptions.add(_player.playerStateStream.listen((_) => _publish()));
    _subscriptions.add(_player.positionStream.listen((_) => notifyListeners()));
    _subscriptions.add(
      _player.currentIndexStream.listen((value) {
        if (value != null) _index = value;
        _publish();
      }),
    );
    _subscriptions.add(
      _player.errorStream.listen((error) {
        _failure('播放失败：${error.message ?? error.code}');
      }),
    );
  }

  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final List<PlaybackTrack> _tracks = [];
  Future<void> Function(LocalSong)? _verify;
  int _index = -1;
  bool _repeat = false;
  String? _error;

  @override
  Listenable get changes => this;
  @override
  int get index => _index;
  @override
  Duration get position => _player.position;
  @override
  Duration? get duration => _player.duration;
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
  ) async {
    await _player.pause();
    _tracks.clear();
    _tracks.addAll(tracks);
    _index = index;
    _verify = verify;
    _repeat = repeat;
    queue.add(_tracks.map(_media).toList());
    if (tracks.isNotEmpty) {
      await _player.setAudioSources(
        tracks.map(_source).toList(),
        initialIndex: index,
        initialPosition: position,
        preload: false,
      );
      await _player.seek(position, index: index);
      _index = index;
    }
    await _player.setLoopMode(repeat ? LoopMode.all : LoopMode.off);
    _publish();
  }

  @override
  Future<void> append(List<PlaybackTrack> tracks) async {
    final wasEmpty = _tracks.isEmpty;
    await _player.addAudioSources(tracks.map(_source).toList());
    _tracks.addAll(tracks);
    if (wasEmpty && _tracks.isNotEmpty) _index = 0;
    queue.add(_tracks.map(_media).toList());
    _publish();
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
    }
  }

  void _failure(String message) {
    _error = message;
    unawaited(_player.pause());
    _publish();
  }

  @override
  Future<void> play() => _guard(() async {
    if (_index < 0 || _index >= _tracks.length) return;
    await _verify!(_tracks[_index].song);
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero, index: _index);
    }
    unawaited(
      _player.play().catchError((Object error) {
        _failure('播放失败：$error');
      }),
    );
  });

  @override
  Future<void> pause() => _guard(_player.pause);

  @override
  Future<void> seek(Duration position) => _guard(() async {
    if (_index < 0) return;
    await _verify!(_tracks[_index].song);
    await _player.seek(position, index: _index);
  });

  @override
  Future<void> select(int index) => _guard(() async {
    if (index < 0 || index >= _tracks.length) return;
    await _verify!(_tracks[index].song);
    await _player.seek(Duration.zero, index: index);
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
  Future<void> setRepeat(bool repeat) => _guard(() async {
    await _player.setLoopMode(repeat ? LoopMode.all : LoopMode.off);
    _repeat = repeat;
  });

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      setRepeat(repeatMode == AudioServiceRepeatMode.all);

  @override
  Future<void> stop() async {
    await _player.stop();
    _publish();
  }

  Future<void> close() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _player.dispose();
    super.dispose();
  }

  void _publish() {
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
        errorMessage: _error,
      ),
    );
    notifyListeners();
  }
}
