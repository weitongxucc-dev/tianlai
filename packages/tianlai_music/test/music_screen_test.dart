import 'dart:io';
import 'dart:ui' as ui;

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_screen.dart';
import 'package:tianlai_music/tianlai_music.dart';

import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

void main() {
  late Directory root;
  late FakePlayback playback;
  late MusicSession session;
  final captured = <SongReference>[];
  late ControlledPicker picker;
  const evidenceDirectory = String.fromEnvironment('MUSIC_EVIDENCE_DIR');
  final boundaryKey = GlobalKey();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai_ui_test_');
    playback = FakePlayback();
    session = MusicSession(
      MusicLibrary(Directory('${root.path}/persistent')),
      playback,
      probe: (_) async => const Duration(seconds: 2),
    );
    await session.open();
    captured.clear();
    picker = ControlledPicker();
    FilePickerPlatform.instance = picker;
  });
  tearDown(() async {
    session.dispose();
    playback.dispose();
    // Windows 上音频文件句柄释放稍晚；只重试本测试自己创建的临时目录。
    for (var attempt = 0; ; attempt++) {
      try {
        if (await root.exists()) await root.delete(recursive: true);
        return;
      } on FileSystemException {
        if (attempt >= 4) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Widget records(BuildContext context, SongReference song) => Column(
    children: [
      Text('歌曲记录：${song.title}'),
      TextButton(onPressed: () {}, child: const Text('全部记录')),
    ],
  );
  Widget wrap(Widget child) => MaterialApp(
    theme: ThemeData(fontFamily: 'EvidenceChinese'),
    home: Scaffold(
      body: RepaintBoundary(key: boundaryKey, child: child),
    ),
  );

  Future<void> size(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (evidenceDirectory.isNotEmpty) {
      await tester.runAsync(() async {
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        final bytes = await File(
          '/System/Library/Fonts/STHeiti Light.ttc',
        ).readAsBytes();
        for (final family in ['EvidenceChinese', 'Roboto']) {
          await (FontLoader(
            family,
          )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
        }
      });
    }
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (evidenceDirectory.isEmpty) return;
    await tester.pump();
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '$evidenceDirectory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  /// 交替推进 widget 帧与真实文件 IO，等对话框动作真正落盘。
  /// 不用 pumpAndSettle：输入框光标与页面计时器会让帧永远不静止。
  Future<void> settleIo(WidgetTester tester) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
  }

  Future<void> importSamples(WidgetTester tester) async {
    await tester.runAsync(
      () async => session.importFiles([
        await writeSyntheticWave(root, '合成测试音 · 440Hz'),
        await writeSyntheticWave(root, '合成测试音 · 880Hz', frequency: 880),
      ]),
    );
  }

  testWidgets(
    'empty production view exposes local import without pretend songs',
    (tester) async {
      await size(tester);
      await tester.pumpWidget(
        wrap(
          MusicLibraryView(
            session: session,
            onCreateRecord: captured.add,
            recordsBuilder: records,
          ),
        ),
      );
      expect(find.text('还没有本地音乐'), findsOneWidget);
      expect(find.byTooltip('导入本地音乐'), findsOneWidget);
      expect(find.text('导入本地音乐'), findsOneWidget);
      expect(find.text('我记得'), findsNothing);
      await capture(tester, 'library-empty-widget');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'system picker cancellation keeps existing songs and explains cancellation',
    (tester) async {
      await size(tester);
      await importSamples(tester);
      await tester.pumpWidget(
        wrap(
          MusicLibraryView(
            session: session,
            onCreateRecord: captured.add,
            recordsBuilder: records,
          ),
        ),
      );
      await tester.tap(find.byTooltip('导入本地音乐'));
      await tester.pumpAndSettle();
      expect(find.text('已取消选择，曲库保持不变'), findsOneWidget);
      expect(session.songs.length, 2);
      expect(File('${root.path}/合成测试音 · 440Hz.wav').existsSync(), isTrue);
      await tester.pump(const Duration(seconds: 5)); // 提示自动消失
    },
  );

  testWidgets(
    'system picker permission failure is visible without creating any song',
    (tester) async {
      await size(tester);
      picker.failure = PlatformException(
        code: 'permission_denied',
        message: '访问被拒绝',
      );
      await tester.pumpWidget(
        wrap(
          MusicLibraryView(
            session: session,
            onCreateRecord: captured.add,
            recordsBuilder: records,
          ),
        ),
      );
      await tester.tap(find.byTooltip('导入本地音乐'));
      await tester.pumpAndSettle();
      expect(find.textContaining('没有打开文件选择器的权限'), findsOneWidget);
      expect(session.songs, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'picker files reach persistent import while pathless selections fail individually',
    (tester) async {
      await size(tester);
      late File source;
      await tester.runAsync(() async {
        source = await writeSyntheticWave(root, '系统选择的合成音');
      });
      picker.result = [
        FakePlatformFile(
          filePath: source.path,
          name: '系统选择的合成音.wav',
        ),
        FakePlatformFile(name: '云端尚未下载.mp3'),
      ];
      await tester.pumpWidget(
        wrap(
          MusicLibraryView(
            session: session,
            onCreateRecord: captured.add,
            recordsBuilder: records,
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('导入本地音乐'));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        // 导入标记先结束、随后才报告无路径文件；等逐条结果真正写入。
        var waited = 0;
        while (!session.lastImport.any((outcome) => !outcome.ok) &&
            waited < 400) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          waited++;
        }
      });
      await tester.pumpAndSettle();
      expect(session.songs.single.reference.title, '系统选择的合成音');
      expect(session.message, contains('1 首'));
      expect(
        session.lastImport
            .where((outcome) => !outcome.ok)
            .map((outcome) => '${outcome.fileName} ${outcome.failure}')
            .join(' '),
        contains('云端尚未下载.mp3'),
      );
      expect(session.failure, isNull);
      expect(
        session.library.fileFor(session.songs.single).readAsBytesSync(),
        source.readAsBytesSync(),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'library home shows recent plays and injected record links without fake rows',
    (tester) async {
      await size(tester);
      await importSamples(tester);
      await tester.runAsync(() async {
        await session.select(0, play: true);
      });
      final played = session.songs.first.reference.id;
      await tester.pumpWidget(
        wrap(
          MusicLibraryView(
            session: session,
            onCreateRecord: captured.add,
            recordsBuilder: records,
            loadRecordLinks: () async => [
              SongRecordLink(
                songId: played,
                noteCount: 3,
                lastAt: DateTime(2026, 11, 15),
              ),
              const SongRecordLink(songId: 'missing-song', noteCount: 1),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('音乐'), findsWidgets);
      expect(find.text('最近播放'), findsOneWidget);
      expect(find.text('留下过记录的歌'), findsOneWidget);
      expect(find.textContaining('3 条记录'), findsOneWidget);
      // 曲库里不存在的关联歌曲不显示，避免死链。
      expect(find.textContaining('1 条记录'), findsNothing);
      expect(find.text('推荐歌单'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'disc swipes left to lyrics, right to song records; click tabs work',
    (tester) async {
      await size(tester);
      await importSamples(tester);
      await tester.pumpWidget(
        wrap(
          MusicPlayerScreen(
            session: session,
            onCreateRecord: captured.add,
            recordsBuilder: records,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'player-widget');
      await tester.drag(find.byType(PageView), const Offset(-310, 0));
      await tester.pumpAndSettle();
      expect(find.text('添加歌词'), findsOneWidget);
      await tester.tap(find.text('播放').first);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageView), const Offset(310, 0));
      await tester.pumpAndSettle();
      expect(find.text('歌曲记录：合成测试音 · 440Hz'), findsOneWidget);
      expect(find.text('全部记录'), findsOneWidget);
      await tester.tap(find.text('歌词').first);
      await tester.pumpAndSettle();
      expect(find.text('添加歌词'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'record callback captures song at click and remains immutable after switching',
    (tester) async {
      await size(tester);
      await importSamples(tester);
      await tester.pumpWidget(
        wrap(
          MusicPlayerScreen(
            session: session,
            onCreateRecord: captured.add,
            recordsBuilder: records,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('为这首歌记一笔'));
      final firstId = captured.single.id;
      await tester.runAsync(() => session.select(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('为这首歌记一笔'));
      expect(captured.length, 2);
      expect(captured.first.id, firstId);
      expect(captured.first.title, '合成测试音 · 440Hz');
      expect(captured.last.id, session.current!.reference.id);
      expect(captured.last.id, isNot(firstId));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'disposing and rebuilding music page retains session and current playback',
    (tester) async {
      await size(tester);
      await importSamples(tester);
      await tester.runAsync(() async {
        await session.toggle();
        await session.seek(const Duration(seconds: 1));
      });
      Widget music() => MusicLibraryView(
        session: session,
        onCreateRecord: captured.add,
        recordsBuilder: records,
      );
      await tester.pumpWidget(wrap(music()));
      await tester.pump();
      await capture(tester, 'library-imported-widget');
      await tester.pumpWidget(wrap(const Center(child: Text('记录页'))));
      expect(playback.playing, isTrue);
      expect(playback.position, const Duration(seconds: 1));
      await tester.pumpWidget(wrap(music()));
      await tester.pump();
      expect(playback.playing, isTrue);
      expect(find.byTooltip('暂停'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'synchronized lyric changes highlight and tapping a line seeks its actual timestamp',
    (tester) async {
      await size(tester);
      Duration? sought;
      Widget lyrics(Duration position) => wrap(
        LyricsPane(
          source: '[00:00.25]第一句\n[00:01.50]第二句\n[00:01.50]第二句译文',
          position: position,
          onSeek: (value) => sought = value,
          onImport: () {},
        ),
      );
      double sizeOf(Finder finder) => tester
          .widget<AnimatedDefaultTextStyle>(
            find
                .ancestor(
                  of: finder,
                  matching: find.byType(AnimatedDefaultTextStyle),
                )
                .first,
          )
          .style
          .fontSize!;
      double lineSize(String line) => tester
          .widget<AnimatedDefaultTextStyle>(
            find
                .ancestor(
                  of: find.text(line),
                  matching: find.byType(AnimatedDefaultTextStyle),
                )
                .first,
          )
          .style
          .fontSize!;
      await tester.pumpWidget(lyrics(const Duration(milliseconds: 300)));
      expect(lineSize('第一句'), 21);
      await tester.pumpWidget(lyrics(const Duration(milliseconds: 1600)));
      await tester.pumpAndSettle();
      expect(sizeOf(find.textContaining('第二句译文')), 21);
      expect(lineSize('第一句'), 17);
      await tester.tap(find.text('第二句\n第二句译文'));
      expect(sought, const Duration(milliseconds: 1500));
      await capture(tester, 'lyrics-widget');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'lyrics offset menu advances, delays, resets, shows the value and hides for plain text',
    (tester) async {
      await size(tester);
      var offset = Duration.zero;
      Duration? sought;
      Widget lyrics(String source) => wrap(
        StatefulBuilder(
          builder: (context, setState) => LyricsPane(
            source: source,
            position: const Duration(seconds: 1),
            offset: offset,
            onSeek: (value) => sought = value,
            onOffsetChanged: (value) => setState(() => offset = value),
            onImport: () {},
          ),
        ),
      );

      await tester.pumpWidget(lyrics('[00:01.50]第一句'));
      expect(find.text('+0.5s'), findsNothing);

      Future<void> choose(String label) async {
        await tester.tap(find.byTooltip('歌词偏移'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await choose('延后 0.5 秒');
      expect(offset, const Duration(milliseconds: 500));
      expect(find.text('+0.5s'), findsOneWidget);
      // 正偏移下同一播放位置仍在第一句之前，不误亮。
      expect(tester.widget<AnimatedDefaultTextStyle>(find.ancestor(of: find.text('第一句'), matching: find.byType(AnimatedDefaultTextStyle)).first).style.fontSize, 17);

      await choose('提前 0.5 秒');
      expect(offset, Duration.zero);
      expect(find.text('+0.5s'), findsNothing);

      await choose('提前 0.5 秒');
      expect(offset, const Duration(milliseconds: -500));
      expect(find.text('-0.5s'), findsOneWidget);
      expect(tester.widget<AnimatedDefaultTextStyle>(find.ancestor(of: find.text('第一句'), matching: find.byType(AnimatedDefaultTextStyle)).first).style.fontSize, 21);

      // 点歌词按 lyricTime + offset 定位：1.5s - 0.5s = 1s。
      await tester.tap(find.text('第一句'));
      expect(sought, const Duration(seconds: 1));

      await choose('重置偏移');
      expect(offset, Duration.zero);

      // 纯文本没有时间轴，不显示偏移入口和数值。
      await tester.pumpWidget(lyrics('第一句\n第二句'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('歌词偏移'), findsNothing);
      expect(find.text('+0.5s'), findsNothing);
      expect(find.text('-0.5s'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('import report lists every file result and can be dismissed', (
    tester,
  ) async {
    await size(tester);
    await importSamples(tester);
    await tester.pumpWidget(
      wrap(
        MusicLibraryView(
          session: session,
          onCreateRecord: captured.add,
          recordsBuilder: records,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(
      () => session.importFiles([File('${root.path}/不存在.wav')]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('导入结果'), findsOneWidget);
    expect(find.text('不存在.wav'), findsOneWidget);
    expect(find.textContaining('不存在'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('收起导入结果'));
    await tester.pumpAndSettle();
    expect(find.textContaining('导入结果'), findsNothing);
  });

  testWidgets('editing a song keeps the managed copy and updates the list', (
    tester,
  ) async {
    await size(tester);
    await importSamples(tester);
    await tester.pumpWidget(
      wrap(
        MusicLibraryView(
          session: session,
          onCreateRecord: captured.add,
          recordsBuilder: records,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('歌曲操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑歌曲信息'));
    await tester.pumpAndSettle();
    expect(find.text('编辑歌曲信息'), findsOneWidget);

    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '改过的歌名');
    await tester.enterText(fields.at(1), '改过的歌手');
    await tester.tap(find.text('保存'));
    await settleIo(tester);

    expect(find.text('改过的歌名'), findsWidgets);
    expect(session.songs.first.reference.artist, '改过的歌手');
    expect(File('${root.path}/合成测试音 · 440Hz.wav').existsSync(), isTrue);
    await tester.pump(const Duration(seconds: 5)); // 提示自动消失
    expect(tester.takeException(), isNull);
  });

  testWidgets('removing a song explains it keeps the original file', (
    tester,
  ) async {
    await size(tester);
    await importSamples(tester);
    await tester.pumpWidget(
      wrap(
        MusicLibraryView(
          session: session,
          onCreateRecord: captured.add,
          recordsBuilder: records,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final source = File('${root.path}/合成测试音 · 440Hz.wav');

    await tester.tap(find.byTooltip('歌曲操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从曲库移除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('原文件不会被删除'), findsOneWidget);

    await tester.tap(find.text('移除'));
    await settleIo(tester);

    expect(session.songs, hasLength(1));
    expect(source.existsSync(), isTrue);
    await tester.pump(const Duration(seconds: 5)); // 提示自动消失
    expect(tester.takeException(), isNull);
  });
}

/// 可控制返回值与异常的系统文件选择器替身，代替真实平台实现。
final class ControlledPicker extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  PlatformException? failure;
  List<PlatformFile>? result;
  PlatformFile? singleResult;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (failure != null) throw failure!;
    return result ?? const [];
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (failure != null) throw failure!;
    return singleResult;
  }
}

/// 平台文件的最小替身：只有 name 与可选的本地路径有意义。
final class FakePlatformFile extends PlatformFile {
  FakePlatformFile({required this.name, this.filePath});

  @override
  final String name;
  final String? filePath;

  @override
  Uri get uri => filePath == null
      ? Uri.parse('content://pending/${Uri.encodeComponent(name)}')
      : Uri.file(filePath!);

  @override
  XFile get xFile => XFile(uri.toString());

  @override
  int? lengthSync() => filePath == null ? null : File(filePath!).lengthSync();

  @override
  Future<int?> length() async =>
      filePath == null ? null : File(filePath!).length();

  File get _local {
    final path = filePath;
    if (path == null) throw const FileSystemException('文件尚未保存到本机');
    return File(path);
  }

  @override
  Future<Uint8List> readAsBytes() => _local.readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() =>
      _local.openRead().map(Uint8List.fromList);
}
