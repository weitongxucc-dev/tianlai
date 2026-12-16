import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/ai/ai_config_screen.dart';
import 'package:tianlai/album/album_screen.dart';
import 'package:tianlai/album/album_stories.dart';
import 'package:crypto/crypto.dart';
import 'package:tianlai/companion/archive_screen.dart';
import 'package:tianlai/main.dart' show TianlaiHome;
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/recording/recording_controller.dart';
import 'package:tianlai/recording/recording_screen.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai/voice/voice_screen.dart';
import 'package:tianlai_music/tianlai_music.dart';
import 'package:tianlai_music/src/music_library.dart';
import 'package:tianlai_music/src/music_screen.dart';
import 'package:tianlai_music/src/playlist_screen.dart';
import '../../../packages/tianlai_music/test/support/fake_playback.dart';
import '../../../packages/tianlai_music/test/support/synthetic_audio.dart';
import 'companion_test_support.dart';

void main() {
  sqfliteFfiInit();
  testWidgets(
    'twenty editorial routes render at 390dp and reader excludes private families',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const inbox = MethodChannel('app.yanzhen.tianlai/share');
      final channels =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      channels.setMockMethodCallHandler(inbox, (call) async {
        if (call.method == 'takePending') return <Object?>[];
        throw UnsupportedError(call.method);
      });
      addTearDown(() => channels.setMockMethodCallHandler(inbox, null));
      channels.setMockMethodCallHandler(AndroidRecordingDevice.channel, (
        call,
      ) async {
        if (call.method == 'permission' || call.method == 'requestPermission') {
          return false;
        }
        throw UnsupportedError(call.method);
      });
      addTearDown(
        () => channels.setMockMethodCallHandler(
          AndroidRecordingDevice.channel,
          null,
        ),
      );
      final boundary = GlobalKey();
      const folder = String.fromEnvironment('EDITORIAL_CAPTURES');
      final temp = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('tianlai-editorial-'),
      ))!;
      final db = (await tester.runAsync(
        () => RecordRepository.open(
          '${temp.path}/db',
          factory: databaseFactoryFfiNoIsolate,
        ),
      ))!;
      final now = DateTime.now();
      final playback = FakePlayback();
      late MusicSession music;
      await tester.runAsync(() async {
        for (final font in [
          ('MiSans', 'MiSansVF'),
          ('Noto Sans SC', 'notosanssc'),
          ('Noto Serif SC', 'notoserifsc'),
          ('JetBrains Mono', 'jetbrainsmono'),
          // Widget tests otherwise render the generic monospace family as blocks.
          ('monospace', 'jetbrainsmono'),
        ]) {
          await (FontLoader(font.$1)..addFont(
                File(
                  'assets/fonts/${font.$2}.ttf',
                ).readAsBytes().then(ByteData.sublistView),
              ))
              .load();
        }
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        await insertRecord(
          db,
          id: 'shared',
          createdAt: now,
          title: '合成测试记录',
          body: '仅用于页面验收。',
        );
        await insertRecord(
          db,
          id: 'private',
          createdAt: now,
          title: '私密记录哨兵',
          forXiaotong: false,
        );
        await insertRecord(
          db,
          id: 'child',
          createdAt: now,
          parentId: 'private',
          title: '隐藏补充哨兵',
        );
        await db.album.configureBirthDate(DateTime(now.year - 6));
        final plate = await insertPhoto(db, id: 'plate', capturedAt: now);
        await AlbumStories(db.database).save(
          title: '合成验收成长册',
          pages: [(photoId: plate.id, caption: '合成验收图注')],
        );
        await db.ai.saveText(
          'shared',
          original: '合成测试转写文字。',
          pending: '合成待确认文字。',
        );
        final store = LifeStore(db.database, db.attachments);
        await store.saveWeight(now, 65.4);
        await store.saveSteps(now, 8200);
        await store.saveBloodPressure(
          now,
          systolic: 120,
          diastolic: 80,
          pulse: 70,
        );
        // The library's write queue must start in the same real async zone as open().
        music = MusicSession(
          MusicLibrary(temp),
          playback,
          probe: (_) async => const Duration(seconds: 2),
        );
        await music.open();
        await music.importFiles([await writeSyntheticWave(temp, '合成音频')]);
        await music.createPlaylist('验收歌单');
      });
      final entry = (await tester.runAsync(() => db.get('shared')))!;
      final photo = (await tester.runAsync(db.album.list))!.single;
      Future<void> disposeFixture() async {
        music.dispose();
        playback.dispose();
        await music.library.pendingWrites;
        await db.close();
        await temp.delete(recursive: true);
      }

      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> show(
        Widget page, {
        bool dark = false,
        bool detail = false,
      }) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              key: UniqueKey(),
              debugShowCheckedModeBanner: false,
              theme: buildTheme(
                brightness: dark ? Brightness.dark : Brightness.light,
              ),
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('zh', 'CN')],
              // A detail screen mounted as home loses its automatic BackButton.
              home: detail ? const Scaffold() : page,
              initialRoute: detail ? '/detail' : '/',
              routes: {if (detail) '/detail': (_) => page},
            ),
          ),
        );
        await settle();
        if (detail) {
          expect(
            (page is RecordingScreen
                    ? find.byTooltip('返回并保留原音')
                    : find.byType(BackButton))
                .hitTestable(),
            findsOneWidget,
            reason: page.runtimeType.toString(),
          );
        }
      }

      Future<void> check(String page) async {
        debugPrint('Checking editorial page $page');
        expect(tester.takeException(), isNull, reason: page);
        expect(
          find.textContaining('MissingPluginException'),
          findsNothing,
          reason: page,
        );
        expect(find.byType(Scaffold), findsWidgets, reason: page);
        if (folder.isEmpty) return;
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          await Directory(folder).create(recursive: true);
          await File(
            '$folder/$page.png',
          ).writeAsBytes(bytes.buffer.asUint8List());
          image.dispose();
        });
      }

      Future<void> home(String tab) async {
        await show(
          TianlaiHome(
            repository: db,
            storageDirectory: temp,
            initializePlayback: () async {},
          ),
        );
        if (tab != '陪伴') {
          await tester.tap(find.text(tab).last);
          await settle();
        }
      }

      await home('陪伴');
      await check('01');
      await tester.tap(find.byTooltip('继续对话'));
      await settle();
      await tester.enterText(find.byType(TextField).last, '合成测试');
      await tester.pump();
      await tester.tap(find.byTooltip('发送'));
      // SQLite runs in real time; under a parallel suite the reply may take
      // longer than a route animation. Wait for the actual cited reply.
      final citation = find.textContaining('来源：');
      for (var i = 0; i < 25 && citation.evaluate().isEmpty; i++) {
        await settle();
      }
      expect(citation, findsOneWidget);
      await check('1.1');
      await tester.tap(find.byType(BackButton));
      await settle();
      for (final scale in [1.0, 1.3, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await show(AiConfigScreen(repository: db), detail: true);
        expect(find.text('谁来处理'), findsOneWidget);
        await check('ai-config-$scale');
        await show(RecordingScreen(repository: db), detail: true);
        await tester.tap(find.byKey(const Key('microphone-permission')));
        await settle();
        expect(find.textContaining('未获得麦克风权限'), findsOneWidget);
        await check('recording-$scale');
        await show(VoiceScreen(repository: db), detail: true);
        await check(scale == 1 ? '1.2' : 'voice-$scale');
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await show(ArchiveScreen(repository: db), detail: true);
      await check('1.3');
      await tester.tap(find.text('留给未来预览'));
      await settle();
      await check('1.4');
      expect(find.text('私密记录哨兵'), findsNothing);
      expect(find.text('隐藏补充哨兵'), findsNothing);
      expect(find.text('合成测试记录'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await home('我的');
      await tester.scrollUntilVisible(
        find.text('全部手札记录'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle();
      await tester.tap(find.text('全部手札记录'));
      await settle();
      await check('02');
      await tester.tap(find.byKey(const Key('new-record')));
      await settle();
      await check('2.1');
      await tester.tap(find.text('草稿箱'));
      await settle();
      expect(find.text('还没有未完成的草稿。'), findsOneWidget);
      await show(RecordDetail(repository: db, entryId: entry.id), detail: true);
      await check('2.2');
      await tester.enterText(find.byType(TextField).last, '追加验收');
      await tester.pump();
      await tester.tap(find.byTooltip('发送补充'));
      await settle();
      expect(
        (await tester.runAsync(() => db.additions(entry.id)))!.single.body,
        '追加验收',
      );
      await tester.tap(find.byTooltip('录音与转写对照'));
      await settle();
      expect(find.text('确认写入润色版'), findsOneWidget);
      await check('2.3');
      await home('我的');
      await tester.tap(find.text('成长相册'));
      await settle();
      await check('03');
      final addPhoto = find.byKey(const Key('album-add-photo'));
      final button = tester.widget<FloatingActionButton>(addPhoto);
      final bounds = tester.getRect(addPhoto);
      final outline =
          (button.shape ??
                  Theme.of(
                    tester.element(addPhoto),
                  ).floatingActionButtonTheme.shape)!
              .getOuterPath(bounds);
      for (final control in [
        find.text('添加照片'),
        find.byIcon(Icons.add_photo_alternate_outlined),
      ]) {
        final child = tester.getRect(
          find.descendant(of: addPhoto, matching: control),
        );
        expect(outline.contains(child.centerLeft), isTrue);
        expect(outline.contains(child.centerRight), isTrue);
      }
      const ch = MethodChannel('app.yanzhen.tianlai/attachments');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      // Model the native picker boundary: two distinct new files (one has
      // a capture date) plus an existing photo's exact bytes.
      final selected = (await tester.runAsync(() async {
        final items = <Map<String, Object>>[];
        for (final (i, color) in [Colors.blue, Colors.cyan].indexed) {
          final recorder = ui.PictureRecorder();
          Canvas(recorder).drawColor(color, BlendMode.src);
          final picture = recorder.endRecording();
          final img = await picture.toImage(32, 24);
          final bytes = (await img.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
          img.dispose();
          picture.dispose();
          final path = '${temp.path}/candidate-$i.png';
          await File(path).writeAsBytes(bytes);
          items.add({
            'id': 'candidate-$i',
            'kind': 'image',
            'path': path,
            'mime': 'image/png',
            'bytes': bytes.length,
            'sha256': sha256.convert(bytes).toString(),
            'displayName': i == 0 ? '带日期.png' : '无日期.png',
            'width': 32,
            'height': 24,
            'durationMs': 0,
            if (i == 0) 'capturedDate': '2024-05-01',
          });
        }
        items.add({
          'id': 'repeat',
          'kind': 'image',
          'path': photo.media.path,
          'mime': 'image/png',
          'bytes': photo.media.bytes,
          'sha256': photo.media.sha256,
          'displayName': '相同内容.png',
          'width': 1,
          'height': 1,
          'durationMs': 0,
          'capturedDate': '2024-05-02',
        });
        return items;
      }))!;
      messenger.setMockMethodCallHandler(ch, (call) async {
        if (call.method != 'pickMultiple') throw UnsupportedError(call.method);
        return {'items': selected, 'failed': 0};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(ch, null));
      await tester.tap(find.byKey(const Key('album-add-photo')));
      await settle();
      await check('3.1');
      expect(find.text('缺少拍摄日期'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settle();
      await show(
        AlbumPhotoDetail(repository: db, photoId: photo.id),
        detail: true,
      );
      await check('3.2');
      expect(find.text('白昼'), findsNothing);
      expect(find.text('暗房'), findsNothing);
      await tester.tap(find.byKey(const Key('make-quote-card')));
      await settle();
      await check('3.3');
      await home('我的');
      await tester.tap(find.text('成长相册'));
      await settle();
      await tester.tap(find.byTooltip('成长故事'));
      await settle();
      await tester.tap(find.text('合成验收成长册'));
      await settle();
      expect(find.text('编辑故事'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      await check('3.4');
      await tester.tap(find.byTooltip('从故事移除'));
      await settle();
      await tester.tap(find.text('保存'));
      await settle();
      expect(find.text('请填写故事标题并选择照片。'), findsOneWidget);
      await tester.tap(find.text('选入照片'));
      await settle();
      await tester.tap(find.text('plate.png'));
      await settle();
      expect(find.text('请填写故事标题并选择照片。'), findsNothing);
      expect(find.text('合成验收图注'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '河边的一天');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await settle();
      expect(find.text('继续编辑'), findsOneWidget);
      await tester.tap(find.text('继续编辑'));
      await settle();
      expect(find.text('河边的一天'), findsOneWidget);
      await tester.tap(find.text('解散故事'));
      await settle();
      await tester.tap(find.text('取消'));
      await settle();
      expect(find.text('河边的一天'), findsOneWidget);
      final saveStory = tester.getCenter(find.text('保存').hitTestable());
      await tester.tapAt(saveStory);
      await tester.tapAt(saveStory);
      await settle();
      final story = (await tester.runAsync(
        () => AlbumStories(db.database).list(),
      ))!.single;
      expect(story.title, '河边的一天');
      expect(story.revision, 2);
      expect(story.pages.single.caption, '合成验收图注');
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.tap(find.text('河边的一天'));
      await settle();
      await check('story-large');
      expect(find.text('保存').hitTestable(), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settle();
      expect(find.byType(AlertDialog), findsNothing);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await home('生活');
      await check('04');
      await tester.tap(find.byTooltip('指标录入'));
      await settle();
      await check('4.1');
      await show(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: MusicLibraryView(
                      session: music,
                      onCreateRecord: (_) {},
                      recordsBuilder: (_, _) => const SizedBox(),
                    ),
                  ),
                ),
              ),
              child: const Text('进入曲库'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('进入曲库'));
      await settle();
      expect(find.byType(BackButton).hitTestable(), findsOneWidget);
      await check('05');
      await tester.tap(find.byTooltip('音乐来源与导入'));
      await settle();
      await check('5.2');
      await tester.binding.handlePopRoute();
      await settle();
      await tester.tap(find.byType(BackButton));
      await settle();
      expect(find.text('进入曲库'), findsOneWidget);
      await show(
        MusicPlaylistScreen(
          session: music,
          playlistId: music.customPlaylists.single.id,
          onOpenPlayer: () {},
        ),
        detail: true,
      );
      await check('5.1');
      await tester.tap(find.textContaining('播放队列 ('));
      await tester.pump();
      expect(find.text('合成音频'), findsOneWidget);
      await show(
        MusicPlayerScreen(
          session: music,
          onCreateRecord: (_) {},
          recordsBuilder: (_, _) => const SizedBox(),
        ),
        dark: true,
      );
      await check('06');
      await tester.pumpWidget(const SizedBox());
      await settle();
      debugPrint('Closing viewport fixture');
      await tester.runAsync(disposeFixture);
      debugPrint('Viewport fixture closed');
    },
  );
}
