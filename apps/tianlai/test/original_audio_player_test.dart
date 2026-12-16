import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/media/audio_stop_recovery.dart';
import 'package:tianlai/media/original_audio_device.dart';
import 'package:tianlai/media/original_audio_player.dart';
import 'package:tianlai/media/recording_store.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai_music/tianlai_music.dart';

class NativeTestPlayer implements OriginalAudioDevice {
  final events = StreamController<OriginalAudioStatus>.broadcast(sync: true);
  bool nativePlaying = false;
  bool failPause = false;
  bool failDispose = false;
  int starts = 0;
  int? requestedIndex;
  int requestedMs = 0;
  Completer<void>? loadGate;
  Completer<void>? disposeGate;
  Object? loadFailure;

  @override
  Stream<OriginalAudioStatus> get states => events.stream;
  @override
  Future<void> load(
    List<String> paths, {
    int? index,
    int positionMs = 0,
  }) async {
    requestedIndex = index;
    requestedMs = positionMs;
    if (loadFailure case final Object failure) throw failure;
    await loadGate?.future;
  }

  @override
  Future<void> play() async {
    nativePlaying = true;
    starts++;
    events.add(const OriginalAudioStatus(state: 'playing', playing: true));
  }

  @override
  Future<void> pause() async {
    events.add(const OriginalAudioStatus(state: 'paused', playing: false));
    if (failPause) throw StateError('native pause failed');
    nativePlaying = false;
  }

  @override
  Future<void> dispose() async {
    await disposeGate?.future;
    if (failDispose) {
      throw StateError('native release failed: /fake/private.wav');
    }
    nativePlaying = false;
  }
}

class PlaybackTestPause implements MusicRecordingPause {
  final releases = <bool>[];
  @override
  Duration? get position => null;
  @override
  SongReference? get song => null;
  @override
  Future<void> release({bool resumeIfUnchanged = true}) async {
    releases.add(resumeIfUnchanged);
  }
}

