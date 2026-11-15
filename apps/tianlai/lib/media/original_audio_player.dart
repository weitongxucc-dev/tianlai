import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tianlai_music/tianlai_music.dart';

import '../ui/app_theme.dart';
import 'recording_store.dart';
import 'audio_stop_recovery.dart';
import 'original_audio_device.dart';

class OriginalAudioPlayer extends StatefulWidget {
  const OriginalAudioPlayer({
    super.key,
    required this.recording,
    this.player,
    this.pauseMusic,
  });
  final RecordingDraft recording;
  final OriginalAudioDevice? player;
  final Future<MusicRecordingPause> Function()? pauseMusic;
  static _OriginalAudioPlayerState? _active;
  static Future<void> stopActive() async => _active?._stop(resume: false);
  @override
  State<OriginalAudioPlayer> createState() => _OriginalAudioPlayerState();
}

class _OriginalAudioPlayerState extends State<OriginalAudioPlayer> {
  late final _player = widget.player ?? AndroidOriginalAudioDevice();
  MusicRecordingPause? _music;
  StreamSubscription<OriginalAudioStatus>? _subscription;
  bool _busy = false;
  bool _playing = false;
  String? _error;
  int _index = 0;
  int _positionMs = 0;
  bool _disposed = false;
  bool _stopUnconfirmed = false;
  bool _stopping = false;
  bool _playerClosed = false;
  int _generation = 0;
  Future<void>? _stopOperation;
  Future<void>? _closeOperation;
  Future<void>? _releaseOperation;

  @override
  void initState() {
    super.initState();
    _subscription = _player.states.listen((state) {
      if (!_disposed && mounted) {
        setState(() {
          _playing = state.playing;
          _index = state.index;
          _positionMs = state.positionMs;
        });
      }
      if (state.state == 'error') {
        _retainUntilStopped(state.message ?? '原音服务无法确认播放状态');
      }
      if ((state.state == 'completed' || state.state == 'paused') &&
          !state.playing &&
          _music != null &&
          !_busy &&
          !_stopping &&
          !_stopUnconfirmed) {
        unawaited(
          _stop(resume: state.state == 'completed').catchError((Object error) {
            if (mounted) setState(() => _error = '$error');
          }),
        );
      }
    }, onError: (Object error) => _retainUntilStopped(error));
  }

  void _retainUntilStopped(Object error) {
    _stopUnconfirmed = true;
    final reason = '原音停止未确认：$error。音频可能仍在播放，音乐保持暂停。';
    _error = reason;
    if (_music != null) {
      OriginalAudioPlayer._active = this;
      AudioStopRecovery.block(this, reason, () => _stop(resume: false));
    }
    if (mounted) setState(() {});
  }

  Future<void> _release({required bool resume}) =>
      _releaseOperation ??= _performRelease(resume: resume).whenComplete(() {
        _releaseOperation = null;
      });

  Future<void> _performRelease({required bool resume}) async {
    final lease = _music;
    await lease?.release(resumeIfUnchanged: resume);
    if (identical(_music, lease)) _music = null;
    _stopUnconfirmed = false;
    if (OriginalAudioPlayer._active == this) OriginalAudioPlayer._active = null;
    AudioStopRecovery.clear(this);
  }

  Future<void> _closePlayer() =>
      _closeOperation ??= _disposeAndRelease().whenComplete(() {
        _closeOperation = null;
      });

  Future<void> _disposeAndRelease() async {
    if (!_playerClosed) {
      await _player.dispose();
      _playerClosed = true;
    }
    await _release(resume: false);
  }

  Future<void> _stop({required bool resume}) {
    _generation++;
    return _stopOperation ??= _performStop(resume: resume).whenComplete(() {
      _stopOperation = null;
      _stopping = false;
    });
  }

  Future<void> _performStop({required bool resume}) async {
    _stopping = true;
    try {
      if (_disposed) {
        await _closePlayer();
      } else {
        await _player.pause();
        if (_disposed) {
          await _closePlayer();
        } else {
          await _release(resume: resume && !_stopUnconfirmed);
        }
      }
    } catch (error) {
      _retainUntilStopped(error);
      rethrow;
    }
  }

  Future<void> _playFailed(Object error) async {
    try {
      await _stop(resume: false);
      if (mounted) setState(() => _error = '原音播放失败：$error');
    } catch (stopError) {
      _retainUntilStopped('播放失败：$error；停止也未确认：$stopError');
    }
  }

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pending = AudioStopRecovery.pending.value;
      if (pending != null && !identical(pending.owner, this)) {
        throw StateError('请先确认停止当前音频，再回听原音。');
      }
      if (_playing || _stopUnconfirmed) {
        await _stop(resume: true);
      } else {
        await OriginalAudioPlayer.stopActive();
        final generation = ++_generation;
        OriginalAudioPlayer._active = this;
        _music = await (widget.pauseMusic ?? pauseMusicForRecording)();
        if (_disposed || generation != _generation) {
          await _release(resume: false);
          return;
        }
        try {
          await _player.load(
            widget.recording.segments.map((item) => item.path).toList(),
          );
          if (_disposed || generation != _generation) return;
          await _player.play();
        } catch (error) {
          await _playFailed(error);
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = '原音播放失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _subscription?.cancel();
    unawaited(_closePlayer().catchError(_retainUntilStopped));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              key: ValueKey('play-original-${widget.recording.id}'),
              onPressed: _busy ? null : _toggle,
              tooltip: _stopUnconfirmed
                  ? '确认停止原音'
                  : (_playing ? '暂停原音' : '回听原音'),
              icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '原始录音',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${audioTime(widget.recording.durationMs)} · ${widget.recording.segments.length} 个有序片段 · 本机原音',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_playing)
          Text(
            '片段 ${_index + 1} · ${audioTime(_positionMs)}',
            style: TextStyle(color: context.tianlai.accentText),
          ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
  );
}

String audioTime(int milliseconds) {
  final seconds = milliseconds ~/ 1000;
  final hours = seconds ~/ 3600;
  final minutes = (seconds ~/ 60 % 60).toString().padLeft(2, '0');
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$remainder' : '$minutes:$remainder';
}

class EntryOriginalAudio extends StatefulWidget {
  const EntryOriginalAudio({
    super.key,
    required this.store,
    required this.entryId,
  });
  final RecordingStore store;
  final String entryId;
  @override
  State<EntryOriginalAudio> createState() => _EntryOriginalAudioState();
}

class _EntryOriginalAudioState extends State<EntryOriginalAudio> {
  late final _recordings = widget.store.forEntry(widget.entryId);
  @override
  Widget build(BuildContext context) => FutureBuilder<List<RecordingDraft>>(
    future: _recordings,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Text('原音读取失败：${snapshot.error}');
      return Column(
        children: [
          for (final item in snapshot.data ?? <RecordingDraft>[])
            OriginalAudioPlayer(key: ValueKey(item.id), recording: item),
        ],
      );
    },
  );
}
