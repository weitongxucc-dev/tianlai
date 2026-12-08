import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/recording/recording_controller.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/record_detail.dart';
import 'package:tianlai/ui/app_theme.dart';
import 'package:tianlai/ui/mini_player.dart';
import 'package:tianlai_music/tianlai_music.dart';

import 'record_music_navigation_test.dart' show writeSilentTrack;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('播放器按下记录时固定时间点，之后移动进度仍可按原曲找回', (tester) async {
    final root = await (await getTemporaryDirectory()).createTemp(
      'song-anchor-',
    );
    // Android accepts microphone sessions under files/recordings/<sessionId>.
    // Give each run its own database in the same parent used by the app.
    final support = await getApplicationSupportDirectory();
    final database = path.join(
      support.path,
      '${path.basename(root.path)}.sqlite',
    );
    final repo = await RecordRepository.open(database);
    Future<void> waitFor(Finder f, {int timeoutSeconds = 20}) async {
      final deadline = DateTime.now().add(Duration(seconds: timeoutSeconds));
      while (f.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        final error = find.byKey(const Key('recording-error'));
        if (error.evaluate().isNotEmpty) {
          fail('录音失败：${tester.widget<Text>(error).data}');
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: TianlaiHome(repository: repo, storageDirectory: root),
      ),
    );
    final music = find.byTooltip('音乐');
    await waitFor(music.hitTestable());
    await tester.tap(music);
    await waitFor(find.byType(MusicScreen));
    await waitFor(find.byType(MiniPlayerBar, skipOffstage: false));
    await tester.binding.handlePopRoute();
    await waitFor(find.byType(MiniPlayerBar));
    final session = tester
        .widget<MiniPlayerBar>(find.byType(MiniPlayerBar))
        .session;
    await session.importFiles([await writeSilentTrack(root)]);
    await session.select(0, play: true);
    final song = session.current!.reference;
    final playing = find.byTooltip('正在播放：${song.title}');
    await waitFor(playing);
    await tester.tap(playing);
    await waitFor(find.byType(MusicPlayerScreen));
    await session.toggle();
    await session.seek(const Duration(seconds: 26));
    final anchor = session.playback.position.inMilliseconds;
    expect(anchor, closeTo(26000, 100));
    final capture = find.byTooltip('为这首歌记一笔');
    await waitFor(capture);
    await tester.tap(capture);
    await waitFor(find.text('写文字'));
    await session.seek(const Duration(seconds: 5));
    await tester.tap(find.text('写文字'));
    await waitFor(find.text('写下这一刻'));
    await tester.enterText(find.byType(TextField).last, '隔离测试的听歌手记');
    await tester.tap(find.text('保存'));
    await waitFor(find.byType(RecordDetail));
    final saved = (await repo.list(songId: song.id)).single;
    expect(saved.song!.positionMs, anchor);
    debugPrint('SONG_TEXT_SAVED anchorMs=$anchor');

    await tester.binding.handlePopRoute();
    await waitFor(capture.hitTestable());
    await session.seek(const Duration(seconds: 36));
    await tester.tap(capture);
    await waitFor(find.text('录原音').hitTestable());
    await tester.tap(find.text('录原音'));
    final hold = find.byKey(const Key('hold-record'));
    final permission = find.byKey(const Key('microphone-permission'));
    final device = AndroidRecordingDevice();
    if (!await device.permission()) {
      await waitFor(permission.hitTestable());
      await tester.tap(permission);
      debugPrint('WAITING_FOR_MIC_PERMISSION');
      await waitFor(hold.hitTestable(), timeoutSeconds: 150);
    }
    await waitFor(hold.hitTestable());
    final touch = await tester.startGesture(tester.getCenter(hold));
    try {
      await waitFor(find.textContaining('正在录音 ·'));
      await tester.pump(const Duration(milliseconds: 1200));
    } finally {
      await touch.up();
    }
    final confirm = find.byKey(const Key('confirm-recording'));
    await waitFor(confirm);
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    final save = find.byTooltip('保存记录');
    await waitFor(save.hitTestable());
    await tester.tap(save);
    await waitFor(find.byType(RecordDetail));
    final voice = (await repo.list(
      songId: song.id,
    )).singleWhere((e) => e.id != saved.id);
    expect(voice.song!.positionMs, closeTo(36000, 100));
    final original = (await repo.recordings.forEntry(voice.id)).single;
    expect(original.durationMs, greaterThan(0));
    expect(await File(original.segments.first.path).length(), greaterThan(44));
    expect((await device.status())['state'], isNot('recording'));
    debugPrint(
      'SONG_VOICE_SAVED anchorMs=${voice.song!.positionMs} durationMs=${original.durationMs}',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await repo.close();
    final reopened = await RecordRepository.open(database);
    expect((await reopened.get(saved.id)).song!.positionMs, anchor);
    expect(
      (await reopened.get(voice.id)).song!.positionMs,
      voice.song!.positionMs,
    );
    final restoredAudio = (await reopened.recordings.forEntry(voice.id)).single;
    expect(restoredAudio.segments.first.digest, original.segments.first.digest);
    expect(await reopened.list(songId: song.id), hasLength(2));
    await reopened.close();
    debugPrint('SONG_CAPTURE_REOPENED text=1 audio=1');
  });
}
