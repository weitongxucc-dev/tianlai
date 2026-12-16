import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_session.dart';
import 'package:tianlai_music/src/music_widgets.dart';
import 'package:tianlai_music/src/playback.dart';
import 'package:tianlai_music/src/song.dart';

import 'support/controlled_audio.dart';
import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const detail = 'PlayerException E_AUDIO /synthetic/private/song.wav';
  final fault = PlatformException(code: 'E_AUDIO', message: detail);
  void checkText(String text) {
    expect(text, isNot(contains(RegExp('E_AUDIO|synthetic|Exception|焦点|抑制'))));
    expect(text, contains(RegExp('再试|重试|再播放|继续播放')));
  }

  test('系统通知不显示设备报错、文件路径或录音控制术语', () async {
    final native = ControlledNativeAudio()..install();
    final focus = ControlledMusicFocus();
    final handler = MusicAudioHandler.forSystem(
      audioFocus: Future.value(focus),
    );
    addTearDown(native.uninstall);
    addTearDown(focus.close);
    addTearDown(handler.close);
    var fail = true;
    await handler.load(
      [
        PlaybackTrack(
          const LocalSong(
            reference: SongReference(id: 'sim', title: '合成音', artist: ''),
            fileName: 'song.wav',
            bytes: 32044,
            duration: Duration(seconds: 2),
          ),
          File('/synthetic/private/song.wav'),
        ),
      ],
      0,
      Duration.zero,
      false,
      (_) async {
        if (fail) throw fault;
      },
    );
    await handler.play();
    expect(handler.error, contains(detail));
    checkText(handler.playbackState.value.errorMessage!);
    fail = false;
    focus.granted = false;
    await handler.play();
    expect(handler.error, contains('焦点'));
    checkText(handler.playbackState.value.errorMessage!);
    final pause = await handler.pauseForRecording();
    await handler.play();
    expect(handler.error, contains('抑制'));
    checkText(handler.playbackState.value.errorMessage!);
    await pause.release(resumeIfUnchanged: false);
    await handler.pause();
    expect(handler.playbackState.value.errorMessage, isNull);
  });

  testWidgets('播放器提示不显示设备原文，重试成功后清除', (tester) async {
    final device = FakePlayback()..error = detail;
    final session = MusicSession(MusicLibrary(Directory('/synthetic')), device);
    addTearDown(device.dispose);
    addTearDown(session.dispose);
    Future<void> checkStatus() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MusicStatus(session: session)),
        ),
      );
      final text = tester
          .widget<Text>(
            find.descendant(
              of: find.byType(MusicStatus),
              matching: find.byType(Text),
            ),
          )
          .data!;
      checkText(text);
    }

    await checkStatus();
    device.error = null;
    await session.run(() async => throw fault);
    expect(session.lastDeviceError, same(fault));
    await checkStatus();
    await session.run(() async => throw const FileSystemException(detail));
    await checkStatus();
    await session.run(device.pause);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MusicStatus(session: session)),
      ),
    );
    expect(find.byType(Text), findsNothing);
  });

  test('新歌暂时未能加入播放器，原曲暂停拖动后重开仍保留进度，找回文件后可继续', () async {
    final root = await Directory.systemTemp.createTemp('music-daily66-');
    addTearDown(() => root.delete(recursive: true));
    final first = await writeSyntheticWave(root, '合成甲');
    final second = await writeSyntheticWave(root, '合成乙', frequency: 660);
    final third = await writeSyntheticWave(root, '合成丙', frequency: 880);
    Future<Duration> probe(File _) async => const Duration(seconds: 2);
    final device = FakePlayback();
    final session = MusicSession(MusicLibrary(root), device, probe: probe);
    const at = Duration(milliseconds: 1320);
    late final List<String> order;
    try {
      await session.open();
      await session.importFiles([first, second]);
      await session.select(1, play: true);
      expect(device.playing, isTrue);
      device.rejectAppend = true;
      await session.importFiles([third]);
      expect(device.tracks, hasLength(2));
      order = session.queueSongs.map((song) => song.reference.id).toList();
      expect(order, hasLength(3));
      await session.toggle();
      await session.seek(at);
      await session.setRepeat();
      expect(device.playing, isFalse);
      expect(device.position, at);
      session.didChangeAppLifecycleState(AppLifecycleState.detached);
      await session.library.pendingWrites;
      final copy = session.library.fileFor(session.current!);
      await copy.rename('${copy.path}.unavailable');
    } finally {
      session.dispose();
      device.dispose();
      await session.library.pendingWrites;
    }

    final native = ControlledNativeAudio()..install();
    // 设备模拟器只回报曲目索引，另核对首次发往设备的实际起播位置。
    final positions = <int?>[];
    final messenger = native.messenger;
    final previous = messenger.allMessagesHandler;
    addTearDown(() => messenger.allMessagesHandler = previous);
    messenger.allMessagesHandler = (channel, handle, data) {
      if (channel == 'com.ryanheise.just_audio.methods.${native.playerId}' &&
          data != null) {
        final call = const StandardMethodCodec().decodeMethodCall(data);
        if (call.method == 'load') {
          positions.add((call.arguments as Map)['initialPosition'] as int?);
        }
      }
      return previous != null
          ? previous(channel, handle, data)
          : handle?.call(data);
    };
    final focus = ControlledMusicFocus();
    final handler = MusicAudioHandler(audioFocus: Future.value(focus));
    addTearDown(native.uninstall);
    addTearDown(focus.close);
    addTearDown(handler.close);
    final library = MusicLibrary(root);
    final reopened = MusicSession(library, handler, probe: probe);
    addTearDown(() async {
      reopened.dispose();
      await library.pendingWrites;
    });
    await reopened.open();
    expect(reopened.queueSongs.map((s) => s.reference.id), order);
    expect(reopened.current!.reference.id, order[1]);
    expect(handler.position, at);
    expect(handler.repeat, isTrue);
    expect(handler.playing, isFalse);
    await reopened.toggle();
    expect(handler.error, contains('缺失'));
    expect(handler.playing, isFalse);
    expect(handler.position, at);
    expect(native.calls, isNot(contains('play')));
    expect(await library.relocateFile(order[1], second, probe), isTrue);
    expect(handler.position, at);
    await reopened.toggle();
    await handler.playbackState.firstWhere(
      (state) =>
          state.playing && state.processingState == AudioProcessingState.ready,
    );
    expect(handler.error, isNull);
    expect(native.currentIndex, 1);
    expect(positions, [at.inMicroseconds]);
    expect(native.calls.where((call) => call == 'play'), hasLength(1));
    await reopened.select(2, play: true);
    expect(reopened.current!.reference.id, order[2]);
    expect(native.currentIndex, 2);
  });
}
