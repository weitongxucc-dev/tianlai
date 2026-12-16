import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'original_waveform.dart';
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
  late Future<List<double>> _peaks;
  int? _target;
  int? _preview;
  bool _disposed = false;

  int get _duration => widget.recording.durationMs;
  int get _elapsed =>
      (_preview ??
              _target ??
              (widget.recording.segments
                      .take(_index.clamp(0, widget.recording.segments.length))
                      .fold<int>(0, (sum, part) => sum + part.durationMs) +
                  _positionMs))
          .clamp(0, _duration);

  @override
  void didUpdateWidget(OriginalAudioPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(
      oldWidget.recording.segments.map((s) => s.digest).toList(),
      widget.recording.segments.map((s) => s.digest).toList(),
    )) {
      _peaks = compute(readOriginalPeaks, widget.recording.segments);
      _preview = null;
      _target = null;
    }
  }

  Future<void> _startAt(int generation) async {
    final parts = widget.recording.segments;
    var offset = _target ?? 0;
    var index = 0;
    while (index + 1 < parts.length && offset >= parts[index].durationMs) {
      offset -= parts[index++].durationMs;
    }
    await _player.load(
      parts.map((s) => s.path).toList(),
      index: _target == null ? null : index,
      positionMs: offset,
    );
    if (_disposed || generation != _generation) return;
    _target = null;
    await _player.play();
  }

  Future<void> _seek(int milliseconds) async {
    if (_busy || _stopping || _stopUnconfirmed || _duration <= 0) return;
    setState(() {
      _target = milliseconds.clamp(0, _duration - 1);
      _preview = null;
    });
    if (!_playing) return;
    final generation = ++_generation;
    setState(() => _busy = true);
    try {
      await _player.pause();
      if (_disposed || generation != _generation) return;
      await _startAt(generation);
    } catch (error) {
      if (!_disposed && generation == _generation) await _playFailed(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
    _peaks = compute(readOriginalPeaks, widget.recording.segments);
    _subscription = _player.states.listen((state) {
      if (!_disposed && mounted) {
        setState(() {
          _playing = state.playing;
          _index = state.index;
          _positionMs = state.positionMs;
        });
      }
      if (state.state == 'error') {
        _retainUntilStopped();
      }
      if ((state.state == 'completed' || state.state == 'paused') &&
          !state.playing &&
          _music != null &&
          !_busy &&
          !_stopping &&
          !_stopUnconfirmed) {
        unawaited(_stopWithNotice(resume: state.state == 'completed'));
      }
    }, onError: (Object _) => _retainUntilStopped());
  }

  void _retainUntilStopped() {
    _stopUnconfirmed = true;
    final reason = _music == null
        ? '原音可能还在播放。请确认停止。'
        : '原音可能还在播放，音乐会保持暂停。请确认停止。';
    _error = reason;
    if (_music != null) {
      OriginalAudioPlayer._active = this;
      AudioStopRecovery.block(
        this,
        reason,
        () => _stopWithNotice(resume: false),
      );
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
    final wasUnconfirmed = _stopUnconfirmed;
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
      if (mounted && wasUnconfirmed) setState(() => _error = null);
    } catch (_) {
      _retainUntilStopped();
      rethrow;
    }
  }

  Future<void> _stopWithNotice({required bool resume}) async {
    try {
      await _stop(resume: resume);
    } catch (_) {
      // _performStop has already kept playback blocked and published the retry.
    }
  }

  Future<void> _playFailed(Object error) async {
    await _stopWithNotice(resume: false);
    if (!mounted || _stopUnconfirmed) return;
    final missing =
        error is PlatformException &&
        error.code == 'original_audio' &&
        error.message == '原音文件无效或缺失';
    setState(
      () => _error = missing ? '本机找不到可播放的原音。请恢复原件后重试。' : '这段原音暂时播不了。请再试一次。',
    );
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
        setState(() => _error = '请先确认停止当前音频，再回听原音。');
        return;
      }
      if (_playing || _stopUnconfirmed) {
        await _stopWithNotice(resume: true);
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
          await _startAt(generation);
        } catch (error) {
          await _playFailed(error);
        }
      }
    } catch (_) {
      if (!mounted || _stopUnconfirmed) return;
      setState(
        () => _error = AudioStopRecovery.pending.value == null
            ? '这段原音暂时播不了。请再试一次。'
            : '请先确认停止当前音频，再回听原音。',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _subscription?.cancel();
    unawaited(_closePlayer().catchError((Object _) => _retainUntilStopped()));
    super.dispose();
  }

  Future<void> _chooseSegment(List<int> starts, int current) async {
    final recording = widget.recording;
    final index = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .65,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 20, right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '原音片段',
                        style: Theme.of(sheet).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(sheet),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: starts.length,
                  itemBuilder: (context, i) {
                    final end = starts[i] + recording.segments[i].durationMs;
                    return ListTile(
                      key: ValueKey('original-part-$i'),
                      selected: i == current,
                      enabled: starts[i] < end,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      leading: Icon(
                        i == current
                            ? Icons.graphic_eq_rounded
                            : Icons.multitrack_audio_rounded,
                      ),
                      title: Text('第 ${i + 1} 段'),
                      subtitle: Text(
                        '${audioTime(starts[i])} – ${audioTime(end)}',
                        style: numerals(
                          Theme.of(context).textTheme.bodyMedium!,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.pop(sheet, i),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted ||
        index == null ||
        recording.id != widget.recording.id ||
        !listEquals(recording.segments, widget.recording.segments)) {
      return;
    }
    await _seek(starts[index]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    final text = Theme.of(context).textTheme;
    final elapsed = _elapsed;
    final seekable = _duration > 0 && !_busy && !_stopUnconfirmed;
    final segments = widget.recording.segments;
    final starts = <int>[0];
    var cursor = 0;
    final divisions = <double>[];
    if (_duration > 0) {
      for (final part in segments.take(segments.length - 1)) {
        cursor += part.durationMs;
        starts.add(cursor);
        divisions.add(cursor / _duration);
      }
    }
    final part = starts.lastIndexWhere((v) => elapsed >= v);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text('原始录音', style: text.titleLarge),
              if (segments.length > 1 && _duration > 0)
                TextButton.icon(
                  key: const Key('original-chapters'),
                  onPressed: seekable
                      ? () => _chooseSegment(starts, part)
                      : null,
                  icon: const Icon(Icons.segment_rounded, size: 18),
                  label: Text('第 ${part + 1} / ${segments.length} 段'),
                )
              else
                Text('${segments.length} 个片段', style: text.bodySmall),
            ],
          ),
          const SizedBox(height: 4),
          FutureBuilder<List<double>>(
            future: _peaks,
            builder: (context, snapshot) => OriginalWaveform(
              peaks: snapshot.data ?? const [],
              boundaries: divisions,
              position: _duration == 0 ? 0 : elapsed / _duration,
              label: '${audioTime(elapsed)}，共 ${audioTime(_duration)}',
              onPreview: (value) => setState(
                () => _preview = value == null
                    ? null
                    : (value * _duration).round(),
              ),
              onSeek: seekable
                  ? (value) => _seek((value * _duration).round())
                  : null,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              Text(
                audioTime(elapsed),
                style: numerals(
                  text.titleLarge!,
                ).copyWith(color: colors.accentText),
              ),
              if (_preview != null || _target != null)
                Text(_preview != null ? '松手定位' : '已选起点', style: text.bodySmall),
              Text(
                audioTime(_duration),
                style: numerals(text.bodyMedium!).copyWith(color: colors.muted),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 20,
            children: [
              IconButton(
                tooltip: '后退 5 秒',
                onPressed: seekable && elapsed > 0
                    ? () => _seek(elapsed - 5000)
                    : null,
                icon: const Icon(Icons.replay_5_rounded, size: 27),
              ),
              IconButton.filled(
                key: ValueKey('play-original-${widget.recording.id}'),
                onPressed: _busy || (segments.isEmpty && !_stopUnconfirmed)
                    ? null
                    : _toggle,
                tooltip: _stopUnconfirmed
                    ? '确认停止原音'
                    : (_playing ? '暂停原音' : '回听原音'),
                iconSize: 32,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(56),
                  backgroundColor: colors.accent,
                  foregroundColor: colors.onAccent,
                ),
                icon: AnimatedSwitcher(
                  duration: tianlaiMotionDuration(context),
                  child: Icon(
                    _stopUnconfirmed
                        ? Icons.stop_rounded
                        : _playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    key: ValueKey((_playing, _stopUnconfirmed)),
                  ),
                ),
              ),
              IconButton(
                tooltip: '前进 5 秒',
                onPressed: seekable && elapsed < _duration - 1
                    ? () => _seek(elapsed + 5000)
                    : null,
                icon: const Icon(Icons.forward_5_rounded, size: 27),
              ),
            ],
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
  late Future<List<RecordingDraft>> _recordings = _read();
  Future<List<RecordingDraft>> _read() => widget.store.forEntry(widget.entryId);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RecordingDraft>>(
    future: _recordings,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.done &&
          snapshot.hasError) {
        return ListTile(
          title: const Text('暂时打不开这段原音。'),
          trailing: TextButton(
            onPressed: () => setState(() {
              _recordings = _read();
            }),
            child: const Text('重试'),
          ),
        );
      }
      return Column(
        children: [
          for (final item in snapshot.data ?? <RecordingDraft>[])
            OriginalAudioPlayer(key: ValueKey(item.id), recording: item),
        ],
      );
    },
  );
}
