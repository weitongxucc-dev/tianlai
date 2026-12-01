import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_audio_focus.dart';

class ControlledMusicFocus implements MusicAudioFocus {
  final events = StreamController<AudioInterruptionEvent>.broadcast(sync: true);
  final noisy = StreamController<void>.broadcast(sync: true);
  bool granted = true;
  bool released = true;
  int activations = 0;
  int deactivations = 0;
  Completer<bool>? activation;
  Completer<bool>? deactivation;

  @override
  Stream<AudioInterruptionEvent> get interruptions => events.stream;
  @override
  Stream<void> get becomingNoisy => noisy.stream;

  @override
  Future<bool> activate() async {
    activations++;
    return activation?.future ?? granted;
  }

  @override
  Future<bool> deactivate() async {
    deactivations++;
    return deactivation?.future ?? released;
  }

  Future<void> close() async {
    await events.close();
    await noisy.close();
  }
}

class ControlledNativeAudio {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final channels = <MethodChannel>[];
  final calls = <String>[];
  final seekRequests = <({int? index, Duration? position})>[];
  String? playerId;
  int currentIndex = 0;
  bool rejectPause = false;
  Completer<void>? pauseGate;
  final pauseEntered = Completer<void>();
  Completer<Map<String, Object?>>? _play;

  void install() {
    _handle(
      const MethodChannel('com.ryanheise.audio_session'),
      (_) async => null,
    );
    _handle(const MethodChannel('com.ryanheise.just_audio.methods'), (
      call,
    ) async {
      if (call.method == 'init') {
        playerId = (call.arguments as Map)['id'] as String;
        _handle(
          MethodChannel('com.ryanheise.just_audio.events.$playerId'),
          (_) async => null,
        );
        _handle(
          MethodChannel('com.ryanheise.just_audio.data.$playerId'),
          (_) async => null,
        );
        _handle(
          MethodChannel('com.ryanheise.just_audio.methods.$playerId'),
          _command,
        );
      }
      return <String, Object?>{};
    });
  }

  void _handle(
    MethodChannel channel,
    Future<Object?> Function(MethodCall) action,
  ) {
    channels.add(channel);
    messenger.setMockMethodCallHandler(channel, action);
  }

  Future<Object?> _command(MethodCall call) async {
    calls.add(call.method);
    switch (call.method) {
      case 'load':
        currentIndex = (call.arguments as Map)['initialIndex'] as int? ?? 0;
        await emitPosition();
        return {'duration': const Duration(seconds: 30).inMicroseconds};
      case 'play':
        _play = Completer<Map<String, Object?>>();
        return _play!.future;
      case 'pause':
        if (!pauseEntered.isCompleted) pauseEntered.complete();
        await pauseGate?.future;
        if (rejectPause) throw PlatformException(code: 'test_pause_failure');
        _play?.complete({});
        _play = null;
      case 'seek':
        final arguments = call.arguments as Map;
        final index = arguments['index'] as int?;
        final microseconds = arguments['position'] as int?;
        final position = microseconds == null
            ? null
            : Duration(microseconds: microseconds);
        currentIndex = index ?? currentIndex;
        seekRequests.add((index: index, position: position));
        await emitPosition(position: position ?? Duration.zero);
    }
    return <String, Object?>{};
  }

  Future<void> emitPosition({
    int processingState = 3,
    Duration position = Duration.zero,
  }) => _emit('events', {
    'processingState': processingState,
    'updateTime': DateTime.now().millisecondsSinceEpoch,
    'updatePosition': position.inMicroseconds,
    'bufferedPosition': 0,
    'duration': const Duration(seconds: 30).inMicroseconds,
    'currentIndex': currentIndex,
  });

  Future<void> emitPlaying() => _emit('data', {'playing': true});

  Future<void> _emit(String stream, Map<String, Object?> data) async {
    final delivered = Completer<void>();
    await messenger.handlePlatformMessage(
      'com.ryanheise.just_audio.$stream.$playerId',
      const StandardMethodCodec().encodeSuccessEnvelope(data),
      (_) => delivered.complete(),
    );
    await delivered.future;
  }

  void uninstall() {
    _play?.complete({});
    _play = null;
    for (final channel in channels) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  }
}
