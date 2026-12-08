import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_screen.dart';
import 'package:tianlai_music/src/music_session.dart';
import 'package:tianlai_music/src/music_widgets.dart';
import 'package:tianlai_music/src/player_screen.dart';
import 'package:tianlai_music/src/song.dart';

import 'support/fake_playback.dart';
import 'support/synthetic_audio.dart';

/// 宿主深海主题传给播放器的 ColorScheme 角色。
const _hostDeepSea = ColorScheme.dark(
  primary: Color(0xff67ccf2),
  onPrimary: Color(0xff040c18),
  primaryContainer: Color(0xff153152),
  onPrimaryContainer: Color(0xff67ccf2),
  surface: Color(0xff07172c),
  onSurface: Color(0xfff0f7fc),
  surfaceContainerLowest: Color(0xff07172c),
  surfaceContainerLow: Color(0xff07172c),
  surfaceContainer: Color(0xff040c18),
  surfaceContainerHigh: Color(0xff0e2847),
  surfaceContainerHighest: Color(0xff0e2847),
  onSurfaceVariant: Color(0xff8fb9d9),
  outline: Color(0x1affffff),
  outlineVariant: Color(0x1affffff),
  error: Color(0xffffb4ab),
  surfaceTint: Colors.transparent,
);

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Widget records(BuildContext context, SongReference song) =>
    Text('歌曲记录：${song.title}');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FakePlayback playback;
  late MusicSession session;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tianlai_a11y_test_');
    playback = FakePlayback();
    session = MusicSession(
      MusicLibrary(Directory('${root.path}/persistent')),
      playback,
      probe: (_) async => const Duration(seconds: 2),
    );
    await session.open();
  });

  tearDown(() async {
    session.dispose();
    playback.dispose();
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

  Future<void> size(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget wrap(
    Widget child, {
    double textScale = 1,
    bool reduceMotion = false,
    bool deepSea = false,
  }) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: deepSea ? _hostDeepSea : null),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
      ),
      child: inner ?? const SizedBox.shrink(),
    ),
    home: Scaffold(body: child),
  );

  testWidgets('空库首页在 1.3 与 2 倍字体下不溢出，导入入口可点', (tester) async {
    await size(tester);
    for (final scale in [1.0, 1.3, 2.0]) {
      await tester.pumpWidget(
        wrap(
          MusicLibraryView(
            session: session,
            onCreateRecord: (_) {},
            recordsBuilder: records,
          ),
          textScale: scale,
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull, reason: 'textScale $scale');
      expect(find.text('还没有本地音乐'), findsOneWidget);
      expect(
        find.text('导入本地音乐').hitTestable(),
        findsOneWidget,
        reason: 'textScale $scale',
      );
    }
  });

  testWidgets('加载中与打开失败都有可见反馈', (tester) async {
    await size(tester);
    final loading = Completer<MusicSession>();
    await tester.pumpWidget(
      wrap(
        MusicScreen(
          key: const ValueKey('loading'),
          storageDirectory: root,
          onCreateRecord: (_) {},
          recordsBuilder: records,
          sessionOpener: (_) => loading.future,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      wrap(
        MusicScreen(
          key: const ValueKey('failure'),
          storageDirectory: root,
          onCreateRecord: (_) {},
          recordsBuilder: records,
          sessionOpener: (_) =>
              Future<MusicSession>.error(const MusicFailure('目录不可读')),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('曲库暂时无法打开'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.textContaining('目录不可读'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('播放器在 1.3 与 2 倍字体下关键操作可达', (tester) async {
    await size(tester);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetPadding);
    await tester.runAsync(() async {
      await session.importFiles([await writeSyntheticWave(root, '字体歌')]);
      await session.select(0, play: true);
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      await tester.pumpWidget(
        wrap(
          MusicPlayerScreen(
            session: session,
            onCreateRecord: (_) {},
            recordsBuilder: records,
          ),
          textScale: scale,
          deepSea: true,
        ),
      );
      // 播放中圆盘持续旋转，不能用 pumpAndSettle。
      await tester.pump();

      expect(tester.takeException(), isNull, reason: 'textScale $scale');
      expect(find.text('字体歌'), findsWidgets);
      expect(
        find.byTooltip('为这首歌记一笔').hitTestable(),
        findsOneWidget,
        reason: 'textScale $scale',
      );
      expect(find.byType(Slider).hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(find.widgetWithText(TextButton, '歌词')).dy,
        lessThanOrEqualTo(820),
      );
      await tester.tap(find.byTooltip('为这首歌记一笔'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      for (final label in ['写一句', '录原音', '加照片']) {
        expect(
          find.widgetWithText(FilledButton, label).hitTestable(),
          findsOneWidget,
          reason: 'textScale $scale',
        );
      }
      expect(tester.takeException(), isNull, reason: 'textScale $scale');
      await tester.tap(find.byTooltip('关闭捕捉菜单'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }
  });

  testWidgets('播放器没有当前歌曲时给出可见下一步', (tester) async {
    await size(tester);
    await tester.pumpWidget(
      wrap(
        MusicPlayerScreen(
          session: session,
          onCreateRecord: (_) {},
          recordsBuilder: records,
        ),
        textScale: 2.0,
      ),
    );
    await tester.pump();
    expect(find.text('请先导入音乐'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入结果面板在 2 倍字体下仍可读', (tester) async {
    await size(tester);
    await tester.runAsync(
      () => session.importFiles([File('${root.path}/不存在.wav')]),
    );
    await tester.pumpWidget(
      wrap(
        MusicLibraryView(
          session: session,
          onCreateRecord: (_) {},
          recordsBuilder: records,
        ),
        textScale: 2.0,
      ),
    );
    await tester.pump();

    expect(find.textContaining('导入结果'), findsOneWidget);
    expect(find.text('不存在.wav'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('有歌首页在 2 倍字体下歌曲与操作菜单可达', (tester) async {
    await size(tester);
    await tester.runAsync(
      () async => session.importFiles([await writeSyntheticWave(root, '正常歌')]),
    );
    await tester.pumpWidget(
      wrap(
        MusicLibraryView(
          session: session,
          onCreateRecord: (_) {},
          recordsBuilder: records,
        ),
        textScale: 2.0,
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('正常歌').hitTestable(), findsWidgets);

    // 2 倍字体下歌曲列表要滚动才到达；滚动后操作菜单必须可点。
    await tester.scrollUntilVisible(
      find.byTooltip('歌曲操作').first,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.byTooltip('歌曲操作').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('减少动效时播放器直接显示内容且不做模糊', (tester) async {
    await size(tester);
    await tester.runAsync(() async {
      await session.importFiles([await writeSyntheticWave(root, '静态歌')]);
      await session.select(0, play: true);
    });
    await tester.pumpWidget(
      wrap(
        MusicPlayerScreen(
          session: session,
          onCreateRecord: (_) {},
          recordsBuilder: records,
        ),
        reduceMotion: true,
      ),
    );
    await tester.pump();

    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.text('静态歌'), findsWidgets);
    await tester.tap(find.byTooltip('为这首歌记一笔'));
    await tester.pump();
    expect(find.text('写一句').hitTestable(), findsOneWidget);
    expect(find.text('录原音').hitTestable(), findsOneWidget);
    expect(find.text('加照片').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('关闭捕捉菜单'));
    await tester.pump();
    expect(find.text('写一句'), findsNothing);
    final tab = find.widgetWithText(TextButton, '记录');
    expect(tester.getSize(tab).height, greaterThanOrEqualTo(48));
    await tester.tap(tab);
    await tester.pump();
    expect(find.text('歌曲记录：静态歌').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('元信息拼接跳过空艺人，不留下前导分隔符', () {
    expect(joinMeta(['', '0:02', '本地副本']), '0:02 · 本地副本');
    expect(joinMeta(['正在听', '']), '正在听');
    expect(joinMeta([null, '专辑']), '专辑');
    expect(joinMeta(['艺人', '专辑']), '艺人 · 专辑');
  });

  test('深海正文、辅助文字、错误和捕捉按钮达到对比度目标', () {
    const scheme = _hostDeepSea;
    for (final surface in [scheme.surface, scheme.surfaceContainerHigh]) {
      expect(_contrast(scheme.onSurface, surface), greaterThanOrEqualTo(7));
      expect(
        _contrast(scheme.onSurfaceVariant, surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(_contrast(scheme.error, surface), greaterThanOrEqualTo(4.5));
    }
    expect(
      _contrast(scheme.onPrimary, scheme.primary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(scheme.onSurface, scheme.primaryContainer),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('减少动效时播放器转场即时完成，背景不构建模糊层', (tester) async {
    late PageRoute<void> reducedRoute;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) {
              reducedRoute = musicPlayerRoute(
                context,
                (_) => const SizedBox.shrink(),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(reducedRoute.transitionDuration, Duration.zero);
    expect(reducedRoute.reverseTransitionDuration, Duration.zero);

    final cover = File('${root.path}/cover.png')
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
        ),
      );

    await tester.pumpWidget(
      wrap(CoverBackdrop(cover: cover), reduceMotion: true),
    );
    await tester.pump();
    expect(find.byType(ImageFiltered), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(wrap(CoverBackdrop(cover: cover)));
    await tester.pump();
    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
