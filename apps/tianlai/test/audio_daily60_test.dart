import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/media/original_audio_player.dart';
import 'package:tianlai/media/recording_store.dart';
import 'package:tianlai/recording/recording_controller.dart';
import 'package:tianlai/records/record_repository.dart';

import 'recording_controller_test.dart' show TestDevice, TestPause;
import 'recording_store_test.dart' show audioDraft, writeTestWav;

class _DelayedRecorder extends TestDevice {
  final sampled = Completer<void>();
  final deliver = Completer<void>();

  @override
  Future<Map<String, dynamic>> status() async {
    final snapshot = await super.status();
    if (state == 'recording' && !sampled.isCompleted && waitForPoll) {
      sampled.complete();
      await deliver.future;
    }
    return snapshot;
  }

  bool waitForPoll = false;
}

void main() {
  sqfliteFfiInit();
  for (final leave in [false, true]) {
    test('录音${leave ? '退出保留' : '正常结束'}后，旧状态不阻碍原音保存和离线重开', () async {
      final root = await Directory.systemTemp.createTemp('audio60-');
      addTearDown(() => root.delete(recursive: true));
      Future<RecordRepository> open() => RecordRepository.open(
        '${root.path}/records.db',
        factory: databaseFactoryFfiNoIsolate,
      );
      var repo = await open();
      addTearDown(() => repo.close());
      final device = _DelayedRecorder();
      final lease = TestPause();
      final controller = RecordingController(
        store: repo.recordings,
        device: device,
        pauseMusic: () async => lease,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.start();
      await writeTestWav(repo.recordings.sessionPath(controller.draft!.id));
      device.waitForPoll = true;
      await device.sampled.future.timeout(const Duration(seconds: 5));
      if (leave) {
        await controller.leave();
      } else {
        await controller.change('stop');
      }
      device.deliver.complete();
      await Future<void>.delayed(Duration.zero);
      expect(controller.active, isFalse);
      expect(controller.state, leave ? 'interrupted' : 'ready');
      expect(controller.durationMs, 1000);
      expect(lease.releases, [!leave]);
      await controller.leave();
      expect(device.actions, ['start', leave ? 'interrupt' : 'stop']);

      final draft = controller.draft!;
      final saved = await repo.save(draft.record);
      await repo.close();
      repo = await open();
      final reopened = (await repo.recordings.forEntry(saved.id)).single;
      expect(reopened.record.song?.positionMs, 86000);
      expect(reopened.segments.single.digest, draft.segments.single.digest);
      await repo.recordings.validateReady(reopened.record);
    });
  }

  for (final terminal in ['completed', 'paused']) {
    testWidgets('原音重播忽略上次暂停回执，随后正常处理 $terminal', (tester) async {
      const channel = MethodChannel('app.yanzhen.tianlai/original_audio');
      final messenger = tester.binding.defaultBinaryMessenger;
      final pending = Completer<void>();
      var state = 'ready';
      var delayed = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        state = switch (call.method) {
          'play' => 'playing',
          'pause' => 'paused',
          'dispose' => 'closed',
          _ => state,
        };
        final snapshot = state;
        if (call.method == 'status' && !delayed) {
          delayed = true;
          await pending.future;
        }
        return {
          'id': (call.arguments as Map)['id'],
          'state': snapshot,
          'playing': snapshot == 'playing',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final leases = <TestPause>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OriginalAudioPlayer(
              recording: RecordingDraft(
                id: 'synthetic',
                record: audioDraft('synthetic'),
                status: 'ready',
                message: null,
                segments: const [
                  AudioOriginal(
                    path: '/isolated/synthetic.wav',
                    bytes: 32044,
                    digest: 'synthetic',
                    durationMs: 1000,
                    ordinal: 0,
                  ),
                ],
              ),
              pauseMusic: () async {
                final lease = TestPause();
                leases.add(lease);
                return lease;
              },
            ),
          ),
        ),
      );
      Future<void> tap(String tooltip) async {
        await tester.tap(find.byTooltip(tooltip));
        await tester.pump();
      }

      await tap('回听原音');
      await tap('暂停原音');
      expect(leases.single.releases, [true]);
      await tester.pump(const Duration(milliseconds: 350));
      expect(delayed, isTrue);
      await tap('回听原音');
      expect(leases, hasLength(2));
      pending.complete();
      await tester.pump();
      expect(state, 'playing');
      expect(leases.last.releases, isEmpty);
      state = terminal;
      await tester.pump(const Duration(milliseconds: 350));
      expect(leases.last.releases, [terminal == 'completed']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(leases.last.releases, hasLength(1));
    });
  }
}
