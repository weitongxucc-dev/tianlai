import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/playback.dart';
import 'package:tianlai_music/src/song.dart';

import 'support/controlled_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final recording in [false, true]) {
    test('暂停仍在等待时${recording ? '开始录音' : '来电'}，结束后不自行续播，手动播放仍可恢复', () async {
      final native = ControlledNativeAudio()..install();
      final focus = ControlledMusicFocus();
      final handler = MusicAudioHandler(audioFocus: Future.value(focus));
      addTearDown(native.uninstall);
      addTearDown(focus.close);
      addTearDown(handler.close);
      final checking = Completer<void>();
      final verified = Completer<void>();
      var delayCheck = false;
      await handler.initializeAudioFocus();
      await handler.load(
        [
          PlaybackTrack(
            const LocalSong(
              reference: SongReference(id: 'tone', title: '合成测试音', artist: ''),
              fileName: 'tone.wav',
              bytes: 960044,
              duration: Duration(seconds: 30),
            ),
            File('/isolated-test/tone.wav'),
          ),
        ],
        0,
        Duration.zero,
        false,
        (_) async {
          if (delayCheck) {
            delayCheck = false;
            checking.complete();
            await verified.future;
          }
        },
      );

      Future<void> play() async {
        await handler.play();
        await handler.playbackState.firstWhere(
          (s) => s.playing && s.processingState == AudioProcessingState.ready,
        );
        await Future<void>.delayed(Duration.zero);
      }

      await play();
      // 拖动时校验文件尚未结束，耳机的暂停先于来电或录音到达。
      delayCheck = true;
      final seek = handler.seek(const Duration(seconds: 9));
      await checking.future;
      final pause = handler.pause();
      final lease = recording ? handler.pauseForRecording() : null;
      if (!recording) {
        focus.events.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
      }
      verified.complete();
      await Future.wait([seek, pause]);
      if (lease != null) {
        await (await lease).release();
      } else {
        focus.events.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
      }
      await Future<void>.delayed(Duration.zero);
      expect(handler.playing, isFalse);
      expect(native.calls.where((c) => c == 'play'), hasLength(1));
      expect(focus.activations, 1);
      await play();
      expect(handler.playing, isTrue);
      expect(native.calls.where((c) => c == 'play'), hasLength(2));

      // 这次手动播放之后，没有新的暂停请求，正常结束录音应当续播。
      final next = await handler.pauseForRecording();
      expect(handler.playing, isFalse);
      await next.release();
      expect(handler.playing, isTrue);
    });
  }
}
