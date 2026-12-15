import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tianlai_music/tianlai_music.dart';

import '../media/original_audio_device.dart';
import '../voice/voice_service.dart';
import '../records/record_repository.dart';

typedef AgentVoiceSynthesizer = Future<Uint8List> Function(String text);
typedef AgentVoicePlayerFactory = AgentVoicePlayer Function();

abstract interface class AgentVoicePlayer {
  /// Completes when the audio ends or [stop] interrupts it.
  Future<void> play(Uint8List bytes);

  /// Releases this player, including when audio is still being prepared.
  Future<void> stop();
}

abstract interface class AgentLocalReader {
  Future<void> read(String text);
  Future<void> stop();
}

class AgentVoicePlayback extends ChangeNotifier {
  AgentVoicePlayback({
    required this.synthesize,
    required this.createPlayer,
    this.createReader,
  });

  final AgentLocalReader Function()? createReader;
  bool offerLocalReading = false;

  final AgentVoiceSynthesizer synthesize;
  final AgentVoicePlayerFactory createPlayer;

  String? activeMessageId;
  String? failedMessageId;
  String? failure;
  Future<void> Function()? _stopActive;
  Future<void> _releasing = Future.value();
  int _request = 0;

  Future<void> toggle(
    String messageId,
    String text, {
    bool localOnly = false,
  }) async {
    final wasActive = activeMessageId == messageId;
    final previous = stop();
    if (wasActive) {
      await previous;
      return;
    }
    final request = _request;
    activeMessageId = messageId;
    failedMessageId = null;
    failure = null;
    offerLocalReading = false;
    notifyListeners();
    var onDevice = localOnly;
    try {
      await previous;
      for (final chunk in _chunks(text.trim())) {
        if (request != _request) return;
        Uint8List? bytes;
        if (!onDevice) {
          try {
            bytes = await synthesize(chunk);
          } on VoiceNotConfigured {
            onDevice = true;
          }
        }
        if (request != _request) return;
        if (bytes == null) {
          if (createReader == null && !Platform.isAndroid) {
            throw const VoiceNotConfigured();
          }
          final reader = createReader?.call() ?? _OfflineReader();
          _stopActive = reader.stop;
          await reader.read(chunk);
          if (request != _request) return;
          await _releasePlayer();
          continue;
        }
        if (request != _request) return;
        final player = createPlayer();
        _stopActive = player.stop;
        await player.play(bytes);
        if (request != _request) return;
        await _releasePlayer();
      }
    } catch (error) {
      if (request == _request) {
        failedMessageId = messageId;
        offerLocalReading =
            !onDevice && (createReader != null || Platform.isAndroid);
        failure = onDevice ? '手机暂时无法离线朗读，可以先看文字。' : '这次没能朗读，稍后可以再试。';
      }
    } finally {
      if (request == _request) await stop();
    }
  }

  Future<void> stop() {
    _request++;
    final wasActive = activeMessageId != null;
    activeMessageId = null;
    final released = _releasePlayer();
    if (wasActive) notifyListeners();
    return released;
  }

  Future<void> _releasePlayer() {
    final player = _stopActive;
    _stopActive = null;
    if (player == null) return _releasing;
    return _releasing = _stopPlayer(player);
  }

  Future<void> _stopPlayer(Future<void> Function() stopPlayback) async {
    try {
      await stopPlayback();
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: '陪伴朗读'),
      );
    }
  }

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }

  // VoiceService accepts at most 2000 UTF-16 units per request. Prefer a
  // sentence boundary and preserve the original text across requests.
  static Iterable<String> _chunks(String text) sync* {
    const limit = 2000;
    final boundary = RegExp(r'[。！？.!?\n]');
    var start = 0;
    while (text.length - start > limit) {
      var end = start + limit;
      final next = text.codeUnitAt(end);
      if (next >= 0xDC00 && next <= 0xDFFF) end--;
      final split = text
          .substring(start + limit ~/ 2, end)
          .lastIndexOf(boundary);
      if (split >= 0) end = start + limit ~/ 2 + split + 1;
      yield text.substring(start, end);
      start = end;
    }
    if (start < text.length) yield text.substring(start);
  }
}

Future<Uint8List> synthesizeAgentReply(
  RecordRepository repository,
  String text,
) async {
  final voices = repository.voices;
  final config = await repository.aiConfig.read();
  final service = VoiceService(
    apiKey: config.minimaxApiKey,
    baseUrl: config.minimaxBaseUrl,
    model: config.minimaxTtsModel,
  );
  if (!service.configured) throw const VoiceNotConfigured();
  final stored = await voices.defaultSelection();
  final voice = standardVoices.firstWhere(
    (item) => item.selection == stored,
    orElse: () => standardVoices.first,
  );
  final tuning = await voices.tuning(voice.selection);
  return service.synthesize(
    text: text,
    voiceId: voice.id,
    speed: tuning.speed,
    pitch: tuning.pitch,
    pronunciation: await voices.pronunciation(voice.selection),
  );
}

class _OfflineReader implements AgentLocalReader {
  static const _speech = MethodChannel('app.yanzhen.tianlai/local_speech');
  MusicRecordingPause? _music;
  bool _stopped = false;

  @override
  Future<void> read(String text) async {
    final pause = await pauseMusicForRecording();
    if (_stopped) {
      await pause.release();
      return;
    }
    _music = pause;
    await _speech
        .invokeMethod<void>('readToEnd', text)
        .timeout(const Duration(minutes: 5));
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    try {
      if (_music != null) await _speech.invokeMethod<void>('stopReading');
    } finally {
      await _music?.release();
    }
  }
}

class AndroidAgentVoicePlayer implements AgentVoicePlayer {
  final _device = AndroidOriginalAudioDevice();
  final _finished = Completer<Object?>();
  StreamSubscription<OriginalAudioStatus>? _subscription;
  MusicRecordingPause? _music;
  Directory? _temporary;
  late final Future<void> _starting;
  Future<void>? _release;
  bool _stopped = false;
  bool _openedDevice = false;

  @override
  Future<void> play(Uint8List bytes) async {
    _starting = _start(bytes);
    await _starting;
    final error = await _finished.future;
    if (error != null) throw error;
  }

  Future<void> _start(Uint8List bytes) async {
    _temporary = await Directory.systemTemp.createTemp('tianlai-voice-');
    if (_stopped) return;
    final file = File('${_temporary!.path}/reply.mp3');
    await file.writeAsBytes(bytes, flush: true);
    if (_stopped) return;
    _music = await pauseMusicForRecording();
    if (_stopped) return;
    _openedDevice = true;
    await _device.load([file.path]);
    if (_stopped) return;
    _subscription = _device.states.listen((status) {
      switch (status.state) {
        case 'completed' || 'paused':
          _finish();
        case 'error':
          _finish(StateError('朗读播放失败'));
      }
    }, onError: _finish);
    await _device.play();
  }

  void _finish([Object? error]) {
    if (!_finished.isCompleted) _finished.complete(error);
  }

  @override
  Future<void> stop() {
    _stopped = true;
    _finish();
    return _release ??= _close();
  }

  Future<void> _close() async {
    // Wait for the in-flight device command before disposing its session.
    // A startup failure is already returned to the caller of play.
    await _starting.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    try {
      await _subscription?.cancel();
      if (_openedDevice) await _device.dispose();
    } finally {
      try {
        await _music?.release();
      } finally {
        await _temporary?.delete(recursive: true);
      }
    }
  }
}
