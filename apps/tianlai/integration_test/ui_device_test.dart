import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/ui/app_theme.dart';
// 测试需要构造隔离曲库和播放替身；这两个类型不在包的公开导出里。
// ignore: implementation_imports
import 'package:tianlai_music/src/music_library.dart';
// ignore: implementation_imports
import 'package:tianlai_music/src/playback.dart';
// ignore: implementation_imports
import 'package:tianlai_music/src/song.dart';
import 'package:tianlai_music/tianlai_music.dart';

/// 真机 UI 基线：浅色、深色、1.3 倍字体、减少动效、空曲库、播放页、歌词、
/// 队列和导入失败。素材全部为本次生成的合成音与合成歌词，不包含个人媒体。
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// 播放页圆盘会一直旋转，pumpAndSettle 永远等不到静止；
  /// 统一按固定帧推进，足够覆盖路由和底部表单的动画。
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
  }

  var surfaceConverted = false;

  Future<void> shot(WidgetTester tester, String name) async {
    if (!surfaceConverted) {
      await binding.convertFlutterSurfaceToImage();
      surfaceConverted = true;
    }
    await settle(tester);
    await binding.takeScreenshot(name);
  }

  Future<File> writeWave(
    Directory directory,
    String name, {
    int frequency = 440,
  }) async {
    const sampleRate = 8000;
    const samples = sampleRate * 2;
    final data = ByteData(44 + samples * 2);
    void ascii(int offset, String text) {
      for (var index = 0; index < text.length; index++) {
        data.setUint8(offset + index, text.codeUnitAt(index));
      }
    }

    ascii(0, 'RIFF');
    data.setUint32(4, data.lengthInBytes - 8, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    ascii(36, 'data');
    data.setUint32(40, samples * 2, Endian.little);
    for (var index = 0; index < samples; index++) {
      data.setInt16(
        44 + index * 2,
        (math.sin(2 * math.pi * frequency * index / sampleRate) * 3000).round(),
        Endian.little,
      );
    }
    return File(p.join(directory.path, '$name.wav'))
      ..writeAsBytesSync(data.buffer.asUint8List(), flush: true);
  }

  testWidgets('music ui states use isolated synthetic data', (tester) async {
    final base = await getTemporaryDirectory();
    final root = Directory(
      p.join(
        base.path,
        'ui-device-${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    await root.create(recursive: true);
    final mutedPlayback = _SilentPlayback();
    final session = MusicSession(
      MusicLibrary(Directory(p.join(root.path, 'library'))),
      mutedPlayback,
      probe: (_) async => const Duration(seconds: 2),
    );
    await session.open();
    await session.importFiles([
      await writeWave(root, '合成清晨'),
      await writeWave(root, '合成晚风', frequency: 660),
    ]);
    final lyrics = File(p.join(root.path, '合成歌词.lrc'))
      ..writeAsStringSync(
        '[00:00.00]合成歌词第一句\n[00:01.00]合成歌词第二句\n',
        flush: true,
      );
    await session.addLyrics(session.songs.first.reference.id, lyrics);

    Widget shell(
      MusicSession value, {
      Brightness brightness = Brightness.light,
      TextScaler textScaler = TextScaler.noScaling,
      bool disableAnimations = false,
    }) => MaterialApp(
      theme: buildTheme(brightness: brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: textScaler,
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: Scaffold(
        body: MusicScreen(
          storageDirectory: root,
          sessionOpener: (_) async => value,
          onCreateRecord: (_) {},
          recordsBuilder: (_, song) => Text('记录：${song.title}'),
          playerTheme: buildTheme(brightness: Brightness.dark),
        ),
      ),
    );

    await tester.pumpWidget(shell(session));
    await settle(tester);
    await shot(tester, 'android-ui-light-library');

    await tester.tap(find.text('合成清晨').first);
    await settle(tester);
    await shot(tester, 'android-ui-light-player');

    await tester.tap(find.text('歌词').first);
    await settle(tester);
    await shot(tester, 'android-ui-light-lyrics');

    await tester.tap(find.byTooltip('播放队列'));
    await settle(tester);
    await shot(tester, 'android-ui-light-queue');
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);

    Navigator.of(tester.element(find.byType(MusicPlayerScreen))).pop();
    await settle(tester);

    await tester.pumpWidget(
      shell(
        session,
        brightness: Brightness.dark,
        disableAnimations: true,
      ),
    );
    await settle(tester);
    await shot(tester, 'android-ui-dark-library');

    await tester.pumpWidget(
      shell(session, textScaler: const TextScaler.linear(1.3)),
    );
    await settle(tester);
    await shot(tester, 'android-ui-text130-library');

    final emptyPlayback = _SilentPlayback();
    final empty = MusicSession(
      MusicLibrary(Directory(p.join(root.path, 'empty'))),
      emptyPlayback,
      probe: (_) async => Duration.zero,
    );
    await empty.open();
    await tester.pumpWidget(shell(empty));
    await settle(tester);
    await shot(tester, 'android-ui-empty-library');
    empty.dispose();
    emptyPlayback.dispose();

    await session.importFiles([File(p.join(root.path, '不存在的音频.wav'))]);
    await tester.pumpWidget(shell(session));
    await settle(tester);
    await shot(tester, 'android-ui-import-error');

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    session.dispose();
    mutedPlayback.dispose();
    await root.delete(recursive: true);
  });
}

/// 播放替身：界面需要播放状态，但不启动真实解码和音频输出。
class _SilentPlayback extends ChangeNotifier implements PlaybackPort {
  final List<PlaybackTrack> tracks = [];
  Future<void> Function(LocalSong)? verify;

  @override
  Listenable get changes => this;
  @override
  int index = -1;
  @override
  Duration position = Duration.zero;
  @override
  Duration? get duration => index >= 0 ? tracks[index].song.duration : null;
  @override
  bool playing = false;
  @override
  bool loading = false;
  @override
  bool repeat = false;
  @override
  String? error;

  @override
  Future<void> load(
    List<PlaybackTrack> tracks,
    int index,
    Duration position,
    bool repeat,
    Future<void> Function(LocalSong) verify,
  ) async {
    this.tracks
      ..clear()
      ..addAll(tracks);
    this.index = index;
    this.position = position;
    this.repeat = repeat;
    this.verify = verify;
    playing = false;
    notifyListeners();
  }

  @override
  Future<void> append(List<PlaybackTrack> tracks) async {
    this.tracks.addAll(tracks);
    if (index < 0 && this.tracks.isNotEmpty) index = 0;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    try {
      await verify!(tracks[index].song);
      error = null;
      playing = true;
    } on MusicFailure catch (failure) {
      error = failure.message;
      playing = false;
    }
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    this.position = position;
    notifyListeners();
  }

  @override
  Future<void> select(int index) async {
    this.index = index;
    position = Duration.zero;
    notifyListeners();
  }

  @override
  Future<void> setRepeat(bool repeat) async {
    this.repeat = repeat;
    notifyListeners();
  }
}
