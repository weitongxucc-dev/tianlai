import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/tianlai_music.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_audio_focus.dart';
import 'package:tianlai_music/src/playback.dart';
import 'package:tianlai_music/src/song.dart';

import 'support/controlled_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ControlledMusicFocus focus;
  late ControlledNativeAudio native;
  late MusicAudioHandler handler;
  Completer<void>? verification;

  PlaybackTrack track(String id) => PlaybackTrack(
    LocalSong(
      reference: SongReference(id: id, title: '合成$id', artist: '测试合成器'),
      fileName: '$id.wav',
      bytes: 32044,
      duration: const Duration(seconds: 30),
    ),
    File('/isolated-test/$id.wav'),
  );

  Future<void> drain() => Future<void>.delayed(Duration.zero);
  Future<void> start() async {
    await handler.play();
    await handler.playbackState.firstWhere(
      (state) =>
          state.processingState == AudioProcessingState.ready && state.playing,
    );
    await drain();
  }

  setUp(() async {
    verification = null;
    native = ControlledNativeAudio()..install();
    focus = ControlledMusicFocus();
    handler = MusicAudioHandler(audioFocus: Future.value(focus));
    await handler.initializeAudioFocus();
    await handler.load([track('one'), track('two')], 0, Duration.zero, false, (
      _,
    ) async {
      await verification?.future;
    });
  });

  tearDown(() async {
    await handler.close();
    await focus.close();
    native.uninstall();
  });

  test(
    'public no-player request is exclusive, nullable and idempotent',
    () async {
      final pause = await pauseMusicForRecording();
      expect(pause.song, isNull);
      await expectLater(pauseMusicForRecording(), throwsStateError);
      await pause.release(resumeIfUnchanged: false);
      final next = await pauseMusicForRecording();
      await pause.release();
      await expectLater(pauseMusicForRecording(), throwsStateError);
      await next.release();
    },
  );

  test(
    'previously paused track stays paused and snapshot is immutable',
    () async {
      const anchor = Duration(seconds: 2);
      await handler.seek(anchor);
      final pause = await handler.pauseForRecording();
      expect(pause.song!.id, 'one');
      await handler.select(1);
      expect(pause.song!.id, 'one');
      expect(pause.position, anchor);
      await pause.release();
      expect(handler.playing, isFalse);
      expect(focus.activations, 0);
    },
  );

  test(
    'normal stop or failed recorder start resumes once after focus grant',
    () async {
      await start();
      final pause = await handler.pauseForRecording();
      expect(handler.playing, isFalse);
      expect(native.calls, contains('pause'));
      expect(focus.deactivations, 1);
      await Future.wait([pause.release(), pause.release()]);
      await drain();
      expect(handler.playing, isTrue);
      expect(focus.activations, 2);
    },
  );

  test(
    'concurrent recording acquisition rejects while native pause is pending',
    () async {
      await start();
      native.pauseGate = Completer<void>();
      final pending = handler.pauseForRecording();
      await native.pauseEntered.future;
      await expectLater(handler.pauseForRecording(), throwsStateError);
      native.pauseGate!.complete();
      final pause = await pending;
      await pause.release(resumeIfUnchanged: false);
    },
  );

  test(
    'native pause failure is explicit and does not create a successful lease',
    () async {
      await start();
      native.rejectPause = true;
      await expectLater(
        handler.pauseForRecording(),
        throwsA(isA<PlatformException>()),
      );
      expect(handler.error, contains('暂停失败'));
      native.rejectPause = false;
      final next = await handler.pauseForRecording();
      await next.release(resumeIfUnchanged: false);
    },
  );

  test('focus release failure prevents recorder acquisition', () async {
    await start();
    focus.released = false;
    await expectLater(
      handler.pauseForRecording(),
      throwsA(isA<MusicFailure>()),
    );
    expect(handler.playing, isFalse);
    expect(handler.error, contains('焦点'));
    focus.released = true;
  });

  test('system exit release never resumes and first release wins', () async {
    await start();
    final pause = await handler.pauseForRecording();
    await Future.wait([
      pause.release(resumeIfUnchanged: false),
      pause.release(),
    ]);
    expect(handler.playing, isFalse);
    expect(focus.activations, 1);
  });

  for (final control in [
    'pause',
    'play',
    'headset',
    'select',
    'next',
    'seek',
    'repeat',
    'append',
    'stop',
    'reload',
  ]) {
    test(
      '$control during recording suppresses playback and cancels old resume',
      () async {
        await start();
        final pause = await handler.pauseForRecording();
        switch (control) {
          case 'pause':
            await handler.pause();
          case 'play':
            await handler.play();
          case 'headset':
            await handler.click();
          case 'select':
            await handler.skipToQueueItem(1);
          case 'next':
            await handler.click(MediaButton.next);
          case 'seek':
            await handler.seek(const Duration(seconds: 1));
          case 'repeat':
            await handler.setRepeat(true);
          case 'append':
            await handler.append([track('three')]);
          case 'stop':
            await handler.stop();
          case 'reload':
            await handler.load(
              [track('one')],
              0,
              Duration.zero,
              false,
              (_) async {},
            );
        }
        expect(handler.playing, isFalse);
        expect(focus.deactivations, 1);
        if (control == 'play' || control == 'headset') {
          expect(handler.error, contains('抑制'));
        }
        await pause.release();
        expect(handler.playing, isFalse);
      },
    );
  }

  test('changing away and back does not restore old intent', () async {
    await start();
    final pause = await handler.pauseForRecording();
    await handler.select(1);
    await handler.select(0);
    await pause.release();
    expect(handler.playing, isFalse);
  });

  test(
    'focus denial at release leaves player paused with visible reason',
    () async {
      await start();
      final pause = await handler.pauseForRecording();
      focus.granted = false;
      await pause.release();
      expect(handler.playing, isFalse);
      expect(handler.error, contains('系统未允许'));
      expect(native.calls.where((call) => call == 'play').length, 1);
    },
  );

  test(
    'interruption during recording invalidates resume even after focus gain',
    () async {
      await start();
      final pause = await handler.pauseForRecording();
      focus.events.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      focus.events.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await pause.release();
      expect(handler.playing, isFalse);
    },
  );

  test('noisy headphones event cancels recording resume', () async {
    await start();
    final pause = await handler.pauseForRecording();
    focus.noisy.add(null);
    await pause.release();
    expect(handler.playing, isFalse);
  });

  test(
    'ordinary transient interruption still resumes without user changes',
    () async {
      await start();
      focus.events.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await handler.playbackState.firstWhere((state) => !state.playing);
      focus.events.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await handler.playbackState.firstWhere((state) => state.playing);
      expect(handler.playing, isTrue);
    },
  );

  for (final missing in [false, true]) {
    test('拖动进度时自动切歌，上一首校验${missing ? '失败不会暂停新歌' : '通过不会改变新歌进度'}', () async {
      await start();
      verification = Completer<void>();
      final pending = handler.seek(const Duration(seconds: 20));
      await drain();

      native.currentIndex = 1;
      await native.emitPosition();
      await handler.playbackState.firstWhere((state) => state.queueIndex == 1);
      if (missing) {
        verification!.completeError(const MusicFailure('上一首文件已缺失'));
      } else {
        verification!.complete();
      }
      await pending;
      await drain();

      expect(handler.index, 1);
      expect(native.seekRequests, isEmpty);
      expect(native.calls, isNot(contains('pause')));
      expect(handler.error, isNull);
      expect(handler.playing, isTrue);
    });
  }

  test(
    'user pause during ordinary interruption prevents automatic resume',
    () async {
      await start();
      focus.events.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await handler.pause();
      focus.events.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await drain();
      expect(handler.playing, isFalse);
    },
  );

  test(
    'pending play verification cannot start after recording is claimed',
    () async {
      verification = Completer<void>();
      final pendingPlay = handler.play();
      await drain();
      final pendingPause = handler.pauseForRecording();
      verification!.complete();
      await pendingPlay;
      final pause = await pendingPause;
      await pause.release();
      expect(handler.playing, isFalse);
      expect(focus.activations, 0);
    },
  );

  test(
    'user pause while release awaits focus prevents late playback',
    () async {
      await start();
      final pause = await handler.pauseForRecording();
      focus.activation = Completer<bool>();
      final releasing = pause.release();
      await drain();
      final userPause = handler.pause();
      focus.activation!.complete(true);
      await Future.wait([releasing, userPause]);
      expect(handler.playing, isFalse);
      expect(native.calls.where((call) => call == 'play').length, 1);
    },
  );

  test(
    'play arriving during release stays suppressed after lease clears',
    () async {
      await start();
      final pause = await handler.pauseForRecording();
      focus.activation = Completer<bool>();
      final releasing = pause.release();
      await drain();
      final userPlay = handler.play();
      focus.activation!.complete(true);
      await Future.wait([releasing, userPlay]);
      expect(handler.playing, isFalse);
      expect(handler.error, contains('抑制'));
    },
  );

  test(
    'native playing callback is paused and invalidates recording resume',
    () async {
      await start();
      final pause = await handler.pauseForRecording();
      await native.emitPlaying();
      await handler.playbackState.firstWhere(
        (state) => state.errorMessage?.contains('抑制') == true && !state.playing,
      );
      await pause.release();
      expect(handler.playing, isFalse);
    },
  );

  test('old lease cannot affect a newer lease', () async {
    await start();
    final old = await handler.pauseForRecording();
    await old.release(resumeIfUnchanged: false);
    await handler.play();
    final next = await handler.pauseForRecording();
    await old.release();
    expect(handler.playing, isFalse);
    await next.release(resumeIfUnchanged: false);
  });

  test(
    'retry after uncertain pause retires the old native player first',
    () async {
      await start();
      final oldPlayer = native.playerId;
      native.rejectPause = true;
      await expectLater(
        handler.pauseForRecording(),
        throwsA(isA<PlatformException>()),
      );
      native.rejectPause = false;
      final pause = await handler.pauseForRecording();
      await pause.release();
      expect(handler.playing, isFalse);
      await start();
      expect(native.playerId, isNot(oldPlayer));
    },
  );

  test(
    'pause timeout fails explicitly instead of handing out a lease',
    () async {
      await start();
      native.pauseGate = Completer<void>();
      await expectLater(
        handler.pauseForRecording(),
        throwsA(isA<TimeoutException>()),
      );
      expect(handler.error, contains('暂停失败'));
      native.pauseGate!.complete();
      await drain();
      final pause = await handler.pauseForRecording();
      await pause.release(resumeIfUnchanged: false);
    },
  );

  test(
    'permanent interruption requires explicit play and a fresh focus grant',
    () async {
      await start();
      focus.events.add(
        AudioInterruptionEvent(true, AudioInterruptionType.unknown),
      );
      await handler.playbackState.firstWhere((state) => !state.playing);
      focus.granted = false;
      await handler.play();
      expect(handler.playing, isFalse);
      focus.granted = true;
      await start();
      expect(handler.playing, isTrue);
    },
  );

  test(
    'new interruption while focus request is pending prevents late playback',
    () async {
      focus.activation = Completer<bool>();
      final playing = handler.play();
      await drain();
      focus.events.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      focus.activation!.complete(true);
      await playing;
      await drain();
      expect(handler.playing, isFalse);
      expect(native.calls, isNot(contains('play')));
    },
  );

  test(
    'an empty player yields a nullable song and never starts appended tracks',
    () async {
      await handler.load([], -1, Duration.zero, false, (_) async {});
      final pause = await handler.pauseForRecording();
      expect(pause.song, isNull);
      await handler.append([track('three')]);
      await pause.release();
      expect(handler.playing, isFalse);
    },
  );

  test(
    'first successful release wins over a later no-resume request',
    () async {
      await start();
      final pause = await handler.pauseForRecording();
      await Future.wait([
        pause.release(),
        pause.release(resumeIfUnchanged: false),
      ]);
      expect(handler.playing, isTrue);
      expect(focus.activations, 2);
    },
  );

  test(
    'native index callback cancels resume without a public select command',
    () async {
      await start();
      final pause = await handler.pauseForRecording();
      native.currentIndex = 1;
      await native.emitPosition();
      await handler.playbackState.firstWhere((state) => state.queueIndex == 1);
      await pause.release();
      expect(handler.playing, isFalse);
      expect(pause.song!.id, 'one');
    },
  );

  test('missing file at release fails visibly and remains paused', () async {
    var missing = false;
    await handler.load([track('one')], 0, Duration.zero, false, (_) async {
      if (missing) throw const MusicFailure('歌曲副本已缺失');
    });
    await start();
    final pause = await handler.pauseForRecording();
    missing = true;
    await pause.release();
    expect(handler.playing, isFalse);
    expect(handler.error, contains('缺失'));
  });

  test(
    'real audio_session configuration returns from speech to music on activation',
    () async {
      final session = await AudioSession.instance;
      final musicFocus = SessionMusicAudioFocus(session);
      await session.configure(const AudioSessionConfiguration.speech());
      await musicFocus.activate();
      expect(
        session.configuration!.androidAudioAttributes!.contentType,
        AndroidAudioContentType.music,
      );
      expect(
        session.configuration!.avAudioSessionMode,
        AVAudioSessionMode.defaultMode,
      );
      await musicFocus.deactivate();
    },
  );

  test(
    'ordinary stop releases music focus and allows a fresh play request',
    () async {
      await start();
      await handler.stop();
      expect(focus.deactivations, 1);
      await start();
      expect(focus.activations, 2);
    },
  );

  test('closed handler lease never revives a new handler', () async {
    await start();
    final pause = await handler.pauseForRecording();
    await handler.close();
    handler = MusicAudioHandler(audioFocus: Future.value(focus));
    await handler.load([track('one')], 0, Duration.zero, false, (_) async {});
    await pause.release();
    expect(handler.playing, isFalse);
    expect(focus.activations, 1);
  });
}
