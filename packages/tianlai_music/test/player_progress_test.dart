import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_session.dart';
import 'package:tianlai_music/src/playback.dart';
import 'package:tianlai_music/src/player_screen.dart';

import 'support/controlled_audio.dart';
import 'support/synthetic_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const duration = Duration(seconds: 30);
  late Directory root;
  late ControlledNativeAudio native;
  late ControlledMusicFocus focus;
  late MusicAudioHandler playback;
  late MusicLibrary library;
  late MusicSession session;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai-player-progress-');
    native = ControlledNativeAudio()..install();
    focus = ControlledMusicFocus();
    playback = MusicAudioHandler(audioFocus: Future.value(focus));
    library = MusicLibrary(root);
    session = MusicSession(library, playback, probe: (_) async => duration);
    await session.open();
    await session.importFiles([
      await writeSyntheticWave(
        root,
        '定位合成音',
        milliseconds: duration.inMilliseconds,
      ),
    ]);
    await playback.play();
    await playback.playbackState
        .firstWhere(
          (state) =>
              state.playing &&
              state.processingState == AudioProcessingState.ready,
        )
        .timeout(const Duration(seconds: 2));
    await playback.pause();
    session.message = null;
  });

  tearDown(() async {
    session.dispose();
    await playback.close().timeout(const Duration(seconds: 3));
    await focus.close();
    native.uninstall();
    await library.pendingWrites;
    await root.delete(recursive: true);
  });

  testWidgets('深海进度轨可辨，常规和减少动效模式的拖动均下发定位', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final scheme = const ColorScheme.dark().copyWith(
      surface: const Color(0xff1a1815),
      surfaceContainerHighest: const Color(0xff24211d),
      onSurfaceVariant: const Color(0xff9c948a),
      primary: const Color(0xffd2684c),
    );
    final slider = find.byType(Slider);
    expect(native.calls, contains('load'));
    for (final reduceMotion in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: scheme),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: MusicPlayerScreen(
            session: session,
            onCreateRecord: (_) {},
            recordsBuilder: (_, _) => const Text('合成歌曲记录'),
          ),
        ),
      );
      await tester.pump();
      final context = tester.element(slider);
      final theme = SliderTheme.of(context);
      final contrast =
          (theme.inactiveTrackColor!.computeLuminance() + .05) /
          (Theme.of(context).colorScheme.surface.computeLuminance() + .05);
      expect(contrast, greaterThanOrEqualTo(3));
      expect(theme.activeTrackColor, const Color(0xff67ccf2));
      expect(theme.trackHeight, 3);
      expect(tester.widget<Slider>(slider).max, duration.inMilliseconds);

      native.seekRequests.clear();
      final initialPosition = playback.position;
      final track = tester.getRect(slider);
      final gesture = await tester.startGesture(
        Offset(
          track.left + track.width * (reduceMotion ? .74 : .08),
          track.center.dy,
        ),
      );
      await gesture.moveTo(
        Offset(
          track.left + track.width * (reduceMotion ? .32 : .74),
          track.center.dy,
        ),
      );
      await tester.pump();
      final preview = tester.widget<Slider>(slider).value;
      expect(preview, reduceMotion ? lessThan(15000) : greaterThan(15000));
      expect(playback.position, initialPosition);
      expect(native.seekRequests, isEmpty);
      // 松手触发真实文件校验与音频通道请求，使用真实异步区处理。
      await tester.runAsync(gesture.up);
      final target = Duration(milliseconds: preview.round());
      for (var attempt = 0; attempt < 40; attempt++) {
        await tester.pump(const Duration(milliseconds: 10));
        if (playback.position == target && !session.busy) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(native.seekRequests, [(index: 0, position: target)]);
      expect(playback.position, target);
      expect(library.snapshot.position, target);
      expect(playback.error, isNull);
      expect(playback.playing, isFalse);
      expect(find.byType(VinylDisc).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (reduceMotion) {
        expect(
          tester
              .widget<AnimatedRotation>(find.byType(AnimatedRotation))
              .duration,
          Duration.zero,
        );
        await tester.tap(find.widgetWithText(TextButton, '记录'));
        await tester.pump();
        expect(find.text('合成歌曲记录').hitTestable(), findsOneWidget);
      }
    }
  });
}