void main() {
  tearDown(() => expect(AudioStopRecovery.pending.value, isNull));
  final recording = RecordingDraft(
    id: 'audio',
    record: RecordDraft(
      id: 'draft',
      scope: 'audio',
      kind: DraftKind.create,
      entryId: 'entry',
      targetId: null,
      baseRevision: null,
      occurredAt: DateTime(2026),
    ),
    status: 'ready',
    message: null,
    segments: const [
      AudioOriginal(
        path: '/isolated/test.wav',
        bytes: 32044,
        digest: 'test',
        durationMs: 1000,
        ordinal: 0,
      ),
    ],
  );

  Future<void> start(
    WidgetTester tester,
    NativeTestPlayer player,
    PlaybackTestPause lease,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AudioStopRecoveryNotice(child: child!),
        home: Scaffold(
          body: OriginalAudioPlayer(
            recording: recording,
            player: player,
            pauseMusic: () async => lease,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('回听原音'));
    await tester.pump();
    expect(player.nativePlaying, isTrue);
  }

  testWidgets('原音拖动跨片段，暂停预选不抢占，播放中换段不释放音乐', (tester) async {
    final player = NativeTestPlayer();
    final lease = PlaybackTestPause();
    final multi = RecordingDraft(
      id: recording.id,
      record: recording.record,
      status: 'ready',
      message: null,
      segments: [
        for (var i = 0; i < 2; i++)
          AudioOriginal(
            path: '/isolated/$i.wav',
            bytes: 320044,
            digest: 'test$i',
            durationMs: 10000,
            ordinal: i,
          ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OriginalAudioPlayer(
            recording: multi,
            player: player,
            pauseMusic: () async => lease,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('original-chapters')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('original-part-1')));
    await tester.pumpAndSettle();
    expect(player.starts, 0);
    expect(find.text('00:10'), findsOneWidget);
    expect(find.text('第 2 / 2 段'), findsOneWidget);
    final slider = find.byKey(const Key('original-wave-seek'));
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.left + rect.width * .75, rect.center.dy));
    await tester.pump();
    expect(player.starts, 0);
    expect(find.text('00:15'), findsOneWidget);
    await tester.tap(find.byTooltip('回听原音'));
    await tester.pump();
    expect(player.requestedIndex, 1);
    expect(player.requestedMs, 5000);
    player.events.add(
      const OriginalAudioStatus(
        state: 'playing',
        playing: true,
        index: 1,
        positionMs: 2000,
      ),
    );
    await tester.pump();
    expect(find.text('00:12'), findsOneWidget);
    await tester.tap(find.byTooltip('后退 5 秒'));
    await tester.pump();
    expect(player.requestedIndex, 0);
    expect(player.requestedMs, 7000);
    expect(player.starts, 2);
    expect(lease.releases, isEmpty);
    await tester.tap(find.byTooltip('暂停原音'));
    await tester.pump();
    expect(lease.releases, [true]);
  });

  testWidgets('Dart 乐观暂停但 native 暂停失败，不能解除音乐占用', (tester) async {
    final player = NativeTestPlayer()..failPause = true;
    final lease = PlaybackTestPause();
    await start(tester, player, lease);
    await tester.tap(find.byTooltip('暂停原音'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(player.nativePlaying, isTrue);
    expect(lease.releases, isEmpty);
    expect(find.text('确认停止音频'), findsOneWidget);
    expect(find.textContaining('native pause failed'), findsNothing);
    expect(AudioStopRecovery.pending.value, isNotNull);
    player.failPause = false;
    await OriginalAudioPlayer.stopActive();
    await tester.pumpWidget(const SizedBox());
    expect(lease.releases, [false]);
    await player.events.close();
  });

  testWidgets('页面销毁须等 native dispose 确认后才解除音乐占用', (tester) async {
    final player = NativeTestPlayer()..disposeGate = Completer<void>();
    final lease = PlaybackTestPause();
    await start(tester, player, lease);
    await tester.pumpWidget(const SizedBox());
    expect(player.nativePlaying, isTrue);
    expect(lease.releases, isEmpty);
    player.disposeGate!.complete();
    await tester.pump();
    expect(player.nativePlaying, isFalse);
    expect(lease.releases, [false]);
    await player.events.close();
  });

  testWidgets('原生释放失败且仍播放，离开后仍可显式恢复', (tester) async {
    final player = NativeTestPlayer()..failDispose = true;
    final lease = PlaybackTestPause();
    await start(tester, player, lease);
    await tester.pumpWidget(
      MaterialApp(
        home: const Scaffold(body: Text('已返回记录')),
        builder: (context, child) => AudioStopRecoveryNotice(child: child!),
      ),
    );
    await tester.pump();
    expect(player.nativePlaying, isTrue);
    expect(lease.releases, isEmpty);
    expect(find.text('确认停止音频'), findsOneWidget);
    await tester.tap(find.text('确认停止音频'));
    await tester.pump();
    expect(lease.releases, isEmpty);
    expect(find.textContaining('原音可能还在播放'), findsOneWidget);
    expect(find.textContaining('private.wav'), findsNothing);
    expect(tester.takeException(), isNull);
    player.failDispose = false;
    await tester.tap(find.text('确认停止音频'));
    await tester.pump();
    expect(player.nativePlaying, isFalse);
    expect(lease.releases, [false]);
    expect(find.text('确认停止音频'), findsNothing);
    await player.events.close();
  });

  testWidgets('播放状态错误不显示设备消息，确认停止后可继续回听', (tester) async {
    final player = NativeTestPlayer();
    final lease = PlaybackTestPause();
    await start(tester, player, lease);
    player.events.add(
      const OriginalAudioStatus(
        state: 'error',
        playing: true,
        message: '播放器 (-38/0) /fake/private.wav',
      ),
    );
    await tester.pump();
    expect(find.byTooltip('确认停止原音'), findsOneWidget);
    expect(find.textContaining('原音可能还在播放'), findsWidgets);
    expect(find.textContaining('private.wav'), findsNothing);
    expect(find.textContaining('-38/0'), findsNothing);
    expect(lease.releases, isEmpty);
    await tester.tap(find.text('确认停止音频'));
    await tester.pump();
    expect(find.textContaining('原音可能还在播放'), findsNothing);
    expect(find.byTooltip('回听原音'), findsOneWidget);
    expect(lease.releases, [false]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await player.events.close();
  });

  testWidgets('原件在准备时丢失，提示恢复且可在原处回听', (tester) async {
    final player = NativeTestPlayer()
      ..loadFailure = PlatformException(
        code: 'original_audio',
        message: '原音文件无效或缺失',
        details: '/fake/private.wav',
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OriginalAudioPlayer(
            recording: recording,
            player: player,
            pauseMusic: () async => PlaybackTestPause(),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('回听原音'));
    await tester.pump();
    expect(find.textContaining('请恢复原件后重试'), findsOneWidget);
    expect(find.textContaining('original_audio'), findsNothing);
    expect(find.textContaining('private.wav'), findsNothing);
    expect(player.starts, 0);
    player.loadFailure = null;
    await tester.tap(find.byTooltip('回听原音'));
    await tester.pump();
    expect(player.nativePlaying, isTrue);
    expect(find.textContaining('请恢复原件后重试'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await player.events.close();
  });

  testWidgets('准备音频尚未完成就退出，迟到的加载不会启动播放', (tester) async {
    final player = NativeTestPlayer()..loadGate = Completer<void>();
    final lease = PlaybackTestPause();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OriginalAudioPlayer(
            recording: recording,
            player: player,
            pauseMusic: () async => lease,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('回听原音'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    player.loadGate!.complete();
    await tester.pump();
    expect(player.starts, 0);
    expect(lease.releases, [false]);
    expect(tester.takeException(), isNull);
    await player.events.close();
  });
}
