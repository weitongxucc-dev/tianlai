import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/media/recording_store.dart';
import 'package:tianlai/media/audio_stop_recovery.dart';
import 'package:tianlai/recording/recording_controller.dart';
import 'package:tianlai/recording/recording_screen.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai_music/tianlai_music.dart';

class TestDevice implements RecordingDevice {
  bool allowed = true;
  Completer<void>? startGate;
  bool failStart = false;
  bool platformStartError = false;
  bool recordingDespiteStartError = false;
  bool failInterrupt = false;
  bool failStatus = false;
  String? interruptState;
  String? id;
  String state = 'idle';
  final actions = <String>[];
  @override
  Future<bool> permission({bool request = false}) async => allowed;
  @override
  Future<Map<String, dynamic>> status() async {
    if (failStatus) throw StateError('native status unavailable');
    return {'id': id, 'state': state, 'durationMs': 0, 'level': 0.0};
  }

  @override
  Future<Map<String, dynamic>> command(
    String action,
    String sessionId,
    String directory,
  ) async {
    actions.add(action);
    id = sessionId;
    if (action == 'start') await startGate?.future;
    if (action == 'start' && failStart) {
      state = recordingDespiteStartError ? 'recording' : 'failed';
      if (platformStartError) throw PlatformException(code: 'start');
      throw StateError('native start failed');
    }
    if (action == 'interrupt' && failInterrupt) {
      throw StateError('native interrupt failed');
    }
    state = switch (action) {
      'start' || 'resume' => 'recording',
      'pause' => 'paused',
      'stop' => 'ready',
      _ => interruptState ?? 'interrupted',
    };
    return status();
  }
}

class TestPause implements MusicRecordingPause {
  final releases = <bool>[];
  @override
  Duration? get position => const Duration(seconds: 86);
  @override
  SongReference? get song =>
      const SongReference(id: 'playing', title: '当前测试歌', artist: '合成音频');
  @override
  Future<void> release({bool resumeIfUnchanged = true}) async {
    releases.add(resumeIfUnchanged);
  }
}

class FailingRecordingStore extends RecordingStore {
  FailingRecordingStore(RecordingStore store)
    : super(store.database, store.directory);

  @override
  Future<RecordingDraft> reconcile(
    String id, {
    bool processEnded = false,
  }) async {
    throw const FileSystemException('Storage unavailable');
  }
}

