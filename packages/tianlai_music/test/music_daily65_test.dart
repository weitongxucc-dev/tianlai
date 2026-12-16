import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_session.dart';
import 'package:tianlai_music/src/playback.dart';
import 'package:tianlai_music/src/song.dart';

import 'support/controlled_audio.dart';
import 'support/synthetic_audio.dart';

class _Library extends MusicLibrary {
  _Library(super.storageDirectory);

  final checking = Completer<void>();
  final proceed = Completer<void>();
  String? delayId;

  @override
  Future<void> verify(LocalSong song) async {
    if (song.reference.id == delayId) {
      delayId = null;
      checking.complete();
      await proceed.future;
    }
    await super.verify(song);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('录音结束时歌曲暂不可用，找回后能重试，切歌期间耳机暂停不会被迟到的播放覆盖', () async {
    final root = await Directory.systemTemp.createTemp('music-daily65-');
    addTearDown(() => root.delete(recursive: true));
    final native = ControlledNativeAudio()..install();
    final focus = ControlledMusicFocus();
    final handler = MusicAudioHandler(audioFocus: Future.value(focus));
    addTearDown(native.uninstall);
    addTearDown(focus.close);
    addTearDown(handler.close);
    final library = _Library(root);
    final session = MusicSession(
      library,
      handler,
      probe: (_) async => const Duration(seconds: 2),
    );
    addTearDown(() async {
      session.dispose();
      await library.pendingWrites;
    });
    await session.open();
    await session.importFiles([
      await writeSyntheticWave(root, '合成甲'),
      await writeSyntheticWave(root, '合成乙', frequency: 660),
    ]);
    final order = session.queueSongs.map((song) => song.reference.id).toList();
    expect(order, hasLength(2));

    Future<void> play() async {
      await session.toggle();
      await handler.playbackState.firstWhere(
        (s) => s.playing && s.processingState == AudioProcessingState.ready,
      );
      await Future<void>.delayed(Duration.zero);
    }

    await play();
    final pause = await handler.pauseForRecording();
    final song = library.fileFor(session.current!);
    final moved = await song.rename('${song.path}.away');
    await pause.release();
    expect(handler.playing, isFalse);
    expect(handler.error, contains('缺失'));
    expect(native.calls.where((c) => c == 'play'), hasLength(1));
    await moved.rename(song.path);
    await play();
    expect(handler.error, isNull);

    library.delayId = order.last;
    final switching = session.select(1, play: true);
    await library.checking.future;
    final headsetPause = handler.pause();
    library.proceed.complete();
    await Future.wait([switching, headsetPause]);
    expect(session.current!.reference.id, order.last);
    expect(handler.playing, isFalse);
    expect(native.calls.where((c) => c == 'play'), hasLength(2));
    expect(library.snapshot.queue, order);
    expect(library.snapshot.currentIndex, 1);
    await play();
    expect(native.currentIndex, 1);
    expect(native.calls.where((c) => c == 'play'), hasLength(3));
  });
}
