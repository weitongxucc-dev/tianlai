import 'dart:async';

import 'package:flutter/material.dart';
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
  Completer<void>? loadGate;
  Completer<void>? disposeGate;

  @override
  Stream<OriginalAudioStatus> get states => events.stream;
  @override
  Future<void> load(List<String> paths) async => loadGate?.future;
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
    if (failDispose) throw StateError('native release failed');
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
    expect(tester.takeException(), isNull);
    player.failDispose = false;
    await tester.tap(find.text('确认停止音频'));
    await tester.pump();
    expect(player.nativePlaying, isFalse);
    expect(lease.releases, [false]);
    expect(find.text('确认停止音频'), findsNothing);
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