void main() {
  sqfliteFfiInit();
  late Directory temporary;
  late RecordRepository repository;
  late TestDevice device;
  late TestPause lease;
  late RecordingController controller;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('tianlai-gesture-test-');
    repository = await RecordRepository.open(
      path.join(temporary.path, 'records.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    device = TestDevice();
    lease = TestPause();
    controller = RecordingController(
      store: repository.recordings,
      device: device,
      pauseMusic: () async => lease,
    );
  });
  tearDown(() async {
    expect(AudioStopRecovery.pending.value, isNull);
    await repository.close();
    await temporary.delete(recursive: true);
  });

  test('拒绝权限不会暂停音乐；正常结束释放一次且歌曲固定', () async {
    device.allowed = false;
    await controller.initialize();
    await expectLater(controller.start(), throwsA(anything));
    expect(device.actions, isEmpty);
    expect(lease.releases, isEmpty);
    device.allowed = true;
    await controller.start();
    expect(controller.draft!.record.song!.id, 'playing');
    expect(controller.draft!.record.song!.positionMs, 86000);
    await controller.change('stop');
    expect(lease.releases, [true]);
    await controller.leave();
    expect(lease.releases, [true]);
    controller.dispose();
  });

  test('从指定歌曲打开后切歌，录音保留入口的歌曲和位置', () async {
    controller.dispose();
    const original = SongSnapshot(
      id: 'first',
      title: '第一首',
      artist: '',
      positionMs: 86000,
    );
    controller = RecordingController(
      store: repository.recordings,
      song: original,
      device: device,
      pauseMusic: () async => lease,
    );
    await controller.initialize();
    await controller.start();
    expect(controller.draft!.record.song!.toJson(), original.toJson());
    await controller.change('stop');
    controller.dispose();
  });

  test('系统打断或离开录音页不自动恢复音乐', () async {
    await controller.initialize();
    await controller.start();
    await controller.leave();
    expect(device.actions, ['start', 'interrupt']);
    expect(lease.releases, [false]);
    controller.dispose();
  });

  test('启动失败释放音乐且不自动重试录音', () async {
    device.failStart = true;
    await controller.initialize();
    await expectLater(controller.start(), throwsStateError);
    expect(device.actions, ['start']);
    expect(lease.releases, [true]);
    expect((await repository.recordings.pending()).single.status, 'failed');
    controller.dispose();
  });

  test('结束时整理失败也释放音乐，且不自动播放', () async {
    controller.dispose();
    controller = RecordingController(
      store: FailingRecordingStore(repository.recordings),
      device: device,
      pauseMusic: () async => lease,
    );
    await controller.initialize();
    await controller.start();
    await expectLater(
      controller.change('stop'),
      throwsA(isA<FileSystemException>()),
    );
    expect(lease.releases, [false]);
    await controller.leave();
    expect(lease.releases, [false]);
    controller.dispose();
  });

  test('启动结果丢失且中断失败时，真实采集未停不得解除音乐占用', () async {
    device.failStart = true;
    device.recordingDespiteStartError = true;
    device.failInterrupt = true;
    await controller.initialize();
    await expectLater(controller.start(), throwsStateError);
    expect(device.state, 'recording');
    expect(controller.message, contains('麦克风可能仍在采集'));
    expect(controller.message, isNot(contains('native')));
    expect(lease.releases, isEmpty);
    device.failInterrupt = false;
    await controller.leave();
    expect(device.state, 'interrupted');
    expect(lease.releases, [false]);
    controller.dispose();
  });

  test('离开时仍在采集的非终态不能释放；销毁后保留恢复 owner', () async {
    await controller.initialize();
    await controller.start();
    device.interruptState = 'stopping';
    await expectLater(controller.leave(), throwsA(anything));
    expect(lease.releases, isEmpty);
    expect(controller.stopUnconfirmed, isTrue);
    controller.dispose();
    expect(AudioStopRecovery.pending.value?.owner, same(controller));
    device.interruptState = null;
    await AudioStopRecovery.pending.value!.confirmStop();
    expect(lease.releases, [false]);
  });

  test('原生 start 错误不是拒绝启动证明，仍采集时保留占用', () async {
    device.failStart = true;
    device.platformStartError = true;
    device.recordingDespiteStartError = true;
    device.failInterrupt = true;
    await controller.initialize();
    await expectLater(controller.start(), throwsA(isA<PlatformException>()));
    expect(device.state, 'recording');
    expect(lease.releases, isEmpty);
    device.failInterrupt = false;
    await AudioStopRecovery.pending.value!.confirmStop();
    expect(lease.releases, [false]);
    controller.dispose();
  });

  test('状态不可读且中断失败，保留音乐占用直到显式确认', () async {
    await controller.initialize();
    await controller.start();
    device.failStatus = true;
    device.failInterrupt = true;
    await expectLater(controller.leave(), throwsStateError);
    expect(lease.releases, isEmpty);
    expect(device.state, 'recording');
    device.failStatus = false;
    device.failInterrupt = false;
    await AudioStopRecovery.pending.value!.confirmStop();
    expect(lease.releases, [false]);
    controller.dispose();
  });

  test('等待音乐占用期间关闭页面，不再启动麦克风', () async {
    controller.dispose();
    final gate = Completer<MusicRecordingPause>();
    controller = RecordingController(
      store: repository.recordings,
      device: device,
      pauseMusic: () => gate.future,
    );
    await controller.initialize();
    final starting = controller.start();
    await Future<void>.delayed(Duration.zero);
    controller.dispose();
    final rejected = expectLater(starting, throwsA(anything));
    gate.complete(lease);
    await rejected;
    expect(device.actions, isEmpty);
    expect(lease.releases, [false]);
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RecordingScreen(repository: repository, controller: controller),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }

  Future<void> waitUntil(WidgetTester tester, bool Function() ready) async {
    for (var attempt = 0; attempt < 100 && !ready(); attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(ready(), isTrue);
  }

  testWidgets('启动尚未返回就松手，也会结束且不偷录', (tester) async {
    device.startGate = Completer<void>();
    await show(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('hold-record'))),
    );
    await tester.pump();
    await gesture.up();
    await waitUntil(tester, () => device.actions.isNotEmpty);
    device.startGate!.complete();
    await waitUntil(tester, () => controller.state == 'ready');
    await tester.pump();
    expect(device.actions, ['start', 'stop']);
    expect(controller.state, 'ready');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('上滑锁定后松手继续，可暂停继续；取消确认可返回录音', (tester) async {
    await show(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('hold-record'))),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, -100));
    await tester.pump();
    await waitUntil(tester, () => controller.state == 'recording');
    await gesture.up();
    await tester.pump();
    expect(device.actions, ['start']);
    await tester.tap(find.byKey(const Key('pause-recording')));
    await tester.pump();
    expect(controller.state, 'paused');
    await tester.tap(find.byKey(const Key('pause-recording')));
    await tester.pump();
    expect(controller.state, 'recording');
    await tester.ensureVisible(find.byKey(const Key('cancel-recording')));
    await tester.tap(find.byKey(const Key('cancel-recording')));
    await tester.pumpAndSettle();
    expect(controller.state, 'paused');
    await tester.tap(find.text('返回录音'));
    await tester.pumpAndSettle();
    expect(controller.state, 'recording');
    await tester.runAsync(controller.leave);
    await tester.pumpWidget(const SizedBox());
  });
}
