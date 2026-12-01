import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/playback.dart';
import 'package:tianlai_music/src/song.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MusicAudioHandler handler;
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_session'),
          (methodCall) async => null,
        );
    handler = MusicAudioHandler();
  });
  tearDown(() async {
    await handler.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_session'),
          null,
        );
  });

  PlaybackTrack track(String id, String title) => PlaybackTrack(
    LocalSong(
      reference: SongReference(id: id, title: title, artist: '测试合成器'),
      fileName: '$id.wav',
      bytes: 32044,
      duration: const Duration(seconds: 2),
    ),
    File('/isolated-test/$id.wav'),
  );

  test(
    'real just_audio idle adapter restores index and position without activating audio',
    () async {
      await handler.load(
        [track('one', '合成一'), track('two', '合成二')],
        1,
        const Duration(milliseconds: 1250),
        true,
        (_) async {},
      );
      expect(handler.index, 1);
      expect(handler.position, const Duration(milliseconds: 1250));
      expect(handler.playing, isFalse);
      expect(handler.repeat, isTrue);
      expect(handler.queue.value.map((item) => item.title), ['合成一', '合成二']);
      expect(handler.mediaItem.value!.id, 'two');
    },
  );

  test(
    'first append from an empty native adapter creates a selectable queue',
    () async {
      await handler.load([], -1, Duration.zero, false, (_) async {});
      await handler.append([track('one', '第一首')]);
      expect(handler.index, 0);
      expect(handler.queue.value.single.title, '第一首');
      expect(handler.mediaItem.value!.id, 'one');
      expect(handler.playing, isFalse);
    },
  );

  test(
    'clear removes the native sources and appends start a fresh queue',
    () async {
      await handler.load(
        [track('old-one', '原来第一首'), track('old-two', '原来第二首')],
        1,
        const Duration(seconds: 1),
        true,
        (_) async {},
      );
      await handler.load([], -1, Duration.zero, true, (_) async {});
      expect(handler.queue.value, isEmpty);
      expect(handler.index, -1);
      expect(handler.mediaItem.value, isNull);
      expect(handler.position, Duration.zero);
      expect(handler.duration, isNull);
      await handler.append([track('new', '新队列歌曲')]);
      expect(handler.queue.value.single.id, 'new');
      expect(handler.mediaItem.value?.id, 'new');
      expect(handler.index, 0);
      expect(handler.position, Duration.zero);
      expect(handler.playing, isFalse);
    },
  );

  test(
    'real handler checks missing file before attempting native decoding',
    () async {
      await handler.load(
        [track('one', '缺失歌曲')],
        0,
        Duration.zero,
        false,
        (_) async => throw const MusicFailure('歌曲文件已缺失'),
      );
      await handler.play();
      expect(handler.error, contains('缺失'));
      expect(handler.playing, isFalse);
      expect(handler.playbackState.value.errorMessage, contains('缺失'));
    },
  );
}
